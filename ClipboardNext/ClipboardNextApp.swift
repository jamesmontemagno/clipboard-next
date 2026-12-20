import AppKit
import SwiftUI

@main
struct ClipboardNextApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuView(model: model)
        } label: {
            MenuBarIndicator(queue: model.queue)
        }
        .menuBarExtraStyle(.window)

        Window("Clipboard Next", id: "editor") {
            EditorView(model: model)
                .frame(minWidth: 820, minHeight: 540)
        }
        .defaultSize(width: 960, height: 650)
    }
}

private struct MenuBarIndicator: View {
    let queue: DemoQueue
    @State private var flash = false

    var body: some View {
        Label(
            queue.status == .running ? queue.progress : "Clipboard Next",
            systemImage: flash ? "checkmark.circle.fill" : queue.status == .running ? "clipboard.fill" : "clipboard")
        .task(id: queue.lastDetectedPaste) {
            guard let detected = queue.lastDetectedPaste, Date().timeIntervalSince(detected) < 0.9 else {
                flash = false
                return
            }
            flash = true
            do { try await Task.sleep(for: .milliseconds(900)) }
            catch { return }
            flash = false
        }
    }
}

@MainActor
@Observable
final class AppModel {
    let appearance = ThemeSettings()
    let library: DemoLibraryStore
    let queue: DemoQueue
    let monitor: ClipboardMonitor
    let badge: FloatingBadge
    let typing: TypingController
    var showingSettings = false
    var isImportOpen = false
    var libraryMessage: String?

