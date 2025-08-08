# AIC - AI Git Helper Plugin

🤖 An intelligent Zsh plugin that automates your Git workflow using AI-powered commit messages and conflict resolution.

## Features

- 🪄 **AI-Generated Commit Messages**: Creates structured, architect-level commit messages with technical details
- 🗂️ **Auto-Staging**: Stages all changes before committing
- ⚔️ **Smart Conflict Resolution**: Uses AI to resolve merge conflicts automatically
- 🔄 **Complete Workflow**: Handles stage → commit → pull → resolve → push in one command
- ⌨️ **Keyboard Shortcut**: Quick access with `Ctrl-X, A`
- 📍 **Directory Agnostic**: Works from any subdirectory within a Git repository
- 📊 **Intelligent Diff Analysis**: Handles large changesets with smart grouping and summarization
- 🏗️ **Technical Architecture Focus**: Commit messages explain implementation details and technical decisions
- 🛡️ **Unicode Safe**: Handles binary files and encoding issues gracefully
- 🔄 **Auto-Recovery**: Robust error handling with fallback mechanisms

## Prerequisites

- Zsh shell
- Oh My Zsh (recommended)
- Python 3.x
- Git
- Mistral AI API access
- Internet connection for AI API calls

## Installation

### Quick Setup (Recommended)

```bash
# 1. Create plugin directory
mkdir -p ~/.oh-my-zsh/custom/plugins/aic

# 2. Download the plugin file
curl -o ~/.oh-my-zsh/custom/plugins/aic/aic.plugin.zsh \
  https://raw.githubusercontent.com/YOUR_ORG_OR_USER/aic-plugin/main/aic.plugin.zsh

# 3. Install Python dependencies
python3 -m pip install --user mistralai
# OR if you get "externally-managed-environment" error:
python3 -m pip install --break-system-packages mistralai

# 4. Get your Mistral API key from https://console.mistral.ai/

# 5. Configure your API key (edit the plugin file)
nano ~/.oh-my-zsh/custom/plugins/aic/aic.plugin.zsh
# Find line: MISTRAL_API_KEY="your_mistral_api_key_here"
# Replace with: MISTRAL_API_KEY="your_actual_api_key_from_mistral"

# 6. Add aic to your plugins list in ~/.zshrc
# Edit ~/.zshrc and add 'aic' to your plugins array:
# plugins=(git aic other-plugins...)

# 7. Set Python environment in ~/.zshrc
echo 'export PYTHON_ENV="python3"' >> ~/.zshrc

# 8. Reload shell
source ~/.zshrc

# 9. Test the plugin
cd /path/to/your/git/repo
# Make some changes, then run:
aic
```

### Manual Installation

#### 1. Clone or Download

```bash
# For Oh My Zsh users
git clone https://github.com/yourusername/aic-plugin ~/.oh-my-zsh/custom/plugins/aic

# Or manually create the directory and copy the file
mkdir -p ~/.oh-my-zsh/custom/plugins/aic
# Copy aic.plugin.zsh to the directory
```

#### 2. Configure API Key

Preferred: Store your API key in a file (safer)
```bash
mkdir -p ~/.config/mistral
print -r -- "$YOUR_KEY" > ~/.config/mistral/api_key
chmod 600 ~/.config/mistral/api_key
```

Alternative: Export as an environment variable
```bash
export MISTRAL_API_KEY="your_actual_api_key"
```

Note: The plugin will read MISTRAL_API_KEY from the environment or from ~/.config/mistral/api_key if not present in the environment.

#### 3. Configure Python Environment

Add to your `~/.zshrc`:
```bash
# Python interpreter path
export PYTHON_ENV="python3"  # or "python" depending on your setup
```

#### 4. Enable the Plugin

Add `aic` to your plugins list in `~/.zshrc`:
```bash
plugins=(git aic other-plugins...)
```

#### 5. Install Python Dependencies

```bash
# Try this first:
python3 -m pip install --user mistralai

# If you get "externally-managed-environment" error, use:
python3 -m pip install --break-system-packages mistralai

# Verify installation:
python3 -c "import mistralai; print('✅ mistralai installed successfully')"
```

#### 6. Reload Zsh

```bash
source ~/.zshrc
```

### Get Your Mistral API Key

