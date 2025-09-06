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
  local plugin_path
  plugin_path=$(install_plugin_file)

  # --- Step 2: Interactive Configuration ---
  configure_plugin

  # --- Step 3: Update .zshrc ---
  update_zshrc "$plugin_path"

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

  echo "$plugin_dir/aic.plugin.zsh"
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

  # Add placeholder for advanced customization
  echo "" >> "$CONFIG_FILE"
  echo "# Advanced settings (optional)" >> "$CONFIG_FILE"
  echo "AIC_PROTECTED_BRANCHES=\"main master production\"" >> "$CONFIG_FILE"
  echo "AIC_SENSITIVE_PATTERNS=\"password api[_-]?key secret token private[_-]?key\"" >> "$CONFIG_FILE"

  c_green "Configuration saved to $CONFIG_FILE"
}

update_zshrc() {
  local plugin_path="$1"
  c_blue "\n--- Updating ~/.zshrc ---"
  local date_tag="$(date +%Y%m%d%H%M%S)"

  if [[ ! -f "$ZSHRC" ]]; then
    touch "$ZSHRC"
  fi

  cp "$ZSHRC" "$ZSHRC.aic.backup.$date_tag"
  c_green "Backed up ~/.zshrc to $ZSHRC.aic.backup.$date_tag"

  # Make the path portable by replacing the home directory with $HOME
  local portable_path="${plugin_path/#$HOME/\$HOME}"
  local source_line="source \"$portable_path\""

  if ! grep -Fq -- "$source_line" "$ZSHRC"; then
    printf '\n# AI Git Helper (aic)\n%s\n' "$source_line" >> "$ZSHRC"
    c_green "Added source line to ~/.zshrc to load the plugin."
  else
    c_yellow "AIC source line already in ~/.zshrc. Skipping."
  fi
}

main "$@"