    init() {
        let directory = URL.applicationSupportDirectory
            .appendingPathComponent("ClipboardNext", isDirectory: true)
        let library = DemoLibraryStore(
            libraryURL: directory.appendingPathComponent("library.json"),
            legacyURL: directory.appendingPathComponent("queue.json"))
        self.library = library
        let queue = DemoQueue(
            clipboard: SystemClipboard(),
            storageURL: directory.appendingPathComponent("queue.json"),
            saveSnippets: { [weak library] snippets in library?.saveActiveSnippets(snippets) ?? false },
            loadFromStorage: false)
        self.queue = queue
        if let activeDemo = library.activeDemo {
            queue.loadDocument(activeDemo.snippets)
        } else {
            queue.loadDocument([])
        }
        monitor = ClipboardMonitor(queue: queue)
        badge = FloatingBadge(queue: queue, library: library)
        typing = TypingController(queue: queue)
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            monitor.start()
        }
    }

    @discardableResult
    func switchDemo(to id: UUID) -> Bool {
        if library.activeDemoID == id { return true }
        guard queue.status != .running, !isImportOpen, queue.storageError == nil,
              !library.hasLoadFailed, !library.hasSaveFailed,
              library.select(id), let demo = library.activeDemo else { return false }
        queue.loadDocument(demo.snippets)
        return true
    }

    @discardableResult
    func createDemo(named name: String, duplicate: Bool = false) -> Bool {
        guard queue.status != .running, !isImportOpen, queue.storageError == nil,
              !library.hasLoadFailed, !library.hasSaveFailed else { return false }
        let id = duplicate ? library.duplicateActive(as: name) : library.create(name: name)
        guard id != nil, let demo = library.activeDemo else {
            libraryMessage = "Use a unique, nonempty, single-line demo name and retry."
            return false
        }
        queue.loadDocument(demo.snippets)
        libraryMessage = nil
        return true
    }

    @discardableResult
    func renameDemo(to name: String) -> Bool {
        let renamed = queue.status != .running && !isImportOpen && queue.storageError == nil
            && !library.hasLoadFailed && !library.hasSaveFailed && library.renameActive(to: name)
        libraryMessage = renamed ? nil : "Use a unique, nonempty, single-line demo name and retry."
        return renamed
    }

    @discardableResult
    func deleteDemo() -> Bool {
        guard queue.status != .running, !isImportOpen, queue.storageError == nil,
              !library.hasLoadFailed, !library.hasSaveFailed, library.deleteActive(),
              let demo = library.activeDemo else { return false }
        queue.loadDocument(demo.snippets)
        libraryMessage = nil
        return true
    }

    func importDemo(data: Data) -> Bool {
        guard queue.status != .running, !isImportOpen, queue.storageError == nil,
              !library.hasLoadFailed, !library.hasSaveFailed,
              library.importDemo(from: data) != nil, let demo = library.activeDemo else {
            libraryMessage = "The demo file is invalid or its name is already in use."
            return false
        }
        queue.loadDocument(demo.snippets)
        libraryMessage = nil
        return true
    }

    func exportActiveDemo() throws -> Data {
        try library.exportActiveDemo()
    }

    func restoreLibraryBackup() -> Bool {
        guard library.restoreBackup(), let demo = library.activeDemo else { return false }
        queue.loadDocument(demo.snippets)
        libraryMessage = nil
        return true
    }

    func retryLibraryLoad() -> Bool {
        guard library.retryLoad(), let demo = library.activeDemo else { return false }
        queue.loadDocument(demo.snippets)
        return true
    }

    func defaultCopyName() -> String {
        let base = "\(library.activeDemo?.name ?? "My Demo") copy"
        var candidate = base
        var suffix = 2
        while library.demos.contains(where: { $0.name.caseInsensitiveCompare(candidate) == .orderedSame }) {
            candidate = "\(base) \(suffix)"
            suffix += 1
        }
        return candidate
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct QueueControls: View {
    let queue: DemoQueue
    var selectedID: UUID?
    var expanded = false

    var body: some View {
        HStack {
            Button("Back", systemImage: "backward.end.fill") { queue.manualPrevious() }
                .frame(maxWidth: expanded ? .infinity : nil)
                .disabled(!queue.canGoBack)
                .help("Put the previous snippet back on the clipboard")
            if queue.status == .running {
                Button("Pause", systemImage: "pause.fill") { queue.pause() }
                    .frame(maxWidth: expanded ? .infinity : nil)
                    .buttonStyle(.borderedProminent)
            } else if queue.status == .paused {
                Button("Resume", systemImage: "play.fill") { queue.resume() }
                    .frame(maxWidth: expanded ? .infinity : nil)
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Start", systemImage: "play.fill") { queue.start(at: selectedID) }
                    .frame(maxWidth: expanded ? .infinity : nil)
                    .buttonStyle(.borderedProminent)
            }
            Button("Next", systemImage: "forward.end.fill") { queue.manualNext() }
                .frame(maxWidth: expanded ? .infinity : nil)
                .disabled(queue.snippets.isEmpty || queue.status == .finished)
        }
        .buttonStyle(.bordered)
    }
}

struct DemoLibraryPicker: View {
    let model: AppModel
    var showsManagementActions = true
    var onManage: () -> Void = {}
    @State private var name = ""
    @State private var requestedAction: NameAction = .create
    @State private var showingName = false
    @State private var confirmingDelete = false

    private enum NameAction {
        case create, rename, duplicate

        var title: String {
            switch self {
            case .create: return "New Demo"
            case .rename: return "Rename Demo"
            case .duplicate: return "Duplicate Demo"
            }
        }

        var buttonTitle: String {
            switch self {
            case .create: return "Create"
            case .rename: return "Rename"
            case .duplicate: return "Duplicate"
            }
        }
    }

    var body: some View {
        Menu {
            ForEach(model.library.sortedDemos) { demo in
                Button {
                    if !model.switchDemo(to: demo.id) {
                        model.libraryMessage = "Pause the queue and finish saving before switching demos."
                    }
                } label: {
                    Label("\(demo.name) · \(demo.snippets.count) snippets",
                          systemImage: model.library.activeDemoID == demo.id ? "checkmark" : "circle")
                }
                .disabled(model.queue.status == .running || model.isImportOpen || model.queue.storageError != nil)
            }
            Divider()
            if showsManagementActions {
                Button("New Demo…") { showName(.create) }
                    .disabled(!canManage)
                Button("Rename…") { showName(.rename) }
                    .disabled(!canManage)
                Button("Duplicate…") { showName(.duplicate) }
                    .disabled(!canManage)
                Button("Delete Demo…", role: .destructive) { confirmingDelete = true }
                    .disabled(!canManage || model.library.demos.isEmpty)
            } else {
                Button("Manage Demos…", systemImage: "slider.horizontal.3") { onManage() }
            }
        } label: {
            HStack(spacing: 5) {
                Text(model.library.activeDemo?.name ?? "Demo library")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("· \(model.library.activeDemo?.snippets.count ?? 0)")
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Demo: \(model.library.activeDemo?.name ?? "Unavailable"), \(model.library.activeDemo?.snippets.count ?? 0) snippets")
        }
        .disabled(model.library.hasLoadFailed)
        .alert(requestedAction.title, isPresented: $showingName) {
            TextField("Demo name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button(requestedAction.buttonTitle) {
                let succeeded: Bool
                switch requestedAction {
                case .create: succeeded = model.createDemo(named: name)
                case .rename: succeeded = model.renameDemo(to: name)
                case .duplicate: succeeded = model.createDemo(named: name, duplicate: true)
                }
                if !succeeded {
                    model.libraryMessage = model.libraryMessage ?? "The demo could not be saved."
                }
            }
        } message: {
            Text("Demo names must be unique, nonempty, and fit on one line.")
        }
        .confirmationDialog(
            "Delete \(model.library.activeDemo?.name ?? "this demo")?",
            isPresented: $confirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Demo", role: .destructive) {
                if !model.deleteDemo() {
                    model.libraryMessage = "The demo could not be deleted."
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the demo and its \(model.library.activeDemo?.snippets.count ?? 0) snippets.")
        }
    }

    private func showName(_ action: NameAction) {
        requestedAction = action
        name = switch action {
        case .create: "My Demo"
        case .rename: model.library.activeDemo?.name ?? ""
        case .duplicate: model.defaultCopyName()
        }
        showingName = true
    }

    private var canManage: Bool {
        model.queue.status != .running && !model.isImportOpen && model.queue.storageError == nil
            && !model.library.hasSaveFailed
    }
}

struct MenuView: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @State private var showingSettings = false
    @AppStorage("hasSeenPasteDetectionWelcome") private var hasSeenWelcome = false

    var body: some View {
        Group {
            if showingSettings {
                SettingsView(model: model, inMenu: true) { showingSettings = false }
            } else {
                mainPanel
            }
        }
        .onDisappear { showingSettings = false }
    }

    private var mainPanel: some View {
        @Bindable var badge = model.badge
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "clipboard")
                    .font(.title2).foregroundStyle(.tint)
                    .frame(width: 38, height: 38)
                    .background(.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Clipboard Next").font(.headline)
                    Text("\(model.library.activeDemo?.name ?? "Demo unavailable") · \(model.queue.progress)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                DemoLibraryPicker(model: model, showsManagementActions: false) { openEditor() }
                Button {
                    model.queue.reset()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .disabled(model.queue.index == nil && model.queue.status == .idle)
                .help("Reset to the beginning without changing snippets or the clipboard")
                .accessibilityLabel("Reset Queue")
            }
            if !model.monitor.monitoring && !hasSeenWelcome {
                welcomeCard
            }
            HStack {
                Label(model.queue.status.rawValue,
                      systemImage: model.queue.status == .running ? "play.circle.fill" : "circle")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(model.queue.status == .running ? Color.green : Color.secondary)
                Spacer()
                Text(BadgePresentation(queue: model.queue).position)
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if model.queue.status == .running {
                Label("Pause to switch demos.", systemImage: "pause.circle")
                    .font(.caption).foregroundStyle(.secondary)
            } else if model.isImportOpen {
                Label("Finish or cancel the import before switching demos.", systemImage: "doc.text")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(model.queue.index.map { $0 + 1 } ?? 0),
                         total: Double(max(model.queue.snippets.count, 1)))
                .accessibilityLabel("Queue progress")
            preview("Current", snippet: model.queue.current)
            preview("Up next", snippet: model.queue.next)
            QueueControls(queue: model.queue, expanded: true)
                .disabled(model.library.hasLoadFailed || model.isImportOpen)
            if let message = model.queue.message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            if let message = model.libraryMessage {
                Text(message).font(.caption).foregroundStyle(.orange)
            }
            if model.queue.storageError != nil || model.library.storageError != nil {
                Label("Demo library could not be saved or loaded. Open the editor.", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            if !model.monitor.monitoring && hasSeenWelcome {
                Label("Manual mode · keyboard monitoring is off", systemImage: "hand.raised")
                    .font(.caption).foregroundStyle(.orange)
                Button("Enable paste detection in Settings…") { showingSettings = true }
                    .buttonStyle(.link)
                    .font(.caption)
            }
            Divider()
            HStack(spacing: 12) {
                Button { showingSettings = true } label: {
                    Image(systemName: "gearshape").font(.title3)
                }
                .help("Settings")
                .accessibilityLabel("Settings")
                Button { openEditor() } label: {
                    Label("Open Editor", systemImage: "pencil")
                }
                .foregroundStyle(.primary)
                Spacer()
                Button { badge.isVisible.toggle() } label: {
                    Label("Badge", systemImage: badge.isVisible ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle")
                        .foregroundStyle(.white)
                }
                .buttonStyle(.borderedProminent)
                .tint(badge.isVisible ? Color.accentColor : Color.gray)
                .help(badge.isVisible ? "Hide the floating badge" : "Show the floating badge")
                .accessibilityValue(badge.isVisible ? "On" : "Off")
                Button {
                    model.monitor.stop()
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power").font(.title3)
                }
                .help("Quit Clipboard Next")
                .accessibilityLabel("Quit Clipboard Next")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 380)
    }

    private var welcomeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Advance automatically when you paste", systemImage: "keyboard")
                .font(.subheadline.weight(.semibold))
            Text("Clipboard Next can move to the next snippet each time you press Command-V. macOS will ask you to allow Input Monitoring. Only the V key is checked, and nothing leaves your Mac.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Enable Paste Detection") {
                    hasSeenWelcome = true
                    model.monitor.requestPermission()
                }
                .buttonStyle(.borderedProminent)
                Button("Not Now") { hasSeenWelcome = true }
                    .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private func openEditor(showSettings: Bool = false) {
        dismiss()
        model.showingSettings = showSettings
        openWindow(id: "editor")
        NSApp.activate(ignoringOtherApps: true)
    }

    private func preview(_ label: String, snippet: Snippet?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            if let snippet, !snippet.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(snippet.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            Text(snippet?.text ?? (label == "Current" ? "Press Start to begin your queue." : "No next snippet."))
                .font(.system(.caption, design: .monospaced))
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}