1. Go to [Mistral Console](https://console.mistral.ai/)
2. Sign up or log in
3. Navigate to API Keys section
4. Create a new API key
5. Copy the key and use it in step 2 above

## Usage

### Command Line

Simply run the `aic` command from anywhere within a Git repository:

```bash
aic
```

### Keyboard Shortcut

Press `Ctrl-X, A` for quick access.

## What It Does

1. **Validates Environment**: Checks for required environment variables
2. **Finds Git Root**: Locates the repository root directory
3. **Stages Changes**: Runs `git add -A` to stage all modifications
4. **Generates Commit Message**: Uses Mistral AI to create a meaningful commit message based on the diff
5. **Commits Changes**: Commits with the AI-generated message
6. **Pulls Latest**: Fetches and merges latest changes from remote
7. **Resolves Conflicts**: If conflicts occur, uses AI to resolve them automatically
8. **Pushes Changes**: Pushes the final result to the remote repository

## Example Workflow

```bash
# Make some changes to your code
echo "console.log('Hello World');" >> script.js
echo "export default MyComponent;" >> component.js

# Run aic from anywhere in the repo
aic

# Output:
# 🗂️  Staging all changes...
# 🪄 Generating commit message...
# 📝 Commit message: 
# Enhance JavaScript modules with logging and exports
# 
# • Added console logging for debugging purposes in script.js
# • Implemented ES6 module export for component reusability
# • Improved code organization with proper module structure
# ⬇️  Pulling latest...
# ⬆️  Pushing to remote...
```

## Commit Message Examples

### Small Changes
```
Fix authentication token validation

• Corrected JWT token expiration check logic
• Enhanced error handling for invalid tokens
• Updated security middleware for better performance
```

### Large Changes
```
Refactor user management system architecture

• Migrated from REST to GraphQL for flexible data fetching
• Implemented microservices pattern for user authentication
• Added Redis caching layer for session management
• Enhanced database schema with proper indexing strategies
• Fixed memory leaks in background job processing
• Updated API documentation with new endpoint specifications
```

## Configuration

### Custom Python Interpreter

If you use a virtual environment or specific Python version:

```bash
export PYTHON_ENV="/path/to/your/python"
# or
export PYTHON_ENV="python3.11"
```

### Mistral AI API Key

Get your API key from [Mistral Console](https://console.mistral.ai/) and set:

```bash
export MISTRAL_API_KEY="your_actual_api_key"
```

## Error Handling

The plugin includes comprehensive error handling:

- ❌ Missing environment variables
- ⚠️ Not in a Git repository
- ❌ Empty commit (no changes)
- ⚔️ Merge conflicts (auto-resolved with AI)
- ❌ Push failures
- ⚠️ No remote repository

## Troubleshooting

### "PYTHON_ENV is not set"
```bash
# Add to ~/.zshrc:
export PYTHON_ENV="python3"
source ~/.zshrc
```

### "MISTRAL_API_KEY is not configured"
```bash
# Edit the plugin file:
nano ~/.oh-my-zsh/custom/plugins/aic/aic.plugin.zsh
# Find: MISTRAL_API_KEY="your_mistral_api_key_here"
# Replace with your actual API key from https://console.mistral.ai/
```

### "mistralai module not found"
```bash
# Try different installation methods:
python3 -m pip install --user mistralai
# OR
python3 -m pip install --break-system-packages mistralai
# OR
pip3 install mistralai

# Verify:
python3 -c "import mistralai; print('✅ Success')"
```

### Plugin not loading
Make sure `aic` is in your plugins list in `~/.zshrc`:
```bash
plugins=(git aic other-plugins...)
```

### "UnicodeDecodeError" or encoding issues
The plugin now handles this automatically with built-in error recovery. If you still see issues:
```bash
# Check for binary files in your staging area:
git status
# Unstage binary files if needed:
git reset HEAD path/to/binary/file
```

### "API error occurred: Status 401"
Your Mistral API key is invalid or expired:
1. Go to [Mistral Console](https://console.mistral.ai/)
2. Check your API key is active
3. Generate a new key if needed
4. Update the plugin file with the new key

### "aic: command not found"
1. Make sure the plugin is in the right location:
   ```bash
   ls ~/.oh-my-zsh/custom/plugins/aic/aic.plugin.zsh
   ```
2. Check your plugins list includes `aic`:
   ```bash
   grep "plugins=" ~/.zshrc
   ```
3. Reload your shell:
   ```bash
   source ~/.zshrc
   ```

### Testing the API key manually
```bash
curl -X POST "https://api.mistral.ai/v1/chat/completions" \
     -H "Authorization: Bearer YOUR_API_KEY_HERE" \
     -H "Content-Type: application/json" \
     -d '{"model":"mistral-small-latest","messages":[{"role":"user","content":"Hello"}]}'
```

## Security Notes

- 🔐 **Keep your Mistral API key secure** and never commit it to version control
- 📊 **Limited data sharing**: The plugin only sends Git diffs to Mistral AI, not your entire codebase
- 🛡️ **API key storage**: The key is stored locally in the plugin file - ensure proper file permissions
- 🌐 **Network usage**: Requires internet connection for AI API calls
- 💰 **API costs**: Monitor your Mistral AI usage as API calls may incur charges

## Performance Notes

- ⚡ **Small changes**: Uses full diff for detailed analysis (< 200 lines)
- 📊 **Large changes**: Automatically switches to intelligent summary mode (> 200 lines)
- 🔄 **Binary files**: Safely handles binary files and encoding issues
- ⏱️ **Typical response time**: 2-5 seconds for commit message generation
- 🚀 **Offline fallback**: Falls back to simple commit messages or manual entry if API is unavailable

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Test thoroughly
5. Submit a pull request

## License

MIT License - see LICENSE file for details

## Advanced Usage

### Custom Python Environment
If you use virtual environments or specific Python versions:
```bash
# In ~/.zshrc:
export PYTHON_ENV="/path/to/your/venv/bin/python"
# OR
export PYTHON_ENV="python3.11"
```

### Working with Large Repositories
The plugin automatically handles large changesets by:
- Grouping files by type (JavaScript, Python, CSS, etc.)
- Summarizing changes when diff exceeds 200 lines
- Including sample diff content for context
- Providing file statistics and change summaries

### Keyboard Shortcuts
- `Ctrl-X, A`: Quick access to aic function
- Works in any directory within a Git repository

### Integration with Git Hooks
You can integrate aic with Git hooks for automated workflows:
```bash
# In .git/hooks/pre-commit
#!/bin/bash
# Run aic automatically before commits
aic
```

## Changelog

### v1.2.0 (Current)
- Added Unicode error handling for binary files
- Improved large diff processing with intelligent summarization
- Enhanced error recovery and fallback mechanisms
- Better installation instructions for different Python setups
- Comprehensive troubleshooting guide

### v1.1.0
- Implemented architect-style commit messages
- Added intelligent file categorization
- Enhanced diff analysis for large changesets
- Improved error handling and user feedback

### v1.0.0
- Initial release
- AI-powered commit messages
- Automatic conflict resolution
- Complete Git workflow automation
- Keyboard shortcut support