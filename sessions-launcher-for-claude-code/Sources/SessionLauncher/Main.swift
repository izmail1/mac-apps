import SwiftUI

/// Brings the app forward on launch, and when it is opened again while running
/// (for example by double-clicking it), so the window is reachable even when the
/// menu bar icon is hidden behind the notch or by a full menu bar.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.contains("main") == true }) {
            window.makeKeyAndOrderFront(nil)
            return false
        }
        return true
    }
}

struct SessionLauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = SessionStore()

    var body: some Scene {
        Window("Sessions Launcher for Claude Code", id: "main") {
            ContentView().environmentObject(store)
        }
        .windowResizability(.contentSize)

        MenuBarExtra {
            ContentView().environmentObject(store)
        } label: {
            Image(systemName: "terminal")
        }
        .menuBarExtraStyle(.window)
    }
}

@main
enum Main {
    static func main() {
        // `SessionLauncher --list` prints the sessions and exits. Useful for checking the parser.
        if CommandLine.arguments.contains("--list") {
            let result = SessionStore.scan(root: Settings.projectsURL)
            if let error = result.error { print(error) }
            for s in result.sessions {
                let when = s.end.map { ISO8601DateFormatter().string(from: $0) } ?? "-"
                print("\(when)  \(s.id)  \(s.displayFolder)  \(s.displayTitle)")
                print("    prompts=\(s.prompts.count) created=\(s.filesCreated.count) edited=\(s.filesEdited.count)\(s.runningPIDs.isEmpty ? "" : " running pids=\(s.runningPIDs)")")
            }
            print("\(result.sessions.count) sessions")
            return
        }
        // `SessionLauncher --delete-plan <session-id>` shows what Delete would remove, without removing it.
        if let i = CommandLine.arguments.firstIndex(of: "--delete-plan"), i + 1 < CommandLine.arguments.count {
            let id = CommandLine.arguments[i + 1]
            let all = SessionStore.scan(root: Settings.projectsURL).sessions
            guard let session = all.first(where: { $0.id == id }) else { print("No session \(id)"); return }
            do {
                let plan = try Deleter.plan(for: session, allSessions: all)
                print("Session data (always removed):")
                plan.sessionData.forEach { print("  \($0.path)") }
                print("Files created:")
                plan.files.forEach { print("  [\($0.selected ? "x" : " ")] \($0.path)\($0.note.map { "  (\($0))" } ?? "")") }
            } catch {
                print(error.localizedDescription)
            }
            return
        }
        // `SessionLauncher --rename <session-id> <name>` renames a session, like /rename in Claude Code.
        if let i = CommandLine.arguments.firstIndex(of: "--rename"), i + 2 < CommandLine.arguments.count {
            let id = CommandLine.arguments[i + 1]
            guard let session = SessionStore.scan(root: Settings.projectsURL).sessions.first(where: { $0.id == id })
            else { print("No session \(id)"); return }
            do {
                try Renamer.rename(session, to: CommandLine.arguments[i + 2])
                print("Renamed \(id)")
            } catch {
                print(error.localizedDescription)
            }
            return
        }
        SessionLauncherApp.main()
    }
}
