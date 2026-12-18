import SwiftUI
import ServiceManagement

enum Theme {
    static let accent = Color(red: 0.85, green: 0.47, blue: 0.29)
    static let running = Color(red: 0.20, green: 0.78, blue: 0.35)
    static let background = Color(nsColor: .windowBackgroundColor)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let fill = Color.primary.opacity(0.05)
}

enum SessionFilter: String, CaseIterable, Identifiable {
    case all = "All", running = "Running", week = "This week", files = "Has files"
    var id: String { rawValue }

    func matches(_ s: Session) -> Bool {
        switch self {
        case .all: return true
        case .running: return s.isRunning
        case .week: return s.end.map { Date().timeIntervalSince($0) < 7 * 86_400 } ?? false
        case .files: return s.hasFiles
        }
    }
}

/// Day groups for the list: Today, Yesterday, This week, Older.
enum DayGroup: Int, CaseIterable {
    case today, yesterday, week, older
    var title: String { ["Today", "Yesterday", "This week", "Older"][rawValue] }

    static func of(_ date: Date?) -> DayGroup {
        guard let date else { return .older }
        let cal = Calendar.current
        if cal.isDateInToday(date) { return .today }
        if cal.isDateInYesterday(date) { return .yesterday }
        if Date().timeIntervalSince(date) < 7 * 86_400 { return .week }
        return .older
    }
}

struct ContentView: View {
    @EnvironmentObject var store: SessionStore
    @StateObject private var ui = ContentUI()

