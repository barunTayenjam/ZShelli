#!/usr/bin/env zsh
# AI Git helper (aic) with multi-provider OpenAI-compatible REST, Node/curl fallback, and non-interactive support

# Resolve plugin directory
0=${(%):-%x}; AIC_DIR=${0:h}

# ----------------------------------------------------------------------------
# Configuration - Multi-provider settings
# Easiest setup: edit the four lines in the USER CONFIG block below.
# You can also override any of these via environment variables.

# -------------------------- USER CONFIG (edit me) ---------------------------
# Examples:
# AIC_PROVIDER_DEFAULT="groq"
# AIC_API_KEY_DEFAULT="sk_groq_xxx"
# AIC_BASE_URL_DEFAULT="https://api.groq.com/openai/v1"  # only if using custom
# AIC_MODEL_DEFAULT="llama-3.1-70b-versatile"
AIC_PROVIDER_DEFAULT=""
AIC_API_KEY_DEFAULT=""
AIC_BASE_URL_DEFAULT=""
AIC_MODEL_DEFAULT=""
# ---------------------------------------------------------------------------

# Resolve from environment first, then fall back to USER CONFIG defaults,
# then to provider-specific sensible defaults where applicable.
AIC_PROVIDER="${AIC_PROVIDER:-${AIC_PROVIDER_DEFAULT:-mistral}}"
AIC_API_KEY="${AIC_API_KEY:-${AIC_API_KEY_DEFAULT:-${GROQ_API_KEY:-${OPENAI_API_KEY:-${MISTRAL_API_KEY:-$(cat ~/.config/mistral/api_key 2>/dev/null)}}}}}"
[[ -n "${AIC_BASE_URL_DEFAULT}" ]] && AIC_BASE_URL="${AIC_BASE_URL_DEFAULT}"
[[ -n "${AIC_MODEL_DEFAULT}" ]] && AIC_MODEL="${AIC_MODEL_DEFAULT}"

# Base URL and model defaults per provider (OpenAI-compatible endpoints)
case "$AIC_PROVIDER" in
  groq) AIC_BASE_URL="${AIC_BASE_URL:-https://api.groq.com/openai/v1}" AIC_MODEL="${AIC_MODEL:-llama-3.1-70b-versatile}" ;;
  openai) AIC_BASE_URL="${AIC_BASE_URL:-https://api.openai.com/v1}" ;;
  together) AIC_BASE_URL="${AIC_BASE_URL:-https://api.together.xyz/v1}" ;;
  anyscale) AIC_BASE_URL="${AIC_BASE_URL:-https://api.endpoints.anyscale.com/v1}" ;;
  mistral) AIC_BASE_URL="${AIC_BASE_URL:-https://api.mistral.ai/v1}" AIC_MODEL="${AIC_MODEL:-mistral-small-latest}" ;;
  custom) ;;
  *) AIC_BASE_URL="${AIC_BASE_URL:-https://api.mistral.ai/v1}" ;;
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
  local has_git=0 has_curl=0

  command -v git >/dev/null && has_git=1 || missing+=("git")
  command -v curl >/dev/null && has_curl=1 || missing+=("curl")
  if command -v node >/dev/null; then
    (( $(node -p "process.versions.node.split('.')[0]") < 18 )) && missing+=("node>=18 (optional)")
  else
    missing+=("node (optional)")
  fi
  command -v python3 >/dev/null || missing+=("python3 (optional)")
  [[ -n "$AIC_API_KEY" ]] || missing+=("AIC_API_KEY (or provider-specific key)")

  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "ℹ️  Environment check:"
    printf "   📦 %s\n" "${missing[@]}"
    (( has_git == 0 || has_curl == 0 )) && return 1
  fi
}

# ----------------------------------------------------------------------------
# API rate limiting awareness (simple local counter)
track_api_usage() {
  local usage_file="${AIC_DIR}/.api_usage_$(date +%Y%m%d%H)"
  local current_count=$(cat "$usage_file" 2>/dev/null || echo "0")
  if [[ $current_count -ge 50 ]]; then
    echo "⚠️  API rate limit approaching. Consider manual commit."
    aic_is_non_interactive && echo "   Non-interactive mode: continuing by default." || { read "REPLY?Continue? (y/N): "; [[ ! "$REPLY" =~ ^[Yy]$ ]] && return 1; }
  fi
  echo $((current_count + 1)) > "$usage_file"
  find "${AIC_DIR}" -name ".api_usage_*" -mtime +1 -delete 2>/dev/null || true
}

