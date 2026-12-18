import Foundation

struct Prompt: Hashable {
    let date: Date?
    let text: String
}

struct Session: Identifiable, Hashable {
    let id: String
    let transcriptPath: String
    var title: String = ""
    var cwd: String = ""
    var start: Date?
    var end: Date?
    var prompts: [Prompt] = []
    var filesCreated: [String] = []
    var filesEdited: [String] = []
    var lastReply: String = ""
    /// When the transcript file last changed. Set by the store on every scan.
    var modified: Date?

    /// Processes that have this session open, from Claude Code's session registry.
    var runningPIDs: [Int32] = []

    /// Open in a terminal, or written to in the last 2 minutes (for Claude Code versions without the registry).
    var isRunning: Bool {
        !runningPIDs.isEmpty || (modified.map { Date().timeIntervalSince($0) < Deleter.activeWindow } ?? false)
    }
    var hasFiles: Bool { !filesCreated.isEmpty || !filesEdited.isEmpty }

    var latestPrompt: String { prompts.last?.text ?? "" }

    var displayTitle: String {
        if !title.isEmpty { return title }
        if let first = prompts.first?.text { return Self.clip(first, 60) }
        return id
    }

    /// Folder shown to the user, with the home directory abbreviated to ~.
    var displayFolder: String {
        cwd.isEmpty ? "(unknown folder)" : (cwd as NSString).abbreviatingWithTildeInPath
    }

    /// A summary assembled from the transcript. No model is involved and nothing leaves the Mac.
    var summary: String {
        var activity = "\(prompts.count) \(prompts.count == 1 ? "prompt" : "prompts")"
        if !filesCreated.isEmpty { activity += ", \(filesCreated.count) files created" }
        if !filesEdited.isEmpty { activity += ", \(filesEdited.count) files edited" }
        if let start, let end {
            let from = Self.dayFormatter.string(from: start)
            let to = Self.dayFormatter.string(from: end)
            activity += from == to ? ", \(from)" : ", \(from) to \(to)"
        }
        var lines = [activity + "."]
        if let first = prompts.first?.text { lines.append("Started with: \(Self.clip(first, 180))") }
        if !lastReply.isEmpty { lines.append("Last reply: \(Self.clip(lastReply, 240))") }
        return lines.joined(separator: "\n")
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    static func clip(_ s: String, _ n: Int) -> String {
        let flat = s.split(whereSeparator: \.isNewline).joined(separator: " ")
        return flat.count > n ? String(flat.prefix(n)) + "…" : flat
    }
}
