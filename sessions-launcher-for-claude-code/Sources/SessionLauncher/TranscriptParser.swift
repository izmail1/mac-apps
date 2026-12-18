import Foundation

/// Reads one Claude Code transcript: a .jsonl file with one JSON record per line.
enum TranscriptParser {
    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain = ISO8601DateFormatter()

    private static let createTools: Set<String> = ["Write"]
    private static let editTools: Set<String> = ["Edit", "MultiEdit", "NotebookEdit"]

    static func parse(url: URL) -> Session? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        var session = Session(id: url.deletingPathExtension().lastPathComponent, transcriptPath: url.path)
        var aiTitle = ""
        var customTitle = ""
        // Tool calls in order, by tool_use id. Calls whose result is an error are dropped later.
        var fileCalls: [(id: String, path: String, isCreate: Bool)] = []
        var failedCalls = Set<String>()

        for line in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let type = obj["type"] as? String else { continue }

            switch type {
            case "custom-title":
                if let t = obj["customTitle"] as? String, !t.isEmpty { customTitle = t }
            case "ai-title":
                if let t = obj["aiTitle"] as? String, !t.isEmpty { aiTitle = t }
            case "user", "assistant":
                if obj["isSidechain"] as? Bool == true { continue }
                if session.cwd.isEmpty, let cwd = obj["cwd"] as? String { session.cwd = cwd }
                let date = (obj["timestamp"] as? String).flatMap(parseDate)
                if let date {
                    if session.start.map({ date < $0 }) ?? true { session.start = date }
                    if session.end.map({ date > $0 }) ?? true { session.end = date }
                }
                guard let message = obj["message"] as? [String: Any] else { continue }

                if type == "user" {
                    if let blocks = message["content"] as? [[String: Any]] {
                        for block in blocks where block["type"] as? String == "tool_result"
                            && block["is_error"] as? Bool == true {
                            if let id = block["tool_use_id"] as? String { failedCalls.insert(id) }
                        }
                    }
                    if obj["isMeta"] as? Bool == true { continue }
                    if let text = userText(message["content"]) {
                        session.prompts.append(Prompt(date: date, text: text))
                    }
                    continue
                }
                guard let blocks = message["content"] as? [[String: Any]] else { continue }
                for block in blocks {
                    switch block["type"] as? String {
                    case "text":
                        if let t = block["text"] as? String,
                           !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            session.lastReply = t
                        }
                    case "tool_use":
                        guard let name = block["name"] as? String,
                              createTools.contains(name) || editTools.contains(name),
                              let id = block["id"] as? String,
                              let input = block["input"] as? [String: Any],
                              let path = (input["file_path"] ?? input["notebook_path"]) as? String
                        else { break }
                        fileCalls.append((id, path, createTools.contains(name)))
                    default:
                        break
                    }
                }
            default:
                break
            }
        }

        session.title = customTitle.isEmpty ? aiTitle : customTitle
        var created: [String] = [], edited: [String] = []
        var seenCreated = Set<String>(), seenEdited = Set<String>()
        for call in fileCalls where !failedCalls.contains(call.id) {
            if call.isCreate {
                if seenCreated.insert(call.path).inserted { created.append(call.path) }
            } else if seenEdited.insert(call.path).inserted {
                edited.append(call.path)
            }
        }
        session.filesCreated = created
        session.filesEdited = edited.filter { !seenCreated.contains($0) }
        return session.prompts.isEmpty ? nil : session
    }

    private static func parseDate(_ s: String) -> Date? {
        isoFractional.date(from: s) ?? isoPlain.date(from: s)
    }

    /// Returns the text a person typed, or nil for tool results and system-generated records.
    static func userText(_ content: Any?) -> String? {
        var text: String
        if let s = content as? String {
            text = s
        } else if let blocks = content as? [[String: Any]] {
            if blocks.contains(where: { $0["type"] as? String == "tool_result" }) { return nil }
            text = blocks
                .compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
                .joined(separator: "\n")
        } else {
            return nil
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }

        // Slash commands are stored as <command-name>/foo</command-name>. Show them as "/foo args".
        if let name = between(text, "<command-name>", "</command-name>") {
            let args = between(text, "<command-args>", "</command-args>") ?? ""
            return (name + " " + args).trimmingCharacters(in: .whitespaces)
        }
        if let cmd = between(text, "<bash-input>", "</bash-input>") { return "! " + cmd }
        let systemPrefixes = ["<local-command", "<system-reminder>", "<bash-stdout>", "<bash-stderr>",
                              "<task-notification>", "<command-message>", "Caveat:", "[Request interrupted"]
        if systemPrefixes.contains(where: { text.hasPrefix($0) }) { return nil }
        return text
    }

    private static func between(_ s: String, _ open: String, _ close: String) -> String? {
        guard let a = s.range(of: open),
              let b = s.range(of: close, range: a.upperBound..<s.endIndex) else { return nil }
        return String(s[a.upperBound..<b.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
