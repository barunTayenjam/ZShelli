#!/usr/bin/env zsh
# AI Git helper (aic) with multi-provider OpenAI-compatible REST, Node/curl fallback, and non-interactive support

# Resolve plugin directory
0=${(%):-%x}; AIC_DIR=${0:h}

# ----------------------------------------------------------------------------
# Configuration - Multi-provider settings
# Load from config file, then allow environment variables to override.
#
# Config file path
AIC_CONFIG_FILE="${ZDOTDIR:-$HOME}/.config/aic/config"

# Load config file if it exists
if [[ -f "$AIC_CONFIG_FILE" ]]; then
  source "$AIC_CONFIG_FILE"
fi

# Resolve from environment first, then fall back to config file values,
# then to provider-specific sensible defaults where applicable.
AIC_PROVIDER="${AIC_PROVIDER:-mistral}"
AIC_API_KEY="${AIC_API_KEY:-${GROQ_API_KEY:-${OPENAI_API_KEY:-${MISTRAL_API_KEY:-$(cat ~/.config/mistral/api_key 2>/dev/null)}}}}"
AIC_BASE_URL="${AIC_BASE_URL:-}"
AIC_MODEL="${AIC_MODEL:-}"

# Base URL and model defaults per provider (OpenAI-compatible endpoints)
case "$AIC_PROVIDER" in
  groq)
    : ${AIC_BASE_URL:="https://api.groq.com/openai/v1"}
    : ${AIC_MODEL:="llama-3.1-70b-versatile"}
    ;;
  openai)
    : ${AIC_BASE_URL:="https://api.openai.com/v1"}
    ;;
  together)
    : ${AIC_BASE_URL:="https://api.together.xyz/v1"}
    ;;
  anyscale)
    : ${AIC_BASE_URL:="https://api.endpoints.anyscale.com/v1"}
    ;;
  mistral)
    : ${AIC_BASE_URL:="https://api.mistral.ai/v1"}
    : ${AIC_MODEL:="mistral-small-latest"}
    ;;
  custom)
    # Use provided AIC_BASE_URL/AIC_MODEL as-is
    : ${AIC_BASE_URL:="${AIC_BASE_URL:-}"}
    ;;
  *)
    : ${AIC_BASE_URL:="https://api.mistral.ai/v1"}
    ;;
 esac

# ----------------------------------------------------------------------------
# Non-interactive mode detection
# Set AIC_ASSUME_YES=1 or AIC_NON_INTERACTIVE=1 to auto-accept safe prompts
# Non-TTY environments are also treated as non-interactive
aic_is_non_interactive() {
  [[ -n "$AIC_ASSUME_YES" || -n "$AIC_NON_INTERACTIVE" || ! -t 0 ]]
}

# ----------------------------------------------------------------------------
# Dependency check
check_dependencies() {
  local missing=()
  command -v git >/dev/null || missing+=("git")
  command -v curl >/dev/null || missing+=("curl")
  if command -v node >/dev/null; then
    local node_major=$(node -p "process.versions.node.split('.')[0]")
    if (( node_major < 18 )); then
      missing+=("node>=18 (optional, will fallback to curl)")
    fi
  else
    missing+=("node (optional, will fallback to curl)")
  fi
  command -v python3 >/dev/null || missing+=("python3 (optional, for robust JSON parsing fallback)")

  [[ -n "$AIC_API_KEY" ]] || missing+=("AIC_API_KEY (or provider-specific key)")

  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "ℹ️  Environment check:"
    printf "   📦 %s\n" "${missing[@]}"
    if ! command -v git >/dev/null || ! command -v curl >/dev/null; then
      return 1
    fi
  fi
}

# ----------------------------------------------------------------------------
# API rate limiting awareness (simple local counter)
track_api_usage() {
  local usage_file="${AIC_DIR}/.api_usage"
  local current_hour=$(date +%Y%m%d%H)
  local last_hour_file="${usage_file}_${current_hour}"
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
  find "${AIC_DIR}" -name ".api_usage_*" -mtime +1 -delete 2>/dev/null || true
}

