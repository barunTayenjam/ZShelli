#!/usr/bin/env zsh
# AI Git helper (aic) that works in any subdirectory with enhanced reliability

# Resolve plugin directory
0=${(%):-%x}; AIC_DIR=${0:h}

# Configuration - Use environment variable or config file for API key
MISTRAL_API_KEY="${MISTRAL_API_KEY:-$(cat ~/.config/mistral/api_key 2>/dev/null)}"

# Non-interactive mode detection
# Set AIC_ASSUME_YES=1 or AIC_NON_INTERACTIVE=1 to auto-accept safe prompts
# Non-TTY environments are also treated as non-interactive
aic_is_non_interactive() {
  [[ -n "$AIC_ASSUME_YES" || -n "$AIC_NON_INTERACTIVE" || ! -t 0 ]]
}

# Check dependencies
check_dependencies() {
  local missing=()
  
  # Use the same interpreter as the plugin will use
  local interpreter="${PYTHON_ENV:-python3}"
  
  command -v git >/dev/null || missing+=("git")
  command -v curl >/dev/null || missing+=("curl")
  command -v "$interpreter" >/dev/null || missing+=("$interpreter")
  "$interpreter" - <<'PYCHK' 2>/dev/null || missing+=("mistralai package")
try:
    import mistralai  # noqa: F401
except Exception:
    raise SystemExit(1)
PYCHK
  [[ -n "$MISTRAL_API_KEY" ]] || missing+=("MISTRAL_API_KEY")
  
  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "❌ Missing dependencies:"
    printf "   📦 %s\n" "${missing[@]}"
    return 1
  fi
}

# API rate limiting awareness
track_api_usage() {
  local usage_file="${AIC_DIR}/.api_usage"
  local current_hour=$(date +%Y%m%d%H)
  local last_hour_file="${usage_file}_${current_hour}"
  
  # Simple rate limiting (adjust based on your API limits)
  local current_count=$(cat "$last_hour_file" 2>/dev/null || echo "0")
  if [[ $current_count -ge 50 ]]; then
    echo "⚠️  API rate limit approaching. Consider manual commit."
    if aic_is_non_interactive; then
      echo "   Non-interactive mode: continuing by default."
    else
      read "REPLY?Continue? (y/N): "
      [[ "$REPLY" =~ ^[Yy]$ ]] || return 1
    fi
  fi
  
  echo $((current_count + 1)) > "$last_hour_file"
  
  # Cleanup old tracking files
  find "${AIC_DIR}" -name ".api_usage_*" -mtime +1 -delete 2>/dev/null || true
}

