#!/usr/bin/env bash
set -euo pipefail

# Tiny installer for AIC (AI Git Helper) Oh My Zsh plugin
# - Copies aic.plugin.zsh to the right location
# - Updates ~/.zshrc to enable the plugin (for OMZ) or source it directly (non-OMZ)

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_PLUGIN="${SCRIPT_DIR}/aic.plugin.zsh"
DATE_TAG="$(date +%Y%m%d%H%M%S)"
ZSHRC="$HOME/.zshrc"

# Detect Oh My Zsh
ZSH_DIR_DEFAULT="$HOME/.oh-my-zsh"
ZSH_DIR="${ZSH:-$ZSH_DIR_DEFAULT}"

if [[ ! -f "$SRC_PLUGIN" ]]; then
  echo "[AIC] Could not find aic.plugin.zsh next to this script."
  echo "[AIC] Downloading plugin file to working directory..."
  curl -fsSL -o "$SCRIPT_DIR/aic.plugin.zsh" \
    "https://raw.githubusercontent.com/YOUR_ORG_OR_USER/aic-plugin/main/aic.plugin.zsh"
  SRC_PLUGIN="${SCRIPT_DIR}/aic.plugin.zsh"
fi

if [[ -d "$ZSH_DIR" ]]; then
  # Oh My Zsh present
  PLUGIN_DIR="$ZSH_DIR/custom/plugins/aic"
  mkdir -p "$PLUGIN_DIR"
  cp -f "$SRC_PLUGIN" "$PLUGIN_DIR/aic.plugin.zsh"
  echo "[AIC] Installed plugin to: $PLUGIN_DIR/aic.plugin.zsh"

  # Backup and update ~/.zshrc to include 'aic' in plugins=(...)
  if [[ -f "$ZSHRC" ]]; then
    cp "$ZSHRC" "$ZSHRC.aic.backup.$DATE_TAG"
    echo "[AIC] Backed up ~/.zshrc to $ZSHRC.aic.backup.$DATE_TAG"
  else
    touch "$ZSHRC"
  fi

  if grep -q '^plugins=' "$ZSHRC"; then
    if grep -E '^plugins=.*\baic\b' "$ZSHRC" >/dev/null; then
      echo "[AIC] 'aic' already present in plugins list."
    else
      awk 'BEGIN{done=0} !done && $0 ~ /^plugins=\(/ {line=$0; if (line ~ /(^|[[:space:]])aic([[:space:]]|\)|$)/) {print; done=1; next} sub(/\)$/, " aic)"); print; done=1; next} {print}' "$ZSHRC" > "$ZSHRC.tmp" && mv "$ZSHRC.tmp" "$ZSHRC"
      echo "[AIC] Added 'aic' to plugins list in ~/.zshrc"
    fi
  else
    printf '\nplugins=(git aic)\n' >> "$ZSHRC"
    echo "[AIC] Added plugins=(git aic) to ~/.zshrc"
  fi

  echo "[AIC] Done. Restart your terminal or run: source ~/.zshrc"
else
  # Non-OMZ fallback: install under ~/.zsh/plugins/aic and source directly
  PLUGIN_DIR="$HOME/.zsh/plugins/aic"
  mkdir -p "$PLUGIN_DIR"
  cp -f "$SRC_PLUGIN" "$PLUGIN_DIR/aic.plugin.zsh"
  echo "[AIC] Installed plugin to: $PLUGIN_DIR/aic.plugin.zsh"

  if [[ -f "$ZSHRC" ]]; then
    cp "$ZSHRC" "$ZSHRC.aic.backup.$DATE_TAG"
    echo "[AIC] Backed up ~/.zshrc to $ZSHRC.aic.backup.$DATE_TAG"
  else
    touch "$ZSHRC"
  fi

  if ! grep -Fq 'source ~/.zsh/plugins/aic/aic.plugin.zsh' "$ZSHRC"; then
    printf '\n# AIC plugin\nsource ~/.zsh/plugins/aic/aic.plugin.zsh\n' >> "$ZSHRC"
    echo "[AIC] Appended source line to ~/.zshrc"
  else
    echo "[AIC] Source line already present in ~/.zshrc"
  fi

  echo "[AIC] Done. Restart your terminal or run: source ~/.zshrc"
fi

cat <<'POST'

Next steps:
1) Open the plugin file and fill in the USER CONFIG block (provider, API key, optional model):
   nano ~/.oh-my-zsh/custom/plugins/aic/aic.plugin.zsh
   # or (non-OMZ)
   nano ~/.zsh/plugins/aic/aic.plugin.zsh
2) In any Git repo, run: aic

POST
