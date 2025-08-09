#!/usr/bin/env bash
set -euo pipefail

# Installer for AIC (AI Git Helper) Oh My Zsh plugin
# - Installs the plugin
# - Interactively configures your AI provider and API key
# - Updates ~/.zshrc to enable the plugin

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_PLUGIN="${SCRIPT_DIR}/aic.plugin.zsh"
CONFIG_DIR="$HOME/.config/aic"
CONFIG_FILE="$CONFIG_DIR/config"
ZSHRC="$HOME/.zshrc"

# Helper for colored output
c_red() { printf "\033[31m%s\033[0m\n" "$*"; }
c_green() { printf "\033[32m%s\033[0m\n" "$*"; }
c_yellow() { printf "\033[33m%s\033[0m\n" "$*"; }
c_blue() { printf "\033[34m%s\033[0m\n" "$*"; }

main() {
  c_blue "Welcome to the AIC (AI Git Helper) installer!"
  echo

  # --- Step 1: Install plugin file ---
  install_plugin_file

  # --- Step 2: Interactive Configuration ---
  configure_plugin

  # --- Step 3: Update .zshrc ---
  update_zshrc

  echo
  c_green "✅ Installation complete!"
  c_yellow "Please restart your terminal or run 'source ~/.zshrc' to use the 'aic' command."
  echo
}

install_plugin_file() {
  # Detect Oh My Zsh
  local zsh_dir="${ZSH:-$HOME/.oh-my-zsh}"
  local plugin_dir

  if [[ -d "$zsh_dir" ]]; then
    # Oh My Zsh present
    plugin_dir="$zsh_dir/custom/plugins/aic"
    c_blue "Detected Oh My Zsh. Installing to: $plugin_dir"
  else
    # Non-OMZ fallback
    plugin_dir="$HOME/.zsh/plugins/aic"
    c_blue "Oh My Zsh not found. Installing to: $plugin_dir"
  fi

  mkdir -p "$plugin_dir"
  cp -f "$SRC_PLUGIN" "$plugin_dir/aic.plugin.zsh"
  c_green "Plugin file installed successfully."
}

configure_plugin() {
  c_blue "\n--- AI Configuration ---"
  mkdir -p "$CONFIG_DIR"

  # Provider selection
  echo "Select your AI provider:"
  select provider in "mistral" "groq" "openai" "together" "anyscale" "custom"; do
    if [[ -n "$provider" ]]; then
      break
    else
      c_red "Invalid selection. Please try again."
    fi
  done
  echo "AIC_PROVIDER=\"$provider\"" > "$CONFIG_FILE"

  # API Key
  read -r -p "Enter your API key for $provider: " api_key
  while [[ -z "$api_key" ]]; do
    c_red "API key cannot be empty."
    read -r -p "Enter your API key for $provider: " api_key
  done
  echo "AIC_API_KEY=\"$api_key\"" >> "$CONFIG_FILE"

  # Custom provider details
  if [[ "$provider" == "custom" ]]; then
    read -r -p "Enter the custom API base URL: " base_url
    echo "AIC_BASE_URL=\"$base_url\"" >> "$CONFIG_FILE"
  else
    echo "AIC_BASE_URL=\"\"" >> "$CONFIG_FILE"
  fi

  # Model (optional)
  read -r -p "Enter the model name (optional, press Enter to use default): " model
  echo "AIC_MODEL=\"$model\"" >> "$CONFIG_FILE"

  c_green "Configuration saved to $CONFIG_FILE"
}

update_zshrc() {
  c_blue "\n--- Updating ~/.zshrc ---"
  local date_tag="$(date +%Y%m%d%H%M%S)"

  if [[ ! -f "$ZSHRC" ]]; then
    touch "$ZSHRC"
  fi

  cp "$ZSHRC" "$ZSHRC.aic.backup.$date_tag"
  c_green "Backed up ~/.zshrc to $ZSHRC.aic.backup.$date_tag"

  # Oh My Zsh plugin update
  if [[ -d "${ZSH:-$HOME/.oh-my-zsh}" ]]; then
    if grep -q '^plugins=' "$ZSHRC"; then
      if ! grep -E 'plugins=.*\baic\b' "$ZSHRC" >/dev/null; then
        awk '/^plugins=\(/ { sub(/\)/, " aic)"); print; next } 1' "$ZSHRC" > "$ZSHRC.tmp" && mv "$ZSHRC.tmp" "$ZSHRC"
        c_green "Added 'aic' to your plugins list."
      else
        c_yellow "'aic' already in plugins list. Skipping."
      fi
    else
      printf '\nplugins=(git aic)\n' >> "$ZSHRC"
      c_green "Added 'plugins=(git aic)' to ~/.zshrc."
    fi
  else
    # Non-OMZ: source the plugin
    local source_line="source \"$HOME/.zsh/plugins/aic/aic.plugin.zsh\""
    if ! grep -Fq "$source_line" "$ZSHRC"; then
      printf '\n# AI Git Helper\n%s\n' "$source_line" >> "$ZSHRC"
      c_green "Added source line to ~/.zshrc."
    else
      c_yellow "Source line already in ~/.zshrc. Skipping."
    fi
  fi
}

main "$@"
