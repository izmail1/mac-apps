#!/bin/bash
# Builds the app, copies it to ~/Applications and starts it.
# Optional settings, applied before launch:
#   TERMINAL_APP=iterm|terminal|auto   CLAUDE_CMD=/path/to/claude   PROJECTS_PATH=~/.claude/projects
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh

DOMAIN="dev.sessionlauncher.app"
[[ -n "${TERMINAL_APP:-}" ]]  && defaults write "$DOMAIN" terminalApp "$TERMINAL_APP"
[[ -n "${CLAUDE_CMD:-}" ]]    && defaults write "$DOMAIN" claudeCommand "$CLAUDE_CMD"
[[ -n "${PROJECTS_PATH:-}" ]] && defaults write "$DOMAIN" projectsPath "$PROJECTS_PATH"

mkdir -p "$HOME/Applications"
pkill -x SessionLauncher 2>/dev/null || true
rm -rf "$HOME/Applications/Sessions Launcher for Claude Code.app" "$HOME/Applications/Session Launcher.app" "$HOME/Applications/Claude Sessions Launcher.app"
cp -R "dist/Sessions Launcher for Claude Code.app" "$HOME/Applications/"
open "$HOME/Applications/Sessions Launcher for Claude Code.app"
echo "Installed to ~/Applications/Sessions Launcher for Claude Code.app. Look for the terminal icon in the menu bar."