# ----------------------------------------------------------------------------
# Repository health validation
validate_repository_state() {
  local issues=()

  git diff --cached --quiet || echo "ℹ️  Staged changes detected"

  local large_files=($(git diff --cached --name-only | xargs ls -la 2>/dev/null | awk '$5 > 10485760 {print $9}'))
  [[ ${#large_files[@]} -gt 0 ]] && issues+=("Large files detected: ${large_files[*]}")

  local sensitive_patterns=("password" "api[_-]?key" "secret" "token" "private[_-]?key")
  for pattern in "${sensitive_patterns[@]}"; do
    git diff --cached | grep -qi "$pattern" && issues+=("Potential sensitive data: pattern '$pattern' found")
  done

  local current_branch=$(git branch --show-current)
  [[ "$current_branch" =~ ^(main|master|production)$ ]] && issues+=("Direct commit to protected branch: $current_branch")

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
cleanup_backup() {
  [[ -n "$AIC_BACKUP_BRANCH" ]] && git branch -D "$AIC_BACKUP_BRANCH" 2>/dev/null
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
    # curl-only fallback
    local json_content; json_content=$(printf '%s' "$content" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))' 2>/dev/null)
    if [[ -z "$json_content" ]]; then
      json_content="\"$(printf '%s' "$content" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g; s/\r/\\r/g; s/\n/\\n/g')\""
    fi
    local response; response=$(curl -sS -H "Authorization: Bearer $api_key" -H "Content-Type: application/json" -d "{\"model\":\"$model\",\"messages\":[{\"role\":\"user\",\"content\":$json_content}],\"stream\":false}" "$endpoint") || { echo "" >&2; return 1; }
    if command -v jq >/dev/null; then
      echo "$response" | jq -r '.choices[0].message.content // .choices[0].message // empty'
    elif command -v python3 >/dev/null; then
      echo "$response" | python3 -c 'import json,sys; data=json.load(sys.stdin); print(data["choices"][0]["message"]["content"] if "content" in data["choices"][0]["message"] else data["choices"][0]["message"])'
    else
      printf '%s' "$response" | sed -n 's/.*"content"[[:space:]]*:[[:space:]]*"\(.*\)".*/\1/p' | head -n1 | sed 's/\\n/\n/g; s/\\"/"/g'
    fi
  fi
}

# ----------------------------------------------------------------------------
# Detect project type and upgrade patterns
detect_project_context() {
  local files_status=$(git diff --cached --name-status)
  local total_files=$(printf '%s\n' "$files_status" | sed '/^$/d' | wc -l | awk '{print $1}')
  local context=""

  # Check for dependency/lockfile updates (universal indicator)
  if printf '%s\n' "$files_status" | grep -qE '(package\.json|package-lock\.json|yarn\.lock|pnpm-lock\.yaml|composer\.json|composer\.lock|requirements\.txt|Pipfile|Gemfile|go\.mod|go\.sum|Cargo\.toml|Cargo\.lock)'; then
    context="dependency-update"
  fi

  # Node.js project patterns
  if printf '%s\n' "$files_status" | grep -qE 'node_modules/|\.npmrc|tsconfig\.json'; then
    [[ -n "$context" ]] && context="nodejs-$context" || context="nodejs"
  fi

  # Python project patterns
  if printf '%s\n' "$files_status" | grep -qE '\.py$|pyproject\.toml|setup\.py|tox\.ini|\.python-version|venv/|\.venv/|__pycache__/'; then
    [[ -n "$context" ]] && context="python-$context" || context="python"
  fi

  # PHP/WordPress/Laravel patterns
  if printf '%s\n' "$files_status" | grep -qE '\.php$|composer\.|artisan|wp-|symfony/|laravel/'; then
    if printf '%s\n' "$files_status" | grep -qE 'wp-admin/|wp-includes/'; then
      [[ -n "$context" ]] && context="wordpress-core-$context" || context="wordpress-core"
    elif printf '%s\n' "$files_status" | grep -qE 'wp-content/(plugins|themes)/'; then
      [[ -n "$context" ]] && context="wordpress-$context" || context="wordpress"
    else
      [[ -n "$context" ]] && context="php-$context" || context="php"
    fi
  fi

  # Go project patterns
  if printf '%s\n' "$files_status" | grep -qE '\.go$|go\.mod|go\.sum|\.golangci|cmd/|pkg/'; then
    [[ -n "$context" ]] && context="go-$context" || context="go"
  fi

  # Rust project patterns
  if printf '%s\n' "$files_status" | grep -qE '\.rs$|Cargo\.toml|Cargo\.lock|src/|target/'; then
    [[ -n "$context" ]] && context="rust-$context" || context="rust"
  fi

  # Java/Gradle/Maven patterns
  if printf '%s\n' "$files_status" | grep -qE '\.java$|pom\.xml|build\.gradle|gradle\.properties|mvnw'; then
    [[ -n "$context" ]] && context="java-$context" || context="java"
  fi

  # Frontend/Build patterns
  if printf '%s\n' "$files_status" | grep -qE '(webpack|vite|rollup|esbuild|\.svelte|\.vue|next\.config|nuxt\.config)'; then
    [[ -n "$context" ]] && context="frontend-$context" || context="frontend"
  fi

  # Framework/library updates (large number of files in lib/ or src/)
  if [[ $total_files -gt 50 ]]; then
    local lib_count=$(printf '%s\n' "$files_status" | grep -cE '(lib/|src/|vendor/|node_modules/)' || echo "0")
    [[ $lib_count -gt $((total_files / 2)) ]] && context="library-upgrade"
  fi

  # Default: if no specific pattern detected but many files changed
  [[ -z "$context" ]] && [[ $total_files -gt 30 ]] && context="large-change"

  echo "${context:-generic}"
}

# ----------------------------------------------------------------------------
# Extract version information for upgrades
extract_version_info() {
  local diff_content="$1"

  # Look for version strings in common files
  local versions=$(printf '%s\n' "$diff_content" | grep -E '^\+.*version|VERSION' | grep -E '[0-9]+\.[0-9]+\.[0-9]+|[0-9]+\.[0-9]+' | head -20)

  if [[ -n "$versions" ]]; then
    echo "\n\nVERSION CHANGES DETECTED:\n$versions"
  fi
}

# ----------------------------------------------------------------------------
# Analyze change patterns without reading full diff
analyze_change_patterns() {
  local diff_content="$1"
  local project_context="$2"
  local files_status=$(git diff --cached --name-status)
  local numstat=$(git diff --cached --numstat)

  # Get top directories affected
  local top_dirs=$(printf '%s\n' "$files_status" | awk '{print $2}' | cut -d'/' -f1 | sort | uniq -c | sort -rn | head -10)

  # Get files with most changes
  local top_files=$(printf '%s\n' "$numstat" | awk '{total+=$1+$2; print total"\t"$3}' | sort -rn | head -15)

  # Detect patterns in diff headers
  local pattern_analysis=$(printf '%s\n' "$diff_content" | grep -E '^\+\+\+|^---' | head -100 | cut -c7- | sort | uniq -c | sort -rn | head -20)

  # Look for security/sensitive keywords
  local security_keywords=$(printf '%s\n' "$diff_content" | grep -iE '^\+.*(security|fix|vulnerability|cve|patch|exploit|sanitize|escape|validate|auth)' | wc -l | awk '{print $1}')

  # Look for feature keywords
  local feature_keywords=$(printf '%s\n' "$diff_content" | grep -iE '^\+.*(add|new|implement|create|feature|enhance|improve)' | wc -l | awk '{print $1}')

  # Look for refactor keywords
  local refactor_keywords=$(printf '%s\n' "$diff_content" | grep -iE '^\+.*(refactor|clean|optimize|simplify|restructure)' | wc -l | awk '{print $1}')

  # Build pattern summary
  local patterns="CHANGE PATTERNS:\n"
  [[ $security_keywords -gt 5 ]] && patterns+="  • Security/fix focus ($security_keywords occurrences)\n"
  [[ $feature_keywords -gt 10 ]] && patterns+="  • Feature additions ($feature_keywords occurrences)\n"
  [[ $refactor_keywords -gt 10 ]] && patterns+="  • Refactoring/optimization ($refactor_keywords occurrences)\n"

  echo "$patterns\n\nTOP DIRECTORIES AFFECTED:\n$(printf '%s\n' "$top_dirs" | sed 's/^/  • /')\n\nMOST CHANGED FILES:\n$(printf '%s\n' "$top_files" | sed 's/^/  • /')\n\nFILE TYPE DISTRIBUTION:\n$(printf '%s\n' "$pattern_analysis" | sed 's/^/  • /')"
}

# ----------------------------------------------------------------------------
# Build the prompt content from diff (optimized for large diffs and upgrades)
build_commit_prompt() {
  local diff_content="$1"
  local project_context="$2"
  local lines=$(printf '%s\n' "$diff_content" | wc -l | awk '{print $1}')

  # Tier 1: Small diffs - use full diff
  [[ $lines -lt 500 ]] && printf '%s' "$diff_content" && return

  # Common setup
  local files_status=$(git diff --cached --name-status)
  local numstat=$(git diff --cached --numstat)
  local total_files=$(printf '%s\n' "$files_status" | sed '/^$/d' | wc -l | awk '{print $1}')
  local total_added=$(printf '%s\n' "$numstat" | awk '{a+=$1} END{print a+0}')
  local total_deleted=$(printf '%s\n' "$numstat" | awk '{d+=$2} END{print d+0}')

  # Category counts
  local js=0 py=0 css=0 html=0 docs=0 conf=0 other=0 php=0 go=0 rust=0 java=0
  local _status _path
  while IFS=$'\t' read -r _status _path; do
    [[ -z "$_path" ]] && continue
    case "$_path" in
      *.js|*.jsx|*.ts|*.tsx) ((js++)) ;;
      *.py) ((py++)) ;;
      *.css|*.scss|*.sass|*.less) ((css++)) ;;
      *.html|*.htm) ((html++)) ;;
      *.md|*.txt|*.rst) ((docs++)) ;;
      *.json|*.yaml|*.yml|*.toml|*.ini|.*) ((conf++)) ;;
      *.php) ((php++)) ;;
      *.go) ((go++)) ;;
      *.rs) ((rust++)) ;;
      *.java|*.kt) ((java++)) ;;
      *) ((other++)) ;;
    esac
  done <<< "$files_status"

  local summary="CHANGE SUMMARY: ${total_files} files modified (+${total_added}/-${total_deleted} lines)\n"
  [[ $php -gt 0 ]] && summary+="PHP: $php files\n"
  [[ $js -gt 0 ]] && summary+="JAVASCRIPT: $js files\n"
  [[ $py -gt 0 ]] && summary+="PYTHON: $py files\n"
  [[ $go -gt 0 ]] && summary+="GO: $go files\n"
  [[ $rust -gt 0 ]] && summary+="RUST: $rust files\n"
  [[ $java -gt 0 ]] && summary+="JAVA: $java files\n"
  [[ $css -gt 0 ]] && summary+="STYLES: $css files\n"
  [[ $html -gt 0 ]] && summary+="MARKUP: $html files\n"
  [[ $docs -gt 0 ]] && summary+="DOCS: $docs files\n"
  [[ $conf -gt 0 ]] && summary+="CONFIG: $conf files\n"
  [[ $other -gt 0 ]] && summary+="OTHER: $other files\n"

  # Special handling for detected project context - use pattern analysis (fast!)
  if [[ "$project_context" != "generic" ]]; then
    local patterns=$(analyze_change_patterns "$diff_content" "$project_context")
    local versions=$(extract_version_info "$diff_content")
    printf '%s\n\nPROJECT CONTEXT: %s\n\n%s%s\n\nSAMPLE DIFF KEY CHANGES (first 100 lines):\n%s' "$summary" "$project_context" "$patterns" "$versions" "$(printf '%s\n' "$diff_content" | head -n 100)"
    return
  fi

  # Tier 2: Medium diffs (500-2000 lines) - smart per-file sampling
  if [[ $lines -lt 2000 ]]; then
    local top_files=$(printf '%s\n' "$numstat" | sort -k1 -k2 -rn | head -10 | awk '{print $3}')
    local samples=()
    local max_per_file=15

    for file in $top_files; do
      [[ -z "$file" ]] && continue
      local file_diff=$(printf '%s\n' "$diff_content" | sed -n "/^diff --git a\/${file//\//\\/}/,/^diff --git/p" | head -n $((max_per_file + 3)) | grep -v "^diff --git a/other")
      [[ -n "$file_diff" ]] && samples+=("$file_diff")
    done

    if [[ ${#samples[@]} -gt 0 ]]; then
      printf '%s\n\nKEY FILE CHANGES (sampled from top 10 most changed files):\n%s' "$summary" "$(IFS=$'\n'; echo "${samples[*]}")"
    else
      local sample=$(printf '%s\n' "$diff_content" | head -n 80 | grep -E '^\+\+|^---|^[\+\-]' | head -n 60)
      printf '%s\n\nDIFF SAMPLE (changed lines only):\n%s' "$summary" "$sample"
    fi
    return
  fi

  # Tier 3: Very large diffs (>2000 lines) - summary with top files
  local top_files_detail=$(printf '%s\n' "$numstat" | sort -k1 -k2 -rn | head -15 | awk '{printf "  • %s (+%s/-%s lines)\n", $3, $1, $2}')
  printf '%s\nTOP CHANGED FILES:\n%s' "$summary" "$top_files_detail"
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

  local project_context=$(detect_project_context)
  local lines=$(printf '%s\n' "$diff_content" | wc -l | awk '{print $1}')

  # Build analysis prompt
  local body
  body=$(build_commit_prompt "$diff_content" "$project_context")

  local context_hint=""
  [[ "$project_context" != "generic" ]] && context_hint="Project context: ${project_context}\n"

  local content="Analyze these changes and write a structured git commit message like a technical architect would.\n\n${context_hint}${body}\n\nFormat the commit message as:\n- First line: Clear, concise heading (50-72 chars)\n- Blank line\n- Bullet points explaining what was implemented, fixed, or improved\n- Focus on technical impact and architectural decisions\n- For upgrades/updates, mention version changes and impact\n- Use professional, technical language"

  local result
  if result=$(call_ai_rest "$content") && [[ -n "$result" ]]; then
    COMMIT_MSG="$result"
    track_api_usage
    return 0
  fi

  echo "⚠️  AI call failed; retrying with shorter sample..."
  if result=$(call_ai_rest "$(printf '%s\n' "$diff_content" | head -n 80)") && [[ -n "$result" ]]; then
    COMMIT_MSG="$result"
    track_api_usage
    return 0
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

  local project_context=$(detect_project_context)
  local lines=$(printf '%s\n' "$diff_content" | wc -l | awk '{print $1}')

  # Use chunked processing for very large diffs or detected project patterns
  if [[ $lines -gt 2000 ]] || [[ "$project_context" != "generic" ]]; then
    echo "🔍 Detected $project_context context with $lines lines of diff"
    local result
    if result=$(process_large_diff_chunks "$diff_content" "$project_context") && [[ -n "$result" ]]; then
      COMMIT_MSG="$result"
      return 0
    fi
    echo "⚠️  Chunked processing failed, falling back to standard analysis..."
  fi

  # Standard processing for normal diffs
  local body
  body=$(build_commit_prompt "$diff_content")
  local content="Analyze these changes and write a structured git commit message like a technical architect would:\n\n${body}\n\nFormat the commit message as:\n- First line: Clear, concise heading (50-72 chars)\n- Blank line\n- Bullet points explaining what was implemented, fixed, or improved\n- Focus on technical impact and architectural decisions\n- Use professional, technical language"

  local result
  if result=$(call_ai_rest "$content") && [[ -n "$result" ]]; then
    COMMIT_MSG="$result"
    track_api_usage
    return 0
  fi

  echo "⚠️  AI call failed; retrying with shorter sample..."
  if result=$(call_ai_rest "$(printf '%s\n' "$diff_content" | head -n 80)") && [[ -n "$result" ]]; then
    COMMIT_MSG="$result"
    track_api_usage
    return 0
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
  local prompt="Resolve this Git merge conflict. Remove all conflict markers (<<<<<<, ======, >>>>>>) and merge changes intelligently. Return only the resolved file content:\n\n$(<"$1")"
  call_ai_rest "$prompt"
}

attempt_ai_resolution() {
  local files=("$@")
  local resolved_count=0
  for file in "${files[@]}"; do
    echo "🔄 Analyzing conflict in $file..."
    cp "$file" "${file}.backup"
    local resolved_content
    if ! resolved_content=$(get_ai_resolution "$file") || echo "$resolved_content" | grep -q '<<<<<<\|>>>>>>\|======'; then
      echo "❌ AI resolution failed or left conflict markers in $file"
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
        [Yy]*) attempt_ai_resolution "${conflict_files[@]}" && { echo "🤖 All conflicts resolved automatically"; git commit -m "🤖 Auto-merged conflicts via AI"; } || { echo "⚠️  Some conflicts remain. Please resolve manually."; return 1; } ;;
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
      aic_is_non_interactive && echo "   Non-interactive mode: continuing with merge." || { read "REPLY?Continue with merge? (y/N): "; [[ ! "$REPLY" =~ ^[Yy]$ ]] && return 1; }
    fi
    if ! git pull --rebase --no-edit; then
      echo "🔄 Rebase failed, trying merge..."
      git rebase --abort 2>/dev/null
      git pull --no-edit || { resolve_conflicts; return $?; }
    fi
  else
    echo "✅ Already up to date"
  fi
}

# ----------------------------------------------------------------------------
# Main function
aic() {
  # Check API key
  if [[ -z "$AIC_API_KEY" ]]; then
    echo "❌ API key is not configured (AIC_API_KEY or provider-specific env)."
    echo "   You can set one of: AIC_API_KEY, GROQ_API_KEY, OPENAI_API_KEY, MISTRAL_API_KEY"
    echo "   Or set AIC_PROVIDER=custom and AIC_BASE_URL plus AIC_API_KEY"
    return 1
  fi

  # Check dependencies
  check_dependencies || return 1

  # Ensure inside a Git repo
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "⚠️  Not a Git repository."; return 1; }

  # Change to repo root
  pushd "$repo_root" >/dev/null || return

  # Backup and error trap
  create_backup
  trap 'echo "❌ Operation failed. Run: git reset --hard $AIC_BACKUP_BRANCH"' ERR

  # Validate state
  validate_repository_state || { popd >/dev/null; return 1; }

  echo "🗂️  Staging all changes..."
  git add -A
  if git diff --cached --quiet; then
    echo "ℹ️  No changes to commit"
    cleanup_backup
    popd >/dev/null
    return 0
  fi

  echo "🪄 Generating commit message..."
  generate_commit_message "$(git diff --cached 2>/dev/null || echo "")"

  if [[ -z "$COMMIT_MSG" ]]; then
    echo "❌ Empty commit message; aborting."
    popd >/dev/null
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
      [Nn]*) echo "❌ Commit cancelled"; popd >/dev/null; return 1 ;;
      [Ee]*) echo "✏️  Enter your commit message:"; read "COMMIT_MSG?> " ;;
    esac
  fi

  git commit -m "$COMMIT_MSG"

  git remote show origin &>/dev/null && { safe_pull || { echo "❌ Pull/merge failed"; popd >/dev/null; return 1; }; }

  if git remote &>/dev/null; then
    echo "⬆️  Pushing to remote..."
    if ! git push; then
      echo "❌ Push failed. Please check your remote or network."
      aic_is_non_interactive && echo "   Non-interactive mode: continuing despite push failure." || { popd >/dev/null; return 1; }
    else
      echo "✅ Successfully pushed to remote"
    fi
  else
    echo "⚠️  No remote; commit is local only."
  fi

  cleanup_backup
  trap - ERR
  popd >/dev/null
  echo "🎉 Operation completed successfully!"
}

# Rollback function
aic_rollback() { rollback_last_operation }

# ZLE bindings (interactive shells)
zle -N aic
bindkey '^XA' aic
zle -N aic_rollback
bindkey '^XR' aic_rollback
