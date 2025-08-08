#!/usr/bin/env zsh

echo "🧪 Setting up test environment for AIC plugin..."

# Set up environment variables for testing
export PYTHON_ENV="python3"

# Source the plugin to make aic function available
set -o SH_WORD_SPLIT  # ensure zsh heredocs work well in some shells
source ./aic.plugin.zsh

echo "✅ Plugin loaded successfully!"
echo "📋 Available functions:"
type aic 2>/dev/null && echo "  - aic function: ✅" || echo "  - aic function: ❌"

echo ""
echo "🔧 Current configuration:"
echo "  - PYTHON_ENV: $PYTHON_ENV"
echo "  - MISTRAL_API_KEY: ${MISTRAL_API_KEY:0:10}..." # Show only first 10 chars for security

echo ""
echo "🎯 To test the plugin:"
echo "1. Make sure you have a valid Mistral API key set in aic.plugin.zsh"
echo "2. Make some changes to files in this Git repo"
echo "3. Run: aic"