# ----------------------------------------------------------------------------
# Repository health validation
validate_repository_state() {
  local issues=()
  if ! git diff --cached --quiet; then
    echo "ℹ️  Staged changes detected"
  fi
  local large_files=($(git diff --cached --name-only | xargs ls -la 2>/dev/null | awk '$5 > 10485760 {print $9}'))
  if [[ ${#large_files[@]} -gt 0 ]]; then
    issues+=("Large files detected: ${large_files[*]}")
  fi
  local sensitive_patterns=("password" "api[_-]?key" "secret" "token" "private[_-]?key")
  for pattern in "${sensitive_patterns[@]}"; do
    if git diff --cached | grep -qi "$pattern"; then
      issues+=("Potential sensitive data: pattern '$pattern' found")
    fi
  done
  local current_branch=$(git branch --show-current)
  if [[ "$current_branch" =~ ^(main|master|production)$ ]]; then
    issues+=("Direct commit to protected branch: $current_branch")
  fi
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

# ----------------------------------------------------------------------------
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

# ----------------------------------------------------------------------------
# REST caller: Node (preferred) or curl-only fallback
call_ai_rest() {
  local content="$1"
  local base_url="${AIC_BASE_URL%/}"
  local model="$AIC_MODEL"
  local api_key="$AIC_API_KEY"
  local endpoint="$base_url/chat/completions"

  if command -v node >/dev/null && [[ $(node -p 'process.versions.node.split(".")[0]') -ge 18 ]]; then
    NODE_PATH="" AIC_INPUT="$content" AIC_BASE_URL="$AIC_BASE_URL" AIC_MODEL="$AIC_MODEL" AIC_API_KEY="$AIC_API_KEY" node - <<'NODE'
(async () => {
  try {
    const baseUrl = (process.env.AIC_BASE_URL || '').replace(/\/$/, '');
    const model = process.env.AIC_MODEL;
    const apiKey = process.env.AIC_API_KEY;
    const endpoint = `${baseUrl}/chat/completions`;
    const content = process.env.AIC_INPUT || '';
    const res = await fetch(endpoint, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${apiKey}`,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({ model, messages: [{ role: 'user', content }], stream: false })
    });
    if (!res.ok) { console.error(''); process.exit(1); }
    const data = await res.json();
    const msg = (data && data.choices && data.choices[0] && (data.choices[0].message?.content || data.choices[0].message)) || '';
    process.stdout.write(String(msg).trim());
  } catch (e) { console.error(''); process.exit(1); }
})();
NODE
  else
    # curl-only fallback (minimal JSON escaping and parsing)
    local json_content; json_content=$(printf '%s' "$content" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))' 2>/dev/null)
    if [[ -z "$json_content" ]]; then
      json_content=$(printf '%s' "$content" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g; s/\r/\\r/g; s/\n/\\n/g')
      json_content="\"${json_content}\""
    fi
    local payload="{\"model\":\"$model\",\"messages\":[{\"role\":\"user\",\"content\":$json_content}],\"stream\":false}"
    local response; response=$(curl -sS -H "Authorization: Bearer $api_key" -H "Content-Type: application/json" -d "$payload" "$endpoint") || { echo "" >&2; return 1; }
    if command -v jq >/dev/null; then
      echo "$response" | jq -r '.choices[0].message.content // .choices[0].message // empty'
    elif command -v python3 >/dev/null; then
      echo "$response" | python3 -c 'import json,sys; data=json.load(sys.stdin); print(data["choices"][0]["message"]["content"] if "content" in data["choices"][0]["message"] else data["choices"][0]["message"])'
    else
      # Fallback to sed if python3 is not available (less reliable)
      printf '%s' "$response" | sed -n 's/.*"content"[[:space:]]*:[[:space:]]*"\(.*\)".*/\1/p' | head -n1 | sed 's/\\n/\n/g; s/\\"/"/g'
    fi
  fi
}

# ----------------------------------------------------------------------------
# Build the prompt content from diff (summary for large diffs)
build_commit_prompt() {
  local diff_content="$1"
  local lines=$(printf '%s\n' "$diff_content" | wc -l | awk '{print $1}')
  local use_summary=0
  [[ $lines -gt 200 ]] && use_summary=1

  if (( use_summary )); then
    local files_status=$(git diff --cached --name-status)
    local total_files=$(printf '%s\n' "$files_status" | sed '/^$/d' | wc -l | awk '{print $1}')
    local numstat=$(git diff --cached --numstat)
    local total_added=$(printf '%s\n' "$numstat" | awk '{a+=$1} END{print a+0}')
    local total_deleted=$(printf '%s\n' "$numstat" | awk '{d+=$2} END{print d+0}')

    # simple category counts by extension
    local js=0 py=0 css=0 html=0 docs=0 conf=0 other=0
    local f
    local _status _path
    while IFS=$'\t' read -r _status _path; do
      local path="$_path"
      [[ -z "$path" ]] && continue
      case "$path" in
        *.js|*.jsx|*.ts|*.tsx) ((js++)) ;;
        *.py) ((py++)) ;;
        *.css|*.scss|*.sass|*.less) ((css++)) ;;
        *.html|*.htm) ((html++)) ;;
        *.md|*.txt|*.rst) ((docs++)) ;;
        *.json|*.yaml|*.yml|*.toml|*.ini|.*) ((conf++)) ;;
        *) ((other++)) ;;
      esac
    done <<< "$files_status"

    local summary="CHANGE SUMMARY: ${total_files} files modified (+${total_added}/-${total_deleted} lines)\n"
    [[ $js -gt 0 ]] && summary+="JAVASCRIPT: $js files\n"
    [[ $py -gt 0 ]] && summary+="PYTHON: $py files\n"
    [[ $css -gt 0 ]] && summary+="STYLES: $css files\n"
    [[ $html -gt 0 ]] && summary+="MARKUP: $html files\n"
    [[ $docs -gt 0 ]] && summary+="DOCS: $docs files\n"
    [[ $conf -gt 0 ]] && summary+="CONFIG: $conf files\n"
    [[ $other -gt 0 ]] && summary+="OTHER: $other files\n"

    local sample=$(printf '%s\n' "$diff_content" | head -n 50)
    printf '%s\n\nSAMPLE DIFF (first 50 lines):\n%s' "$summary" "$sample"
  else
    printf '%s' "$diff_content"
  fi
}

# ----------------------------------------------------------------------------
# Generate commit message (sets COMMIT_MSG)
generate_commit_message() {
  local diff_content="$1"

  # Quick connectivity check to provider base URL
  if ! curl -s --connect-timeout 5 "${AIC_BASE_URL%/}/models" >/dev/null 2>&1; then
    echo "🔌 No internet connection. Using basic commit message..."
    local file_count=$(git diff --cached --name-only | wc -l | awk '{print $1}')
    COMMIT_MSG="Auto-commit: $file_count files updated"
    return 0
  fi

  local body
  body=$(build_commit_prompt "$diff_content")
  local content=$(cat <<EOF
Analyze these changes and write a structured git commit message like a technical architect would:

$body

Format the commit message as:
- First line: Clear, concise heading (50-72 chars)
- Blank line
- Bullet points explaining what was implemented, fixed, or improved
- Focus on technical impact and architectural decisions
- Use professional, technical language
EOF
)

  local result
  if result=$(call_ai_rest "$content"); then
    if [[ -n "$result" ]]; then
      COMMIT_MSG="$result"
      track_api_usage
      return 0
    fi
  fi

  echo "⚠️  AI call failed; retrying with shorter sample..."
  local sample=$(printf '%s\n' "$diff_content" | head -n 80)
  if result=$(call_ai_rest "$sample"); then
    if [[ -n "$result" ]]; then
      COMMIT_MSG="$result"
      track_api_usage
      return 0
    fi
  fi

  echo "❌ AI service unavailable."
  if aic_is_non_interactive; then
    local file_count=$(git diff --cached --name-only | wc -l | awk '{print $1}')
    COMMIT_MSG="Auto-commit (fallback): ${file_count} files updated"
  else
    echo "Please enter commit message manually:"
    read "COMMIT_MSG?> "
  fi
}

# ----------------------------------------------------------------------------
# Conflict resolution via AI
get_ai_resolution() {
  local file="$1"
  local conflict_content
  conflict_content=$(<"$file")
  local prompt="Resolve this Git merge conflict. Remove all conflict markers (<<<<<<, ======, >>>>>>) and merge changes intelligently. Return only the resolved file content:\n\n${conflict_content}"
  call_ai_rest "$prompt"
}

attempt_ai_resolution() {
  local files=("$@")
  local resolved_count=0
  for file in "${files[@]}"; do
    echo "🔄 Analyzing conflict in $file..."
    cp "$file" "${file}.backup"
    local resolved_content
    if ! resolved_content=$(get_ai_resolution "$file"); then
      echo "❌ AI resolution failed for $file"
      mv "${file}.backup" "$file"
      continue
    fi
    if echo "$resolved_content" | grep -q '<<<<<<\|>>>>>>\|======'; then
      echo "⚠️  AI left conflict markers in $file. Skipping..."
      mv "${file}.backup" "$file"
      continue
    fi
    printf '%s' "$resolved_content" > "$file"
    rm "${file}.backup"
    git add "$file"
    echo "✅ Resolved $file"
    ((resolved_count++))
  done
  return $((${#files[@]} - resolved_count))
}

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
        [Yy]*) if attempt_ai_resolution "${conflict_files[@]}"; then echo "🤖 All conflicts resolved automatically"; git commit -m "🤖 Auto-merged conflicts via AI"; else echo "⚠️  Some conflicts remain. Please resolve manually."; return 1; fi ;;
        [Mm]*) echo "🛠️  Opening merge tool..."; git mergetool ;;
        *) echo "⏸️  Conflicts left unresolved. Fix manually with:"; echo "   git mergetool  # or edit files directly"; echo "   git add <resolved-files>"; echo "   git commit"; return 1 ;;
      esac
    fi
  fi
}

# ----------------------------------------------------------------------------
# Safer pull strategy
safe_pull() {
  echo "⬇️  Checking for remote updates..."
  if ! git fetch origin 2>/dev/null; then
    echo "⚠️  Could not fetch from remote"
    return 1
  fi
  local ahead=$(git rev-list --count HEAD..@{upstream} 2>/dev/null || echo "0")
  if [[ $ahead -gt 0 ]]; then
    echo "📥 $ahead new commits available"
    if git merge-tree $(git merge-base HEAD @{upstream} 2>/dev/null) HEAD @{upstream} 2>/dev/null | grep -q '<<<<<<'; then
      echo "⚠️  Merge conflicts predicted"
      if aic_is_non_interactive; then
        echo "   Non-interactive mode: continuing with merge."
      else
        read "REPLY?Continue with merge? (y/N): "
        [[ "$REPLY" =~ ^[Yy]$ ]] || return 1
      fi
    fi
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

# ----------------------------------------------------------------------------
# ----------------------------------------------------------------------------
# Help function
aic_help() {
  cat <<EOF
Usage: aic [command]

Commands:
  commit          Stage all changes and commit with an AI-generated message.
  pull            Safely pull the latest changes from the remote.
  push            Push committed changes to the remote.
  full            Run the full workflow: commit, pull, and push. (Default)
  config          Modify the AIC configuration.
  rollback        Roll back the last operation.
  help            Show this help message.
EOF
}

# ----------------------------------------------------------------------------
# Sub-functions for modularity
aic_commit() {
  echo "🗂️  Staging all changes..."
  git add -A
  if git diff --cached --quiet; then
    echo "ℹ️  No changes to commit"
    return 0
  fi

  echo "🪄 Generating commit message..."
  local diff_content
  diff_content=$(git diff --cached 2>/dev/null || echo "")
  generate_commit_message "$diff_content"

  if [[ -z "$COMMIT_MSG" ]]; then
    echo "❌ Empty commit message; aborting."
    return 1
  fi

  echo "📝 Proposed commit message:"
  echo "----------------------------------------"
  echo "$COMMIT_MSG"
  echo "----------------------------------------"
  if aic_is_non_interactive; then
    echo "   Non-interactive mode: auto-accepting proposed commit message."
  else
    read "REPLY?Proceed with commit? (Y/n/edit): "
    case "$REPLY" in
      [Nn]*) echo "❌ Commit cancelled"; return 1 ;;
      [Ee]*) echo "✏️  Enter your commit message:"; read "COMMIT_MSG?> " ;;
      *) ;; # proceed
    esac
  fi

  git commit -m "$COMMIT_MSG"
}

aic_pull() {
  if git remote show origin &>/dev/null; then
    safe_pull
  else
    echo "⚠️  No remote 'origin' found. Skipping pull."
  fi
}

aic_push() {
  if git remote &>/dev/null; then
    echo "⬆️  Pushing to remote..."
    if ! git push; then
      echo "❌ Push failed. Please check your remote or network."
      return 1
    else
      echo "✅ Successfully pushed to remote"
    fi
  else
    echo "⚠️  No remote; commit is local only."
  fi
}

aic_full() {
  aic_commit && aic_pull && aic_push
}

aic_config() {
  echo "Opening config file for editing: $AIC_CONFIG_FILE"
  if command -v nano >/dev/null; then
    nano "$AIC_CONFIG_FILE"
  elif command -v vim >/dev/null; then
    vim "$AIC_CONFIG_FILE"
  else
    echo "No common editor (nano, vim) found. Please edit the file manually."
  fi
}

# ----------------------------------------------------------------------------
# Main router function
aic() {
  # Pre-flight checks
  if [[ -z "$AIC_API_KEY" ]]; then
    echo "❌ API key not configured. Run 'aic config' or set AIC_API_KEY."
    return 1
  fi
  check_dependencies || return 1
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "⚠️  Not a Git repository."; return 1; }

  pushd "$repo_root" >/dev/null || return
  create_backup
  trap 'echo "❌ Operation failed. Run: git reset --hard $AIC_BACKUP_BRANCH"' ERR

  local command="${1:-full}"
  case "$command" in
    commit) aic_commit ;;
    pull) aic_pull ;;
    push) aic_push ;;
    full) aic_full ;;
    config) aic_config ;;
    rollback) aic_rollback ;;
    help|--help|-h) aic_help ;;
    *)
      aic_help
      popd >/dev/null
      return 1
      ;;
  esac

  local exit_code=$?
  if [[ $exit_code -eq 0 ]]; then
    git branch -D "$AIC_BACKUP_BRANCH" 2>/dev/null || true
    echo "🎉 Operation completed successfully!"
  fi

  trap - ERR
  popd >/dev/null
  return $exit_code
}

# Rollback function
aic_rollback() { rollback_last_operation }

# ZLE bindings (interactive shells)
zle -N aic
bindkey '^XA' aic
zle -N aic_rollback
bindkey '^XR' aic_rollback
