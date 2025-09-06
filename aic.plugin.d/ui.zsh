# ----------------------------------------------------------------------------
# UI and User Interaction Functions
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
  local sensitive_patterns=($=AIC_SENSITIVE_PATTERNS)
  for pattern in "${sensitive_patterns[@]}"; do
    if git diff --cached | grep -qiE "$pattern"; then
      issues+=("Potential sensitive data: pattern '$pattern' found")
    fi
  done
  local current_branch=$(git branch --show-current)
  local protected_branches=($=AIC_PROTECTED_BRANCHES)
  for protected_branch in "${protected_branches[@]}"; do
    if [[ "$current_branch" == "$protected_branch" ]]; then
      issues+=("Direct commit to protected branch: $current_branch")
      break
    fi
  done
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
