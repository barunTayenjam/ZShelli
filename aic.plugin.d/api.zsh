# ----------------------------------------------------------------------------
# AI API Interaction Functions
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

# Conflict resolution via AI
get_ai_resolution() {
  local file="$1"
  local conflict_content
  conflict_content=$(<"$file")
  local prompt="Resolve this Git merge conflict. Remove all conflict markers (<<<<<<, ======, >>>>>>) and merge changes intelligently. Return only the resolved file content:\n\n${conflict_content}"
  call_ai_rest "$prompt"
}