    private var searched: [Session] {
        let q = ui.query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return store.sessions }
        return store.sessions.filter {
            $0.displayTitle.lowercased().contains(q)
                || $0.cwd.lowercased().contains(q)
                || $0.id.lowercased().hasPrefix(q)
                || $0.filesCreated.contains { $0.lowercased().contains(q) }
                || $0.filesEdited.contains { $0.lowercased().contains(q) }
                || $0.prompts.contains { $0.text.lowercased().contains(q) }
        }
    }

    var body: some View {
        let visible = searched.filter(ui.filter.matches)
        VStack(spacing: 0) {
            header
            Divider()
            if let plan = ui.deletePlan {
                DeleteView(plan: plan, onCancel: { ui.deletePlan = nil }, onDone: { failures in
                    ui.deletePlan = nil
                    ui.expanded = nil
                    store.refresh()
                    if !failures.isEmpty {
                        ui.alert = "Some items could not be moved to the Trash:\n" + failures.joined(separator: "\n")
                    }
                })
            } else if ui.showSettings {
                SettingsView(onDone: { ui.showSettings = false; store.refresh() })
            } else if let error = store.error {
                emptyState(error)
            } else if visible.isEmpty {
                emptyState(store.isLoading ? "Loading sessions…" : "No sessions match.")
            } else {
                list(visible)
            }
            Divider()
            footer
        }
        .frame(width: 440, height: 640)
        .background(Theme.background)
        .tint(Theme.accent)
        .onAppear { store.refresh() }
        .alert("Sessions Launcher for Claude Code",
               isPresented: Binding(get: { ui.alert != nil }, set: { if !$0 { ui.alert = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ui.alert ?? "")
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(">_")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.accent))
                Text("Sessions").font(.headline)
                Spacer()
                if store.isLoading { ProgressView().controlSize(.small) }
                iconButton("arrow.clockwise", help: "Refresh") { store.refresh() }
                iconButton("gearshape", help: "Settings") { ui.showSettings.toggle() }
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search sessions, folders, files, prompts", text: $ui.query).textFieldStyle(.plain)
                if !ui.query.isEmpty {
                    Button { ui.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.fill))
            HStack(spacing: 6) {
                ForEach(SessionFilter.allCases) { f in
                    let count = searched.filter(f.matches).count
                    Button { ui.filter = f } label: {
                        Text("\(f.rawValue) \(count)")
                            .font(.caption)
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .foregroundStyle(ui.filter == f ? Color.white : Color.secondary)
                            .background(Capsule().fill(ui.filter == f ? Theme.accent : Theme.fill))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
        }
        .padding(12)
    }

    private func list(_ sessions: [Session]) -> some View {
        let grouped = Dictionary(grouping: sessions) { DayGroup.of($0.end) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(DayGroup.allCases, id: \.self) { group in
                    if let items = grouped[group], !items.isEmpty {
                        Text(group.title.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 2)
                        ForEach(items) { session in
                            SessionRow(
                                session: session,
                                isExpanded: ui.expanded == session.id,
                                toggle: { ui.expanded = ui.expanded == session.id ? nil : session.id },
                                onError: { ui.alert = $0 },
                                onRenamed: { store.refresh() },
                                onDelete: {
                                    do { ui.deletePlan = try Deleter.plan(for: session, allSessions: store.sessions) }
                                    catch { ui.alert = error.localizedDescription }
                                }
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 6).padding(.bottom, 6)
        }
    }

    private func emptyState(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack {
            Text("\(store.sessions.count) sessions")
            if let last = store.lastRefresh {
                Text("· updated \(last.formatted(date: .omitted, time: .shortened))")
            }
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }.buttonStyle(.borderless)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14).padding(.vertical, 7)
    }

    private func iconButton(_ name: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).frame(width: 22, height: 22) }
            .buttonStyle(.borderless).foregroundStyle(.secondary).help(help)
    }
}

struct SessionRow: View {
    let session: Session
    let isExpanded: Bool
    let toggle: () -> Void
    let onError: (String) -> Void
    let onRenamed: () -> Void
    let onDelete: () -> Void
    @StateObject private var rowUI = RowUI()

    private var subtitle: String {
        var parts = [session.displayFolder, "\(session.prompts.count) prompts"]
        let files = session.filesCreated.count + session.filesEdited.count
        if files > 0 { parts.append("\(files) \(files == 1 ? "file" : "files")") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.displayTitle).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                if rowUI.isHovering || isExpanded {
                    actionButtons
                } else {
                    status
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)

            if rowUI.isRenaming { renameField.padding(.horizontal, 8).padding(.bottom, 8) }
            if isExpanded { details.padding(.horizontal, 8).padding(.bottom, 8) }
        }
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(isExpanded ? Theme.accent.opacity(0.10) : (rowUI.isHovering ? Theme.fill : .clear))
        )
        .onHover { rowUI.isHovering = $0 }
    }

    @ViewBuilder private var status: some View {
        if session.isRunning {
            HStack(spacing: 4) {
                Circle().fill(Theme.running).frame(width: 7, height: 7)
                Text("Running").font(.caption.weight(.semibold)).foregroundStyle(Theme.running)
            }
        } else if let end = session.end {
            Text(Self.shortTime(end)).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 2) {
            Button { startRename() } label: { Image(systemName: "pencil").frame(width: 20, height: 20) }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Rename")
            Button(action: onDelete) { Image(systemName: "trash").frame(width: 20, height: 20) }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Delete")
            primaryButton.font(.caption.weight(.semibold))
                .buttonStyle(.borderedProminent).controlSize(.small)
        }
    }

    /// "Go to" for a session open in a terminal, "Resume" otherwise. Resuming an open session would run it twice.
    @ViewBuilder private var primaryButton: some View {
        if session.runningPIDs.isEmpty {
            Button { run { try Launcher.resume(session) } } label: { Label("Resume", systemImage: "play.fill") }
        } else {
            Button { run { try Launcher.focus(session) } } label: { Label("Go to", systemImage: "arrow.up.forward.app") }
                .help("Switch to the terminal tab where this session is open")
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                stat("\(session.prompts.count)", "prompts")
                stat("\(session.filesCreated.count)", "files created")
                stat("\(session.filesEdited.count)", "files edited")
                stat(durationText, dateRangeText)
            }
            if !session.latestPrompt.isEmpty {
                section("Most recent prompt") {
                    HStack(spacing: 8) {
                        Rectangle().fill(Theme.accent).frame(width: 3)
                        Text(Session.clip(session.latestPrompt, 400)).textSelection(.enabled)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !session.lastReply.isEmpty {
                section("Last reply") { Text(Session.clip(session.lastReply, 300)).textSelection(.enabled) }
            }
            section("Base folder") {
                Button(session.displayFolder) { Launcher.reveal(session.cwd) }.buttonStyle(.link)
            }
            if !session.filesCreated.isEmpty {
                section("Files created") { fileList(session.filesCreated) }
            }
            if !session.filesEdited.isEmpty {
                section("Files edited") { fileList(session.filesEdited) }
            }
            section("History") { history }
            HStack(spacing: 6) {
                primaryButton.buttonStyle(.borderedProminent)
                Button { run { try Launcher.resume(session, fork: true) } } label: {
                    Label("Fork", systemImage: "arrow.triangle.branch")
                }
                .help("Start a new session from a copy of this one. The original stays unchanged.")
                Button("Copy command") { run { try Launcher.copyCommand(session) } }
                Button("Transcript") { Launcher.reveal(session.transcriptPath) }
                Spacer(minLength: 0)
            }
            .controlSize(.small)
            Text("Session \(session.id)").font(.caption2).foregroundStyle(.tertiary).textSelection(.enabled)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08)))
    }

    private var durationText: String {
        guard let start = session.start, let end = session.end else { return "–" }
        let days = Calendar.current.dateComponents([.day], from: start, to: end).day ?? 0
        if days >= 1 { return "\(days + 1) d" }
        let minutes = Int(end.timeIntervalSince(start) / 60)
        return minutes >= 60 ? "\(minutes / 60) h" : "\(max(minutes, 1)) m"
    }

    private var dateRangeText: String {
        guard let start = session.start, let end = session.end else { return "duration" }
        let f = Date.FormatStyle().month(.abbreviated).day()
        let a = start.formatted(f), b = end.formatted(f)
        return a == b ? a : "\(a)–\(b)"
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 15, weight: .semibold))
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.fill))
    }

    private var renameField: some View {
        HStack(spacing: 6) {
            TextField("Session name", text: $rowUI.draftName)
                .textFieldStyle(.roundedBorder)
                .onSubmit(saveRename)
            Button("Save", action: saveRename).keyboardShortcut(.defaultAction)
            Button("Cancel") { rowUI.isRenaming = false }
        }
        .controlSize(.small)
    }

    private func startRename() {
        rowUI.draftName = session.displayTitle
        rowUI.isRenaming = true
    }

    private func saveRename() {
        do {
            try Renamer.rename(session, to: rowUI.draftName)
            rowUI.isRenaming = false
            onRenamed()
        } catch {
            onError(error.localizedDescription)
        }
    }

    private var history: some View {
        let recent = rowUI.showAllHistory ? Array(session.prompts.reversed()) : Array(session.prompts.suffix(5).reversed())
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(recent.enumerated()), id: \.offset) { _, prompt in
                HStack(alignment: .top, spacing: 8) {
                    Text(prompt.date.map(Self.shortTime) ?? "")
                        .foregroundStyle(.tertiary).frame(width: 56, alignment: .leading)
                    Text(Session.clip(prompt.text, 160))
                }
            }
            if session.prompts.count > 5 {
                Button(rowUI.showAllHistory ? "Show recent only" : "Show all \(session.prompts.count)") {
                    rowUI.showAllHistory.toggle()
                }
                .buttonStyle(.link)
            }
        }
        .font(.caption)
    }

    private func fileList(_ files: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(files, id: \.self) { path in
                Button { Launcher.reveal(path) } label: {
                    HStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                            .resizable().frame(width: 14, height: 14)
                        Text((path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .help((path as NSString).abbreviatingWithTildeInPath)
                .font(.caption)
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
            content().font(.callout)
        }
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { onError(error.localizedDescription) }
    }

    /// "14:05" today, "Mon" this week, "Dec 2" before that.
    static func shortTime(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        if Date().timeIntervalSince(date) < 7 * 86_400 { return date.formatted(.dateTime.weekday(.abbreviated)) }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

struct SettingsView: View {
    let onDone: () -> Void
    @AppStorage(Settings.terminalKey) private var terminal = TerminalChoice.auto.rawValue
    @AppStorage(Settings.claudeCommandKey) private var claudeCommand = "claude"
    @AppStorage(Settings.projectsPathKey) private var projectsPath = Settings.defaultProjectsPath
    @StateObject private var settingsUI = SettingsUI()

    var body: some View {
        Form {
            Picker("Terminal", selection: Binding(
                get: { Launcher.itermInstalled ? terminal : TerminalChoice.terminal.rawValue },
                set: { terminal = $0 }
            )) {
                // Offer iTerm only where it is installed. Otherwise Terminal is the only choice.
                ForEach(Launcher.itermInstalled ? TerminalChoice.allCases : [.terminal]) {
                    Text($0.label).tag($0.rawValue)
                }
            }
            TextField("Claude command", text: $claudeCommand)
            Text("Name or full path of the claude CLI, for example claude or /opt/homebrew/bin/claude.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Transcripts folder", text: $projectsPath)
            Toggle("Launch at login", isOn: $settingsUI.launchAtLogin)
                .onChange(of: settingsUI.launchAtLogin) { enabled in
                    do {
                        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        settingsUI.loginError = nil
                    } catch {
                        settingsUI.loginError = error.localizedDescription
                    }
                }
            if let loginError = settingsUI.loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Done", action: onDone).keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// View state lives in small observable objects. `@State` needs the SwiftUI macro plugin,
/// which ships with Xcode but not with the Command Line Tools.
final class ContentUI: ObservableObject {
    @Published var query = ""
    @Published var filter: SessionFilter = .all
    @Published var expanded: String?
    @Published var showSettings = false
    @Published var alert: String?
    @Published var deletePlan: DeletePlan?
}

final class RowUI: ObservableObject {
    @Published var showAllHistory = false
    @Published var isRenaming = false
    @Published var isHovering = false
    @Published var draftName = ""
}

final class SettingsUI: ObservableObject {
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginError: String?
}

/// Confirmation screen for a clean delete. Everything goes to the Trash, so it can be restored.
struct DeleteView: View {
    let onCancel: () -> Void
    let onDone: ([String]) -> Void
    @StateObject private var model: DeleteModel

    init(plan: DeletePlan, onCancel: @escaping () -> Void, onDone: @escaping ([String]) -> Void) {
        self.onCancel = onCancel
        self.onDone = onDone
        _model = StateObject(wrappedValue: DeleteModel(plan: plan))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Delete \"\(model.plan.session.displayTitle)\"?").font(.headline)
            Text("Everything selected moves to the Trash, so you can restore it from there. The session can no longer be resumed.")
                .font(.callout).foregroundStyle(.secondary)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Session data (always removed)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(model.plan.sessionData, id: \.self) { url in
                            Text((url.path as NSString).abbreviatingWithTildeInPath)
                                .font(.caption).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Files this session created (\(model.plan.files.count))")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        if model.plan.files.isEmpty {
                            Text("None that still exist.").font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(model.plan.files.indices, id: \.self) { i in
                            Toggle(isOn: $model.plan.files[i].selected) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text((model.plan.files[i].path as NSString).abbreviatingWithTildeInPath)
                                        .font(.caption).lineLimit(1).truncationMode(.middle)
                                    if let note = model.plan.files[i].note {
                                        Text("Not selected: \(note)").font(.caption2).foregroundStyle(.orange)
                                    }
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                        Text("Files the session only edited are never deleted.")
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Spacer()
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Move to Trash", role: .destructive) { onDone(Deleter.execute(model.plan)) }
                    .buttonStyle(.borderedProminent).tint(.red)
            }
        }
        .padding()
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

final class DeleteModel: ObservableObject {
    @Published var plan: DeletePlan
    init(plan: DeletePlan) { self.plan = plan }
}
