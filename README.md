# AIC - AI Git Helper Plugin

🤖 An intelligent Zsh plugin that automates your Git workflow using AI-powered commit messages and optional conflict resolution — now with multi‑provider OpenAI‑compatible REST, Node/curl fallback, and one‑file setup.

## What’s new (v3.0.0)
- 🚀 **One-Command Install**: A new interactive installer handles everything from setup to API key configuration.
- 📝 **External Configuration**: No more editing the plugin file! Configuration is stored in `~/.config/aic/config`.
- ⚙️ **Subcommands**: Granular control over your workflow with `commit`, `pull`, `push`, and `full` commands.
- 🛠️ **Built-in Config Editor**: Use `aic config` to quickly open your configuration file.

## Features
- 🪄 AI‑Generated Commit Messages with architecture‑level detail
- 🗂️ Auto‑Staging: stages all changes
- 🔄 Full Workflow: stage → AI message → commit → pull (safe) → optional resolve → push
- ⚔️ Conflict Resolution (optional AI assist)
- 📍 Directory Agnostic: run from any subdirectory within a Git repo
- 🌐 Multi‑Provider via OpenAI‑compatible REST
- 🧰 Node 18+ or `curl`‑only fallback (no extra packages)
- ⌨️ Keyboard Shortcut: `Ctrl‑X, A`
- 🛡️ Unicode‑safe diff handling and robust fallbacks

## Prerequisites
- Zsh shell
- Git
- curl
- Optional but recommended: Node 18+ (built‑in `fetch`), `jq` (better JSON parsing in curl fallback)

## Quick Setup
1.  **Clone the repository:**
    ```bash
    git clone https://github.com/YOUR_ORG_OR_USER/aic-plugin.git
    cd aic-plugin
    ```

2.  **Run the installer:**
    ```bash
    ./install_aic_plugin.sh
    ```
    The installer will guide you through selecting an AI provider, entering your API key, and will automatically update your `.zshrc` file.

3.  **Reload your shell:**
    ```bash
    source ~/.zshrc
    ```

That's it! You can now use the `aic` command in any Git repository.

## Usage
The `aic` command now supports several subcommands for more granular control over your workflow.

-   **`aic`** or **`aic full`** (Default)
    Runs the complete workflow: stages all files, generates a commit message, commits, pulls, and pushes.
    ```bash
    aic
    ```

-   **`aic commit`**
    Stages all files and commits them with an AI-generated message. Does not pull or push.
    ```bash
    aic commit
    ```

-   **`aic pull`**
    Performs a safe pull from the remote repository (rebase-first).
    ```bash
    aic pull
    ```

-   **`aic push`**
    Pushes your committed changes to the remote repository.
    ```bash
    aic push
    ```

-   **`aic config`**
    Opens your configuration file (`~/.config/aic/config`) in your default editor for quick changes.
    ```bash
    aic config
    ```

-   **`aic rollback`**
    Rolls back the last `aic` operation by resetting to the backup branch created at the start of the operation.
    ```bash
    aic rollback
    ```

-   **`aic help`**
    Displays the help message with all available commands.
    ```bash
    aic help
    ```

## Configuration
Configuration is stored in `~/.config/aic/config`. You can edit this file manually or use `aic config`.

The following variables are supported:
-   `AIC_PROVIDER`: The AI provider to use (e.g., "mistral", "groq", "openai").
-   `AIC_API_KEY`: Your API key for the selected provider.
-   `AIC_BASE_URL`: The base URL for custom OpenAI-compatible endpoints.
-   `AIC_MODEL`: The specific AI model to use (optional).

Environment variables with the same names can be used to override the settings in the configuration file.

## Non‑Interactive / CI Mode
- Set `AIC_NON_INTERACTIVE=1` (or `AIC_ASSUME_YES=1`) to auto‑accept prompts.
- In non‑interactive mode:
  - Pre‑flight warnings auto‑continue
  - Commit confirmation auto‑accepts the AI message
  - Push failures do not abort (they log and continue)

## Troubleshooting
- "Not a Git repository"
  - Run `aic` from inside a Git repo. The plugin runs fine from any subdirectory.
- "API key is not configured"
  - Run the installer again or use `aic config` to set your API key.
- Provider/Model errors
  - Ensure `AIC_MODEL` is valid for your provider. Try a known working model first.

## License
MIT License
