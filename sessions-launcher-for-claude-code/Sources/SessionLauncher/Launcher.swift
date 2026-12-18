import AppKit

enum TerminalChoice: String, CaseIterable, Identifiable {
    case auto, iterm, terminal
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Auto (iTerm if installed, otherwise Terminal)"
        case .iterm: return "iTerm"
        case .terminal: return "Terminal"
        }
    }
}

enum LaunchError: LocalizedError {
    case invalidSessionID
    case invalidClaudeCommand(String)
    case missingFolder(String)
    case terminalNotFound
    case script(String)

    var errorDescription: String? {
        switch self {
        case .invalidSessionID: return "The session ID is not valid."
        case .invalidClaudeCommand(let c): return "The claude command \"\(c)\" contains unsupported characters."
        case .missingFolder(let p): return "The session folder no longer exists: \(p)"
        case .terminalNotFound:
            return "The session is open, but not in an iTerm or Terminal window this app can switch to (for example a code editor's terminal)."
        case .script(let m): return "Could not open the terminal: \(m)"
        }
    }
}

enum Launcher {
    static let itermBundleID = "com.googlecode.iterm2"

    static var itermInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: itermBundleID) != nil
    }

    static var claudeCommand: String {
        let c = UserDefaults.standard.string(forKey: Settings.claudeCommandKey) ?? ""
        return c.isEmpty ? "claude" : c
    }

    /// The shell command that resumes the session in its original folder.
    /// Every value is validated or quoted, so a transcript cannot inject a shell command.
    static func command(for session: Session, fork: Bool = false) throws -> String {
        guard session.id.range(of: #"^[A-Za-z0-9-]+$"#, options: .regularExpression) != nil else {
            throw LaunchError.invalidSessionID
        }
        let claude = claudeCommand
        guard claude.range(of: #"^[A-Za-z0-9_./~-]+$"#, options: .regularExpression) != nil else {
            throw LaunchError.invalidClaudeCommand(claude)
        }
        let folder = session.cwd.isEmpty ? NSHomeDirectory() : session.cwd
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDir), isDir.boolValue else {
            throw LaunchError.missingFolder(folder)
        }
        return "cd \(shellQuote(folder)) && \(claude) --resume \(session.id)" + (fork ? " --fork-session" : "")
    }

    /// Opens a terminal and resumes the session. With `fork`, Claude Code starts a new session
    /// from a copy of the history and leaves the original unchanged.
    static func resume(_ session: Session, fork: Bool = false) throws {
        let cmd = appleScriptQuote(try command(for: session, fork: fork))
        let choice = TerminalChoice(rawValue: UserDefaults.standard.string(forKey: Settings.terminalKey) ?? "") ?? .auto
        let useITerm: Bool
        switch choice {
        // Without iTerm, every choice falls back to Terminal, which ships with macOS.
        case .auto, .iterm: useITerm = itermInstalled
        case .terminal: useITerm = false
        }

        let source = useITerm
            ? """
              tell application id "\(itermBundleID)"
                  activate
                  set newWindow to (create window with default profile)
                  tell current session of newWindow to write text "\(cmd)"
              end tell
              """
            : """
              tell application "Terminal"
                  activate
                  do script "\(cmd)"
              end tell
              """
        var errorInfo: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&errorInfo)
        if let errorInfo {
            throw LaunchError.script(errorInfo[NSAppleScript.errorMessage] as? String ?? "unknown error")
        }
    }

    /// Brings the iTerm or Terminal tab that already has this session open to the front.
    static func focus(_ session: Session) throws {
        let ttys = session.runningPIDs.compactMap(RunningSessions.tty(of:))
        guard !ttys.isEmpty else { throw LaunchError.terminalNotFound }
        let list = ttys.map { "\"\(appleScriptQuote($0))\"" }.joined(separator: ", ")
        var scripts: [String] = []
        // Only ask terminals that are already running, so this never launches one.
        if NSRunningApplication.runningApplications(withBundleIdentifier: itermBundleID).first != nil {
            scripts.append("""
                tell application id "\(itermBundleID)"
                    repeat with w in windows
                        repeat with t in tabs of w
                            repeat with s in sessions of t
                                if {\(list)} contains (tty of s) then
                                    select w
                                    tell t to select
                                    tell s to select
                                    activate
                                    return true
                                end if
                            end repeat
                        end repeat
                    end repeat
                end tell
                return false
                """)
        }
        if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").first != nil {
            scripts.append("""
                tell application "Terminal"
                    repeat with w in windows
                        repeat with t in tabs of w
                            if {\(list)} contains (tty of t) then
                                set selected of t to true
                                set index of w to 1
                                activate
                                return true
                            end if
                        end repeat
                    end repeat
                end tell
                return false
                """)
        }
        for source in scripts {
            var errorInfo: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&errorInfo)
            if let errorInfo {
                throw LaunchError.script(errorInfo[NSAppleScript.errorMessage] as? String ?? "unknown error")
            }
            if result?.booleanValue == true { return }
        }
        throw LaunchError.terminalNotFound
    }

    static func copyCommand(_ session: Session) throws {
        let cmd = try command(for: session)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
    }

    /// Shows a file in Finder, or opens its parent folder when the file is gone.
    static func reveal(_ path: String) {
        guard !path.isEmpty else { return }
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptQuote(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
