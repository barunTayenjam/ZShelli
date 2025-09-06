# ----------------------------------------------------------------------------
# Main Application Logic and Command Routing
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
