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

-   **`aic.plugin.zsh`**: The main plugin entry point. This file is now a simple loader that sources the component scripts.
-   **`aic.plugin.d/`**: A directory containing the modularized logic of the plugin.
    -   `config.zsh`: Handles loading configuration from the user's config file and environment variables.
    -   `ui.zsh`: Contains user-facing logic, such as dependency checks, validation warnings, and help text.
    -   `api.zsh`: Manages all interactions with the AI provider's API.
    -   `git.zsh`: Includes all functions that interact directly with Git.
    -   `main.zsh`: Contains the core application logic and command routing.
-   **`install_aic_plugin.sh`**: The installation script for the plugin.
-   **`README.md`**: The project's main user-facing documentation.

## Development Notes

-   **Configuration is external.** All user configuration is handled in `~/.config/aic/config`. The `install_aic_plugin.sh` script creates this file during setup.
-   **Customizable validation.** Users can now customize the `AIC_PROTECTED_BRANCHES` and `AIC_SENSITIVE_PATTERNS` in their config file.
-   **Environment variables** can be used to override settings from the configuration file.
-   The plugin is designed to be directory-agnostic, running from any subdirectory within a Git repository.
