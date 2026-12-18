import Foundation

enum RenameError: LocalizedError {
    case emptyName
    case sessionActive
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyName: return "Enter a name."
        case .sessionActive:
            return "This session is open in a terminal. Use /rename inside it, or exit it and rename it here."
        case .writeFailed(let m): return "Could not rename the session: \(m)"
        }
    }
}

/// Renames a session the same way Claude Code's /rename does: by appending a custom-title record
/// to the transcript. Existing lines are never changed. No model is involved.
enum Renamer {
    static func rename(_ session: Session, to rawName: String) throws {
        let name = String(rawName.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces).prefix(200))
        guard !name.isEmpty else { throw RenameError.emptyName }

        let url = URL(fileURLWithPath: session.transcriptPath)
        if session.isRunning { throw RenameError.sessionActive }
        if let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           Date().timeIntervalSince(modified) < Deleter.activeWindow {
            throw RenameError.sessionActive
        }

        let record: [String: Any] = ["type": "custom-title", "customTitle": name, "sessionId": session.id]
        do {
            var line = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
            line.append(0x0A)
            let handle = try FileHandle(forUpdating: url)
            defer { try? handle.close() }
            let end = try handle.seekToEnd()
            // Start on a new line if the file does not already end with one.
            if end > 0 {
                try handle.seek(toOffset: end - 1)
                if handle.readData(ofLength: 1) != Data([0x0A]) { line.insert(0x0A, at: 0) }
                try handle.seekToEnd()
            }
            try handle.write(contentsOf: line)
        } catch {
            throw RenameError.writeFailed(error.localizedDescription)
        }
    }
}
