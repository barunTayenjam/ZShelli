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

# Custom validation settings
AIC_PROTECTED_BRANCHES="${AIC_PROTECTED_BRANCHES:-main master production}"
AIC_SENSITIVE_PATTERNS="${AIC_SENSITIVE_PATTERNS:-password api[_-]?key secret token private[_-]?key}"

# Non-interactive mode detection
# Set AIC_ASSUME_YES=1 or AIC_NON_INTERACTIVE=1 to auto-accept safe prompts
# Non-TTY environments are also treated as non-interactive
aic_is_non_interactive() {
  [[ -n "$AIC_ASSUME_YES" || -n "$AIC_NON_INTERACTIVE" || ! -t 0 ]]
}
