import SwiftUI
import ServiceManagement

struct ContentView: View {
    @EnvironmentObject var store: SessionStore
    @StateObject private var ui = ContentUI()

    private var filtered: [Session] {
        let q = ui.query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return store.sessions }
        return store.sessions.filter {
            $0.displayTitle.lowercased().contains(q)
                || $0.cwd.lowercased().contains(q)
                || $0.id.lowercased().hasPrefix(q)
                || $0.prompts.contains { $0.text.lowercased().contains(q) }
        }
    }

    var body: some View {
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
                Text(error).foregroundStyle(.secondary).padding().frame(maxHeight: .infinity)
            } else if filtered.isEmpty {
                Text(store.isLoading ? "Loading sessions…" : "No sessions found.")
                    .foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(filtered) { session in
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
                            Divider()
                        }
                    }
                }
            }
            Divider()
            footer
        }
        .frame(width: 460, height: 620)
        .onAppear { store.refresh() }
        .alert("Sessions Launcher for Claude Code", isPresented: Binding(get: { ui.alert != nil }, set: { if !$0 { ui.alert = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ui.alert ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search title, folder, prompt or ID", text: $ui.query).textFieldStyle(.plain)
            if store.isLoading { ProgressView().controlSize(.small) }
            Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).help("Refresh")
            Button { ui.showSettings.toggle() } label: { Image(systemName: "gearshape") }
                .buttonStyle(.borderless).help("Settings")
        }
        .padding(10)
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
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption).foregroundStyle(.secondary).frame(width: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.displayTitle).font(.headline).lineLimit(1)
                    Text(session.displayFolder).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if let end = session.end {
                    Text(end, format: .relative(presentation: .named))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button { startRename() } label: { Image(systemName: "pencil") }
                    .buttonStyle(.borderless).help("Rename")
                Button(action: onDelete) { Image(systemName: "trash") }
                    .buttonStyle(.borderless).help("Delete")
                Button("Resume") { run { try Launcher.resume(session) } }.controlSize(.small)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)

            if rowUI.isRenaming { renameField.padding(.leading, 20) }

            if isExpanded { details.padding(.leading, 20) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isExpanded ? Color(nsColor: .controlBackgroundColor) : .clear)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            section("Summary") { Text(session.summary).textSelection(.enabled) }
            section("Base folder") {
                Button(session.displayFolder) { Launcher.reveal(session.cwd) }.buttonStyle(.link)
            }
            section("Most recent prompt") {
                Text(Session.clip(session.latestPrompt, 400)).textSelection(.enabled)
            }
            if !session.filesCreated.isEmpty {
                section("Files created (\(session.filesCreated.count))") { fileList(session.filesCreated) }
            }
            if !session.filesEdited.isEmpty {
                section("Files edited (\(session.filesEdited.count))") { fileList(session.filesEdited) }
            }
            section("History (\(session.prompts.count) prompts)") { history }
            HStack {
                Button("Resume in terminal") { run { try Launcher.resume(session) } }
                    .buttonStyle(.borderedProminent)
                Button("Copy command") { run { try Launcher.copyCommand(session) } }
                Button("Show transcript") { Launcher.reveal(session.transcriptPath) }
                Spacer()
                Button("Rename…") { startRename() }
                Button("Delete…", role: .destructive, action: onDelete)
            }
            .controlSize(.small)
            Text("Session \(session.id)").font(.caption2).foregroundStyle(.tertiary).textSelection(.enabled)
        }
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
        let items = rowUI.showAllHistory ? Array(session.prompts.reversed()) : Array(session.prompts.suffix(8).reversed())
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, prompt in
                HStack(alignment: .top, spacing: 6) {
                    Text(prompt.date.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
                        .foregroundStyle(.secondary).frame(width: 120, alignment: .leading)
                    Text(Session.clip(prompt.text, 160))
                }
            }
            if session.prompts.count > 8 {
                Button(rowUI.showAllHistory ? "Show recent only" : "Show all") { rowUI.showAllHistory.toggle() }
                    .buttonStyle(.link)
            }
        }
        .font(.caption)
    }

    private func fileList(_ files: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(files, id: \.self) { path in
                Button((path as NSString).abbreviatingWithTildeInPath) { Launcher.reveal(path) }
                    .buttonStyle(.link).font(.caption).lineLimit(1).truncationMode(.middle)
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content().font(.callout)
        }
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { onError(error.localizedDescription) }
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
            Picker("Terminal", selection: $terminal) {
                ForEach(TerminalChoice.allCases) { Text($0.label).tag($0.rawValue) }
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
    @Published var expanded: String?
    @Published var showSettings = false
    @Published var alert: String?
    @Published var deletePlan: DeletePlan?
}

final class RowUI: ObservableObject {
    @Published var showAllHistory = false
    @Published var isRenaming = false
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
