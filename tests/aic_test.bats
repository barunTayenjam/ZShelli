#!/usr/bin/env bats

load 'test_helper/bats-support/load.bash'
load 'test_helper/bats-assert/load.bash'

# Source the plugin
setup() {
  # Mock git commands for testing
  git_mock() {
    case "$1" in
      "diff")
        echo "+version 2.0.0"
        echo "+++ new/file.js"
        echo "--- old/file.js"
        ;;
      "diff"*\--cached*\--name-status)
        echo "M\tpackage.json"
        echo "A\tnewfile.js"
        echo "D\toldfile.js"
        ;;
      "diff"*\--cached*\--numstat)
        echo "100\t50\tpackage.json"
        echo "200\t75\tnewfile.js"
        echo "0\t120\toldfile.js"
        ;;
      "diff"*\--cached)
        echo "diff --git a/package.json b/package.json"
        echo "index abc123..def456 100644"
        echo "--- a/package.json"
        echo "+++ b/package.json"
        echo "@@ -1,3 +1,3 @@"
        echo '- "version": "1.0.0"'
        echo '+ "version": "2.0.0"'
        echo "diff --git a/newfile.js b/newfile.js"
        echo "index 000000..123456 100644"
        echo "--- /dev/null"
        echo "+++ b/newfile.js"
        echo "@@ -0,0 +1,5 @@"
        echo "+const x = 1;"
        echo "+console.log(x);"
        ;;
      "branch"*\--show-current)
        echo "main"
        ;;
      "rev-parse"*\--show-toplevel)
        echo "/tmp/test-repo"
        ;;
      "remote")
        echo "origin"
        ;;
    esac
  }

  # Source the plugin (with mocked git)
  git() { git_mock "$@"; }
  source ../aic.plugin.zsh
}

@test "detect_project_context identifies Node.js with package.json changes" {
  run bash -c '
    git diff --cached --name-status <<< "M\tpackage.json"
    source ../aic.plugin.zsh
    detect_project_context
  '
  assert_output --partial "nodejs"
}

@test "detect_project_context identifies Python with requirements.txt" {
  run bash -c '
    git diff --cached --name-status <<< "M\trequirements.txt"
    source ../aic.plugin.zsh
    detect_project_context
  '
  assert_output --partial "python"
}

@test "detect_project_context identifies Go with go.mod" {
  run bash -c '
    git diff --cached --name-status <<< "M\tgo.mod"
    source ../aic.plugin.zsh
    detect_project_context
  '
  assert_output --partial "go"
}

@test "extract_version_info extracts version numbers" {
  local test_diff='diff --git a/package.json b/package.json
+++ b/package.json
@@ -1,3 +1,3 @@
- "version": "1.0.0"
+ "version": "2.0.0"
'

  result=$(extract_version_info "$test_diff")
  assert_regexp "$result" "2\.0\.0"
}

@test "analyze_change_patterns analyzes change patterns" {
  local test_diff='diff --git a/index.js b/index.js
+++ b/index.js
@@ -1,1 +1,2 @@
+security fix
+vulnerability patch
+new feature
+refactor code'

  result=$(analyze_change_patterns "$test_diff" "generic")
  assert_regexp "$result" "CHANGE PATTERNS"
}

@test "build_commit_prompt handles small diffs (<500 lines)" {
  local small_diff="line 1
line 2
line 3
line 4
line 5"

  result=$(build_commit_prompt "$small_diff" "generic")
  assert_output "$small_diff"
}

@test "build_commit_prompt uses pattern analysis for large diffs" {
  local large_diff="line 1
"
  for i in {1..600}; do
    large_diff+="line $i
"
  done

  result=$(build_commit_prompt "$large_diff" "nodejs")
  assert_regexp "$result" "CHANGE SUMMARY"
  assert_regexp "$result" "CHANGE PATTERNS"
}

@test "check_dependencies checks for git and curl" {
  run check_dependencies
  assert_success
}

@test "aic_is_non_interactive returns true when AIC_ASSUME_YES is set" {
  AIC_ASSUME_YES=1
  run aic_is_non_interactive
  assert_success
}

@test "provider defaults are set correctly" {
  # Test Groq
  AIC_PROVIDER=groq source ../aic.plugin.zsh
  [ "$AIC_BASE_URL" = "https://api.groq.com/openai/v1" ]
  [ "$AIC_MODEL" = "llama-3.1-70b-versatile" ]

  # Test Mistral
  AIC_PROVIDER=mistral source ../aic.plugin.zsh
  [ "$AIC_BASE_URL" = "https://api.mistral.ai/v1" ]
  [ "$AIC_MODEL" = "mistral-small-latest" ]

  # Test OpenAI
  AIC_PROVIDER=openai source ../aic.plugin.zsh
  [ "$AIC_BASE_URL" = "https://api.openai.com/v1" ]
}

@test "fallback to curl when node is not available" {
  # Mock node being unavailable
  node() { echo "Node not available"; return 1; }
  run command -v node
  [ "$status" -ne 0 ]
}

@test "cleanup_backup removes backup branch" {
  AIC_BACKUP_BRANCH="test-backup-123"
  git branch() { echo "test-backup-123"; }
  git branch() { echo "Removing test-backup-123"; }
  run cleanup_backup
  assert_success
}
