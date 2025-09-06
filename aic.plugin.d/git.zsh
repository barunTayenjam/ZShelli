# ----------------------------------------------------------------------------
# Git-related Functions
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
