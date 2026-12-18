import Darwin
import Foundation

/// Finds sessions that are open right now. Claude Code writes one small JSON file per running
/// process to ~/.claude/sessions/<pid>.json. A file counts only if its process is still alive and
/// started when the file says, so a reused process ID is not mistaken for a session.
enum RunningSessions {
    /// Session ID to the process IDs that have it open.
    static func scan(claudeDir: URL) -> [String: [Int32]] {
        let dir = claudeDir.appendingPathComponent("sessions")
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return [:] }
        var result: [String: [Int32]] = [:]
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = (obj["pid"] as? NSNumber)?.int32Value,
                  let sessionID = obj["sessionId"] as? String,
                  isAlive(pid, procStart: obj["procStart"] as? String)
            else { continue }
            result[sessionID, default: []].append(pid)
        }
        return result
    }

    /// The terminal device of a process, for example "/dev/ttys002".
    static func tty(of pid: Int32) -> String? {
        guard let info = processInfo(pid) else { return nil }
        let dev = info.kp_eproc.e_tdev
        guard dev != UInt32.max, let name = devname(dev, S_IFCHR) else { return nil }
        return "/dev/" + String(cString: name)
    }

    private static func isAlive(_ pid: Int32, procStart: String?) -> Bool {
        guard pid > 0, kill(pid, 0) == 0 || errno == EPERM, let info = processInfo(pid) else { return false }
        guard let procStart, let expected = parseStart(procStart) else { return true }
        let started = Double(info.kp_proc.p_un.__p_starttime.tv_sec)
        return abs(started - expected.timeIntervalSince1970) < 5
    }

    private static func processInfo(_ pid: Int32) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info
    }

    private static let startFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return f
    }()

    /// Parses "Tue Dec 15 05:37:13 2026" (UTC), the format Claude Code records.
    private static func parseStart(_ s: String) -> Date? {
        startFormatter.date(from: s.split(separator: " ").joined(separator: " "))
    }
}