# Repository health validation
validate_repository_state() {
  local issues=()
  
  # Check for uncommitted changes in index
  if ! git diff --cached --quiet; then
    echo "ℹ️  Staged changes detected"
  fi
  
  # Check for large files
  local large_files=($(git diff --cached --name-only | xargs ls -la 2>/dev/null | awk '$5 > 10485760 {print $9}'))
  if [[ ${#large_files[@]} -gt 0 ]]; then
    issues+=("Large files detected: ${large_files[*]}")
  fi
  
  # Check for sensitive patterns
  local sensitive_patterns=("password" "api[_-]?key" "secret" "token" "private[_-]?key")
  for pattern in "${sensitive_patterns[@]}"; do
    if git diff --cached | grep -qi "$pattern"; then
      issues+=("Potential sensitive data: pattern '$pattern' found")
    fi
  done
  
  # Check branch protection
  local current_branch=$(git branch --show-current)
  if [[ "$current_branch" =~ ^(main|master|production)$ ]]; then
    issues+=("Direct commit to protected branch: $current_branch")
  fi
  
  # Report issues
  if [[ ${#issues[@]} -gt 0 ]]; then
    echo "⚠️  Pre-flight issues detected:"
    printf "   ❗ %s\n" "${issues[@]}"
    if aic_is_non_interactive; then
      echo "   Non-interactive mode: continuing by default."
    else
      read "REPLY?Continue anyway? (y/N): "
      [[ "$REPLY" =~ ^[Yy]$ ]] || return 1
    fi
  fi
}

# Backup and rollback functionality
AIC_BACKUP_BRANCH=""

create_backup() {
  AIC_BACKUP_BRANCH="aic-backup-$(date +%s)"
  echo "💾 Creating backup branch: $AIC_BACKUP_BRANCH"
  git branch "$AIC_BACKUP_BRANCH" HEAD
}

rollback_last_operation() {
  if [[ -n "$AIC_BACKUP_BRANCH" ]] && git branch --list "$AIC_BACKUP_BRANCH" | grep -q "$AIC_BACKUP_BRANCH"; then
    echo "🔄 Rolling back to: $AIC_BACKUP_BRANCH"
    git reset --hard "$AIC_BACKUP_BRANCH"
    git branch -D "$AIC_BACKUP_BRANCH"
    echo "✅ Rollback complete"
  else
    echo "❌ No backup branch found"
  fi
}

# Generate commit message with retry logic
generate_commit_message() {
  local diff_content="$1"
  local retries=3
  local delay=1
  
  # Check if we're online
  if ! curl -s --connect-timeout 5 https://api.mistral.ai/v1/models &>/dev/null; then
    echo "🔌 No internet connection. Using basic commit message..."
    local file_count=$(git diff --cached --name-only | wc -l)
    COMMIT_MSG="Auto-commit: $file_count files updated"
    return 0
  fi
  
  for ((i=1; i<=retries; i++)); do
    if COMMIT_MSG=$(call_mistral_api "$diff_content"); then
      if [[ -n "$COMMIT_MSG" ]]; then
        track_api_usage
        return 0
      fi
    fi
    
    echo "⚠️  API call failed (attempt $i/$retries)"
    if [[ $i -lt $retries ]]; then
      echo "   Retrying in ${delay}s..."
      sleep $delay
      delay=$((delay * 2))
    fi
  done
  
  # Fallback to manual input if all retries fail
  echo "❌ AI service unavailable."
  if aic_is_non_interactive; then
    # Fallback auto message if we cannot prompt
    local file_count=$(git diff --cached --name-only | wc -l)
    COMMIT_MSG="Auto-commit (fallback): ${file_count} files updated"
  else
    echo "Please enter commit message manually:"
    read "COMMIT_MSG?> "
  fi
}

# Call Mistral API
call_mistral_api() {
  local content="$1"
  
  $PYTHON_ENV <<PYCODE
import os, sys, subprocess, re
try:
    from mistralai.client import MistralClient
    from mistralai.models.chat_completion import ChatMessage
    _MISTRAL_CLIENT_API = "new"
except Exception:
    import mistralai
    MistralClient = None
    ChatMessage = None
    _MISTRAL_CLIENT_API = "legacy"
from collections import defaultdict

def get_file_changes():
    """Get detailed file change information"""
    # Get list of changed files with stats
    try:
        files_output = subprocess.getoutput("git diff --cached --name-status")
        stats_output = subprocess.getoutput("git diff --cached --numstat")
    except UnicodeDecodeError:
        # Handle binary files or encoding issues
        files_output = subprocess.run(["git", "diff", "--cached", "--name-status"], 
                                    capture_output=True, text=True, errors='replace').stdout
        stats_output = subprocess.run(["git", "diff", "--cached", "--numstat"], 
                                    capture_output=True, text=True, errors='replace').stdout
    
    if not files_output.strip():
        return None, ""
    
    file_changes = []
    stats_lines = stats_output.strip().split('\n') if stats_output.strip() else []
    
    for i, line in enumerate(files_output.strip().split('\n')):
        if not line.strip():
            continue
            
        parts = line.split('\t', 1)
        if len(parts) < 2:
            continue
            
        status, filepath = parts[0], parts[1]
        
        # Get stats if available
        added, deleted = "0", "0"
        if i < len(stats_lines) and stats_lines[i]:
            stat_parts = stats_lines[i].split('\t')
            if len(stat_parts) >= 2:
                added, deleted = stat_parts[0], stat_parts[1]
        
        file_changes.append({
            'status': status,
            'path': filepath,
            'added': added if added != '-' else '0',
            'deleted': deleted if deleted != '-' else '0'
        })
    
    return file_changes, files_output

def categorize_files(file_changes):
    """Group files by type and purpose"""
    categories = defaultdict(list)
    
    for file_info in file_changes:
        path = file_info['path']
        status = file_info['status']
        
        # Determine category based on file extension and path
        if path.endswith(('.js', '.jsx', '.ts', '.tsx')):
            if 'test' in path.lower() or 'spec' in path.lower():
                categories['tests'].append(file_info)
            elif 'component' in path.lower():
                categories['components'].append(file_info)
            else:
                categories['javascript'].append(file_info)
        elif path.endswith(('.py',)):
            if 'test' in path.lower():
                categories['tests'].append(file_info)
            else:
                categories['python'].append(file_info)
        elif path.endswith(('.css', '.scss', '.sass', '.less')):
            categories['styles'].append(file_info)
        elif path.endswith(('.html', '.htm')):
            categories['markup'].append(file_info)
        elif path.endswith(('.md', '.txt', '.rst')):
            categories['docs'].append(file_info)
        elif path.endswith(('.json', '.yaml', '.yml', '.toml', '.ini')):
            categories['config'].append(file_info)
        elif path.endswith(('.sql',)):
            categories['database'].append(file_info)
        elif 'package.json' in path or 'requirements.txt' in path or 'Cargo.toml' in path:
            categories['dependencies'].append(file_info)
        elif path.startswith('.'):
            categories['config'].append(file_info)
        else:
            categories['other'].append(file_info)
    
    return categories

def create_summary(file_changes, categories):
    """Create a contextual summary for the AI"""
    total_files = len(file_changes)
    
    if total_files == 0:
        return ""
    
    summary_parts = []
    
    # Overall stats
    total_added = sum(int(f['added']) for f in file_changes if f['added'].isdigit())
    total_deleted = sum(int(f['deleted']) for f in file_changes if f['deleted'].isdigit())
    
    summary_parts.append(f"CHANGE SUMMARY: {total_files} files modified (+{total_added}/-{total_deleted} lines)")
    
    # Category breakdown
    for category, files in categories.items():
        if not files:
            continue
            
        count = len(files)
        statuses = defaultdict(int)
        for f in files:
            statuses[f['status']] += 1
        
        status_desc = []
        if statuses['A']: status_desc.append(f"{statuses['A']} added")
        if statuses['M']: status_desc.append(f"{statuses['M']} modified")
        if statuses['D']: status_desc.append(f"{statuses['D']} deleted")
        if statuses['R']: status_desc.append(f"{statuses['R']} renamed")
        
        category_summary = f"{category.upper()}: {count} files ({', '.join(status_desc)})"
        
        # Add specific file examples for small groups
        if count <= 3:
            file_names = [f['path'].split('/')[-1] for f in files[:3]]
            category_summary += f" - {', '.join(file_names)}"
        
        summary_parts.append(category_summary)
    
    return '\n'.join(summary_parts)

def should_use_summary(diff_content):
    """Determine if we should use summary instead of full diff"""
    # Count lines and estimate tokens (rough: 1 token ≈ 4 chars)
    lines = len(diff_content.split('\n'))
    estimated_tokens = len(diff_content) // 4
    
    # Use summary if too large (leaving room for prompt + response)
    return lines > 200 or estimated_tokens > 20000

# Main logic
file_changes, files_status = get_file_changes()

if not file_changes:
    print("")
    sys.exit(0)

try:
    diff = subprocess.getoutput("git diff --cached")
except UnicodeDecodeError:
    # Handle binary files or encoding issues
    diff = subprocess.run(["git", "diff", "--cached"], 
                         capture_output=True, text=True, errors='replace').stdout

categories = categorize_files(file_changes)

if should_use_summary(diff):
    # Use summary for large changes
    summary = create_summary(file_changes, categories)
    
    # Get a sample of the actual diff for context (first 50 lines)
    diff_lines = diff.split('\n')
    sample_diff = '\n'.join(diff_lines[:50])
    if len(diff_lines) > 50:
        sample_diff += f"\n... ({len(diff_lines) - 50} more lines truncated)"
    
    content = f"""Analyze these changes and write a structured git commit message like a technical architect would:

{summary}

SAMPLE DIFF (first 50 lines):
{sample_diff}

Format the commit message as:
- First line: Clear, concise heading (50-72 chars)
- Blank line
- Bullet points explaining what was implemented, fixed, or improved
- Focus on technical impact and architectural decisions
- Use professional, technical language"""
else:
    # Use full diff for smaller changes
    content = f"""Analyze these changes and write a structured git commit message like a technical architect would:

{diff}

Format the commit message as:
- First line: Clear, concise heading (50-72 chars)  
- Blank line
- Bullet points explaining what was implemented, fixed, or improved
- Focus on technical impact and architectural decisions
- Use professional, technical language"""

try:
    api_key = os.getenv("MISTRAL_API_KEY")
    if _MISTRAL_CLIENT_API == "new" and MistralClient is not None:
        client = MistralClient(api_key=api_key)
        res = client.chat(messages=[ChatMessage(role="user", content=content)], model="mistral-small-latest")
        print(res.choices[0].message.strip())
    else:
        client = mistralai.Mistral(api_key=api_key)
        res = client.chat.complete(
            model="mistral-small-latest",
            messages=[{"role":"user", "content": content}],
            stream=False
        )
        print(res.choices[0].message.content.strip())
except Exception:
    print("", file=sys.stderr)  # Return empty on error
    sys.exit(1)
PYCODE
}

# Get AI resolution for conflicts
get_ai_resolution() {
  local file="$1"
  local conflict_content="$(<"$file")"
  
  $PYTHON_ENV <<PYCODE
import os, sys
try:
    from mistralai.client import MistralClient
    from mistralai.models.chat_completion import ChatMessage
    _MISTRAL_CLIENT_API = "new"
except Exception:
    import mistralai
    MistralClient = None
    ChatMessage = None
    _MISTRAL_CLIENT_API = "legacy"
content = """$conflict_content"""

try:
    api_key = os.getenv("MISTRAL_API_KEY")
    prompt = ("Resolve this Git merge conflict. Remove all conflict markers (<<<<<<, ======, >>>>>>) "
              "and merge changes intelligently. Return only the resolved file content:\n\n" + content)
    if _MISTRAL_CLIENT_API == "new" and MistralClient is not None:
        client = MistralClient(api_key=api_key)
        res = client.chat(messages=[ChatMessage(role="user", content=prompt)], model="mistral-small-latest")
        print(res.choices[0].message.strip())
    else:
        client = mistralai.Mistral(api_key=api_key)
        res = client.chat.complete(
            model="mistral-small-latest",
            messages=[{"role":"user", "content": prompt}],
            stream=False
        )
        print(res.choices[0].message.content.strip())
except Exception:
    sys.exit(1)
PYCODE
}

# Improved conflict resolution with validation
attempt_ai_resolution() {
  local files=("$@")
  local resolved_count=0
  
  for file in "${files[@]}"; do
    echo "🔄 Analyzing conflict in $file..."
    
    # Create backup
    cp "$file" "${file}.backup"
    
    # Get AI resolution
    local resolved_content
    if ! resolved_content=$(get_ai_resolution "$file"); then
      echo "❌ AI resolution failed for $file"
      mv "${file}.backup" "$file"
      continue
    fi
    
    # Validate the resolution (check for remaining conflict markers)
    if echo "$resolved_content" | grep -q '<<<<<<\|>>>>>>\|======'; then
      echo "⚠️  AI left conflict markers in $file. Skipping..."
      mv "${file}.backup" "$file"
      continue
    fi
    
    # Apply resolution
    echo "$resolved_content" > "$file"
    rm "${file}.backup"
    git add "$file"
    echo "✅ Resolved $file"
    ((resolved_count++))
  done
  
  return $((${#files[@]} - resolved_count))
}

# Smart conflict resolution
resolve_conflicts() {
  local conflict_files=($(git diff --name-only --diff-filter=U))
  
  if [[ ${#conflict_files[@]} -gt 0 ]]; then
    echo "⚔️  Found ${#conflict_files[@]} conflicts:"
    printf "   📁 %s\n" "${conflict_files[@]}"
    
    if aic_is_non_interactive; then
      echo "   Non-interactive mode: skipping AI conflict resolution prompt."
      echo "⏸️  Conflicts left unresolved. Fix manually with:"
      echo "   git mergetool  # or edit files directly"
      echo "   git add <resolved-files>"
      echo "   git commit"
      return 1
    else
      read "REPLY?Attempt AI resolution? (y/N/manual): "
      case "$REPLY" in
        [Yy]*) 
          if attempt_ai_resolution "${conflict_files[@]}"; then
            echo "🤖 All conflicts resolved automatically"
            git commit -m "🤖 Auto-merged conflicts via AI"
          else
            echo "⚠️  Some conflicts remain. Please resolve manually."
            return 1
          fi
          ;;
        [Mm]*) 
          echo "🛠️  Opening merge tool..."
          git mergetool
          ;;
        *) 
          echo "⏸️  Conflicts left unresolved. Fix manually with:"
          echo "   git mergetool  # or edit files directly"
          echo "   git add <resolved-files>"
          echo "   git commit"
          return 1
          ;;
      esac
    fi
  fi
}

# Safer pull strategy
safe_pull() {
  echo "⬇️  Checking for remote updates..."
  
  # Fetch first to see what's coming
  if ! git fetch origin 2>/dev/null; then
    echo "⚠️  Could not fetch from remote"
    return 1
  fi
  
  local ahead=$(git rev-list --count HEAD..@{upstream} 2>/dev/null || echo "0")
  local behind=$(git rev-list --count @{upstream}..HEAD 2>/dev/null || echo "0")
  
  if [[ $ahead -gt 0 ]]; then
    echo "📥 $ahead new commits available"
    
    # Check if merge will be clean
    if git merge-tree $(git merge-base HEAD @{upstream} 2>/dev/null) HEAD @{upstream} 2>/dev/null | grep -q '<<<<<<'; then
      echo "⚠️  Merge conflicts predicted"
      if aic_is_non_interactive; then
        echo "   Non-interactive mode: continuing with merge."
      else
        read "REPLY?Continue with merge? (y/N): "
        [[ "$REPLY" =~ ^[Yy]$ ]] || return 1
      fi
    fi
    
    # Use rebase for cleaner history, fall back to merge
    if ! git pull --rebase --no-edit; then
      echo "🔄 Rebase failed, trying merge..."
      git rebase --abort 2>/dev/null
      if ! git pull --no-edit; then
        resolve_conflicts
        return $?
      fi
    fi
  else
    echo "✅ Already up to date"
  fi
}

# Main function
aic() {
  # Check required environment first
  if [[ -z "$PYTHON_ENV" ]]; then
    echo "❌ PYTHON_ENV is not set. Please export it with your Python interpreter."
    echo "   Example: export PYTHON_ENV=\"python3\""
    return 1
  fi

  if [[ -z "$MISTRAL_API_KEY" ]]; then
    echo "❌ MISTRAL_API_KEY is not configured."
    echo "   Please set it as an environment variable or create ~/.config/mistral/api_key"
    echo "   Get your key from: https://console.mistral.ai/"
    return 1
  fi

  # Now check dependencies (uses PYTHON_ENV)
  check_dependencies || return 1

  # 1️⃣ Ensure inside a Git repo
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || {
    echo "⚠️  Not a Git repository."
    return 1
  }

  # 2️⃣ Change to repo root to capture all changes
  pushd "$repo_root" >/dev/null || return

  # Set up error handling and backup
  create_backup
  trap 'echo "❌ Operation failed. Run: git reset --hard $AIC_BACKUP_BRANCH"' ERR

  # 3️⃣ Validate repository state
  validate_repository_state || {
    popd >/dev/null
    return 1
  }

  # 4️⃣ Stage everything
  echo "🗂️  Staging all changes..."
  git add -A

  # Check if there are any changes to commit
  if git diff --cached --quiet; then
    echo "ℹ️  No changes to commit"
    git branch -D "$AIC_BACKUP_BRANCH" 2>/dev/null || true
    popd >/dev/null
    return 0
  fi

  # 5️⃣ Generate AI commit message
  echo "🪄 Generating commit message..."
  local diff_content
  diff_content=$(git diff --cached 2>/dev/null || echo "")
  
  generate_commit_message "$diff_content"

  if [[ -z "$COMMIT_MSG" ]]; then
    echo "❌ Empty commit message; aborting."
    popd >/dev/null
    return 1
  fi

  # Show commit message and ask for confirmation
  echo "📝 Proposed commit message:"
  echo "----------------------------------------"
  echo "$COMMIT_MSG"
  echo "----------------------------------------"
  if aic_is_non_interactive; then
    echo "   Non-interactive mode: auto-accepting proposed commit message."
  else
    read "REPLY?Proceed with commit? (Y/n/edit): "
    case "$REPLY" in
      [Nn]*)
        echo "❌ Commit cancelled"
        popd >/dev/null
        return 1
        ;;
      [Ee]*)
        echo "✏️  Enter your commit message:"
        read "COMMIT_MSG?> "
        ;;
      *)
        # Proceed with AI-generated message
        ;;
    esac
  fi

  git commit -m "$COMMIT_MSG"

  # 6️⃣ Pull and resolve conflicts
  if git remote show origin &>/dev/null; then
    safe_pull || {
      echo "❌ Pull/merge failed"
      popd >/dev/null
      return 1
    }
  fi

  # 7️⃣ Push if remote exists
  if git remote &>/dev/null; then
    echo "⬆️  Pushing to remote..."
    if ! git push; then
      echo "❌ Push failed. Please check your remote or network."
      if aic_is_non_interactive; then
        echo "   Non-interactive mode: continuing despite push failure."
      else
        popd >/dev/null
        return 1
      fi
    else
      echo "✅ Successfully pushed to remote"
    fi
  else
    echo "⚠️  No remote; commit is local only."
  fi

  # Clean up backup on success
  git branch -D "$AIC_BACKUP_BRANCH" 2>/dev/null || true
  trap - ERR
  
  # Return to original directory
  popd >/dev/null
  echo "🎉 Operation completed successfully!"
}

# Rollback function (can be called separately)
aic_rollback() {
  rollback_last_operation
}

# Register widget and bind to Ctrl-X, A
zle -N aic
bindkey '^XA' aic

# Also register rollback function
zle -N aic_rollback  
bindkey '^XR' aic_rollback
