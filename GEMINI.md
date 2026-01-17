# Project: AIC - AI Git Helper Plugin

This project is an intelligent Zsh plugin that automates Git workflows.

## Core Functionality

- **AI-Powered Commit Messages:** Automatically generates commit messages based on staged changes.
- **Automated Git Workflow:**
    1.  Stages all changes.
    2.  Generates an AI commit message.
    3.  Commits the changes.
    4.  Pulls with rebase.
    5.  Optionally resolves merge conflicts with AI assistance.
    6.  Pushes the changes.
- **Multi-Provider Support:** Works with any OpenAI-compatible API, including Mistral, Groq, and OpenAI.
- **Environment:** Runs in a Zsh shell, using either Node.js (v18+) or `curl` for API requests.

## Key Files

- `aic.plugin.zsh`: The main plugin file containing all the logic.
- `install_aic_plugin.sh`: The installation script for the plugin.
- `README.md`: The project's documentation.

## Development Notes

- The plugin is configured by editing the `USER CONFIG` section within the `aic.plugin.zsh` file.
- It can also be configured using environment variables, which take precedence over the file configuration.
- The plugin is designed to be directory-agnostic, running from any subdirectory within a Git repository.
