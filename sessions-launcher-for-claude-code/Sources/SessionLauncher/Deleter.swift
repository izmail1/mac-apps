import Foundation

/// A file the session created, offered for deletion with a safe default.
struct FileCandidate: Identifiable {
    let path: String
    var selected: Bool
    /// Why the file is not selected by default, if it isn't.
    let note: String?
    var id: String { path }
}

/// Everything a clean delete would move to the Trash.
struct DeletePlan {
    let session: Session
    /// Claude Code's own data for the session: transcript, subagent and tool-result folder, file history, session env.
    let sessionData: [URL]
    var files: [FileCandidate]
}

enum DeleteError: LocalizedError {
    case sessionActive

    var errorDescription: String? {
        switch self {
        case .sessionActive:
            return "This session is open in a terminal. Exit it there before deleting it."
        }
    }
}

enum Deleter {
    static let activeWindow: TimeInterval = 120

    static func plan(for session: Session, allSessions: [Session]) throws -> DeletePlan {
        let fm = FileManager.default
        let transcript = URL(fileURLWithPath: session.transcriptPath)
        if session.isRunning { throw DeleteError.sessionActive }
        if let modified = try? transcript.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           Date().timeIntervalSince(modified) < activeWindow {
            throw DeleteError.sessionActive
        }

        // Claude Code stores per-session data next to the transcript and in a few folders under ~/.claude.
        let claudeDir = Settings.projectsURL.deletingLastPathComponent()
        let candidates = [
            transcript,
            transcript.deletingPathExtension(),
            claudeDir.appendingPathComponent("file-history/\(session.id)"),
            claudeDir.appendingPathComponent("session-env/\(session.id)"),
        ]
        let sessionData = candidates.filter { fm.fileExists(atPath: $0.path) }

        // Paths that other sessions also created or edited.
        var usedElsewhere: [String: String] = [:]
        for other in allSessions where other.id != session.id {
            for path in other.filesCreated + other.filesEdited where usedElsewhere[path] == nil {
                usedElsewhere[path] = other.displayTitle
            }
        }

        let claudePrefix = claudeDir.path + "/"
        var files: [FileCandidate] = []
        for path in session.filesCreated {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else { continue }
            let modified = (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate
            let note: String?
            if path.hasPrefix(claudePrefix) {
                note = "Claude Code configuration"
            } else if let other = usedElsewhere[path] {
                note = "also used by \"\(Session.clip(other, 40))\""
            } else if let modified, let end = session.end, modified.timeIntervalSince(end) > 60 {
                note = "changed after the session ended"
            } else {
                note = nil
            }
            files.append(FileCandidate(path: path, selected: note == nil, note: note))
        }
        return DeletePlan(session: session, sessionData: sessionData, files: files)
    }

    /// Moves the session data and the selected files to the Trash. Returns items that could not be moved.
    static func execute(_ plan: DeletePlan) -> [String] {
        let fm = FileManager.default
        var failures: [String] = []
        let targets = plan.files.filter(\.selected).map { URL(fileURLWithPath: $0.path) } + plan.sessionData
        for url in targets where fm.fileExists(atPath: url.path) {
            do {
                try fm.trashItem(at: url, resultingItemURL: nil)
            } catch {
                failures.append("\((url.path as NSString).abbreviatingWithTildeInPath): \(error.localizedDescription)")
            }
        }
        return failures
    }
}
