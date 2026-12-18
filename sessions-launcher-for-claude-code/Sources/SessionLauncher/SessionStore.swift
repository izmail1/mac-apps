import Foundation

enum Settings {
    static let projectsPathKey = "projectsPath"
    static let terminalKey = "terminalApp"
    static let claudeCommandKey = "claudeCommand"
    static let defaultProjectsPath = "~/.claude/projects"

    static var projectsURL: URL {
        let raw = UserDefaults.standard.string(forKey: projectsPathKey) ?? defaultProjectsPath
        return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath, isDirectory: true)
    }
}

typealias ParseCache = [String: (modified: Date, session: Session?)]

@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [Session] = []
    @Published private(set) var isLoading = false
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var error: String?

    /// Parsed sessions keyed by transcript path. A file is parsed again only when it changes.
    private var cache: ParseCache = [:]
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        let root = Settings.projectsURL
        let cache = self.cache
        Task.detached(priority: .utility) {
            let result = Self.scan(root: root, cache: cache)
            await MainActor.run {
                self.sessions = result.sessions
                self.cache = result.cache
                self.error = result.error
                self.lastRefresh = Date()
                self.isLoading = false
            }
        }
    }

    nonisolated static func scan(root: URL, cache: ParseCache = [:])
        -> (sessions: [Session], cache: ParseCache, error: String?) {
        let fm = FileManager.default
        guard let projectDirs = try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else {
            return ([], [:], "No transcripts found at \(root.path)")
        }

        var newCache: ParseCache = [:]
        var sessions: [Session] = []
        for dir in projectDirs {
            // Top-level transcripts only. Subagent transcripts live in nested folders.
            guard let files = try? fm.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]
            ) else { continue }
            for file in files where file.pathExtension == "jsonl" {
                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                let parsed: Session?
                if let hit = cache[file.path], hit.modified == modified {
                    parsed = hit.session
                } else {
                    parsed = TranscriptParser.parse(url: file)
                }
                newCache[file.path] = (modified, parsed)
                if var parsed {
                    parsed.modified = modified
                    sessions.append(parsed)
                }
            }
        }
        // A transcript copied to another project folder has the same session ID. Keep the newest.
        var newest: [String: Session] = [:]
        for s in sessions where (newest[s.id]?.end ?? .distantPast) <= (s.end ?? .distantPast) {
            newest[s.id] = s
        }
        let running = RunningSessions.scan(claudeDir: root.deletingLastPathComponent())
        let unique = newest.values
            .map { s -> Session in var s = s; s.runningPIDs = running[s.id] ?? []; return s }
            .sorted { ($0.end ?? .distantPast) > ($1.end ?? .distantPast) }
        return (unique, newCache, nil)
    }
}
