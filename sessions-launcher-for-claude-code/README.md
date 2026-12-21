<img src="docs/icon.png" alt="App icon" width="128" align="right">

# Sessions Launcher for Claude Code

A small macOS menu bar app that lists your [Claude Code](https://docs.anthropic.com/en/docs/claude-code) sessions and resumes any of them in one click.

## Download

**[⬇️ Download for macOS (.dmg)](https://github.com/izmail1/mac-apps/releases/download/v0.2.1/SessionsLauncher-0.2.1-macOS.dmg)** · [.zip](https://github.com/izmail1/mac-apps/releases/download/v0.2.1/SessionsLauncher-0.2.1-macOS.zip) · [Release notes](https://github.com/izmail1/mac-apps/releases/tag/v0.2.1)

Version 0.2.1 · macOS 13 or later · Apple silicon and Intel

1. Open the `.dmg` and drag **Sessions Launcher for Claude Code** onto **Applications**.
2. Open the app from Applications and click **Open** when macOS asks. The app is signed with a Developer ID and notarized by Apple.
3. A terminal icon appears in the menu bar, and the app window opens. The first time you click **Resume** or **Go to**, allow the app to control iTerm or Terminal.

You need [Claude Code](https://docs.anthropic.com/en/docs/claude-code) installed. iTerm is optional: without it, the app uses Terminal.

## Features

For each session the app shows:

- Sessions grouped by Today, Yesterday, This week and Older, with search and filters (All, Running, This week, Has files)
- A green **Running** marker for every session open in a terminal, read from Claude Code's own list of open sessions
- Title, base folder and when each session was last active
- A summary assembled from the transcript (prompt count, files touched, date range, first prompt, last reply)
- The most recent prompt and the full prompt history
- Files the session created and edited (click to show in Finder). Search matches these file paths too.

And one click to:

- **Resume**: opens a new iTerm window, or Terminal if iTerm is not installed, changes to the session's folder and runs `claude --resume <session-id>`
- **Go to**: for a session that is already open, switches to its existing iTerm or Terminal tab instead of opening a new one
- **Fork**: starts a new session from a copy of the history (`claude --resume <id> --fork-session`), leaving the original unchanged
- **Rename**: sets the session name, the same way `/rename` does
- **Delete**: moves the session and the created files you select to the Trash

See [docs/mockup-v2.html](docs/mockup-v2.html) for a mockup of the current design.

## Build from source

Requirements:

- macOS 13 or later
- Swift 5.9 or later (Xcode or the Command Line Tools)
- Claude Code, which writes transcripts to `~/.claude/projects`

Steps:

```bash
git clone https://github.com/izmail1/mac-apps.git
cd mac-apps/sessions-launcher-for-claude-code
./scripts/install.sh
```

This builds `Sessions Launcher for Claude Code.app`, copies it to `~/Applications` and starts it. Local builds are signed ad hoc, which is enough on the Mac that built them. Maintainers make a signed, notarized release with `scripts/release.sh`. A terminal icon appears in the menu bar.

Optional settings at install time:

```bash
TERMINAL_APP=iterm CLAUDE_CMD="$(which claude)" ./scripts/install.sh
```

You can change the same settings later from the gear icon in the app. To build for both Apple silicon and Intel, run `UNIVERSAL=1 ./scripts/build-app.sh`.

The first time you resume a session, macOS asks whether Sessions Launcher for Claude Code can control iTerm or Terminal. Choose **Allow**.

## How it works

- Reads the `.jsonl` transcripts in `~/.claude/projects`. It changes them only when you ask:
  - **Rename** appends one `custom-title` line, the same record `/rename` writes. Existing lines are never changed.
  - **Delete** moves the transcript, its session folders and the created files you select to the Trash.
  - Both refuse while a session is active (written to in the last 2 minutes).
- Refreshes when it starts, when you open the menu, every minute and when you click refresh. It parses a transcript again only when the file changes.
- Summaries are assembled from the transcript text. No model is called.
- No network access: no listening port, no URL scheme and no outbound requests.
- "Files created" comes from the Write tool and "Files edited" from the Edit tools. Files made through shell commands are not detected.

Claude Code deletes transcripts older than `cleanupPeriodDays` (30 days by default). Raise it in `~/.claude/settings.json` to keep older sessions resumable.

## Check the parser without the UI

```bash
swift run SessionLauncher --list
```

## Notes

This is an independent project and is not affiliated with Anthropic.
