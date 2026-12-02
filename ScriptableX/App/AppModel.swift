import Combine
import Foundation
import ScriptableXCore
import SwiftUI
import UserNotifications

enum AppTab: String, CaseIterable, Identifiable {
    case scripts
    case editor
    case widgets
    case console
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scripts: return "Scripts"
        case .editor: return "Editor"
        case .widgets: return "Widgets"
        case .console: return "Console"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .scripts: return "doc.text.fill"
        case .editor: return "chevron.left.forwardslash.chevron.right"
        case .widgets: return "square.grid.2x2.fill"
        case .console: return "terminal.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

struct ExternalAction: Identifiable, Equatable {
    enum Kind: String {
        case run
        case open
        case create
    }

    let id = UUID()
    let kind: Kind
    let name: String
    let content: String?
    let arguments: ScriptArguments

    var title: String {
        switch kind {
        case .run: return "Run “\(name)”?"
        case .open: return "Open “\(name)”"
        case .create: return "Create “\(name)”"
        }
    }

    var message: String {
        switch kind {
        case .run:
            return "This link comes from outside Scriptable X. Only run scripts you trust."
        case .open:
            return "Open the script in the editor."
        case .create:
            return "A new script will be created from this link."
        }
    }
}

struct ToastState: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let isError: Bool
}

@MainActor
final class AppModel: ObservableObject {
    @Published var scripts: [Script] = []
    @Published var folders: [String] = []
    @Published var selectedTab: AppTab = .scripts
    @Published var pendingAction: ExternalAction?
    @Published var toast: ToastState?

    let scriptStore = ScriptStore.shared
    let settingsStore: SettingsStore
    let consoleStore: ConsoleStore
    let runner: ScriptRunner
    let editor: EditorModel

    private let notificationDelegate = ScriptNotificationDelegate()

    init() {
        settingsStore = SettingsStore()
        consoleStore = ConsoleStore()
        runner = ScriptRunner(console: consoleStore, settings: settingsStore)
        editor = EditorModel(
            store: scriptStore,
            settings: settingsStore,
            console: consoleStore,
            runner: runner
        )
        editor.onSaved = { [weak self] in
            self?.reload()
        }
        editor.onError = { [weak self] message in
            self?.showToast(message, isError: true)
        }

        notificationDelegate.onOpenURL = { [weak self] url in
            Task { @MainActor in
                self?.handle(url: url)
            }
        }
        UNUserNotificationCenter.current().delegate = notificationDelegate

        seedIfNeeded()
        reload()
    }

    var favoriteScripts: [Script] {
        scripts.filter(\.isFavorite)
    }

    var recentScripts: [Script] {
        scriptStore.recentScripts(limit: 12)
    }

    func scripts(in folder: String) -> [Script] {
        scripts.filter { $0.folder == folder }
    }

    func reload() {
        scripts = scriptStore.allScripts().sorted {
            $0.modifiedAt > $1.modifiedAt
        }
        folders = scriptStore.folders()
    }

    func open(_ script: Script) {
        editor.open(script)
        selectedTab = .editor
    }

    func run(_ script: Script, arguments: ScriptArguments = .empty) {
        if editor.currentScript?.id != script.id {
            open(script)
        }
        selectedTab = .editor
        editor.run(arguments: arguments)
    }

    @discardableResult
    func create(
        name: String,
        folder: String = "",
        content: String = ScriptTemplate.starter
    ) -> Script? {
        do {
            let script = try scriptStore.create(
                name: name,
                folder: folder,
                content: content
            )
            reload()
            open(script)
            showToast("Created “\(script.name)”")
            return script
        } catch {
            showToast(error.localizedDescription, isError: true)
            return nil
        }
    }

    func delete(_ script: Script) {
        do {
            try scriptStore.delete(script)
            if editor.currentScript?.id == script.id {
                editor.close()
            }
            reload()
            showToast("Deleted “\(script.name)”")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func toggleFavorite(_ script: Script) {
        scriptStore.setFavorite(!script.isFavorite, for: script)
        reload()
    }

    func duplicate(_ script: Script) {
        do {
            let copy = try scriptStore.duplicate(script)
            reload()
            showToast("Created “\(copy.name)”")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func rename(_ script: Script, to name: String) {
        do {
            let updated = try scriptStore.rename(script, to: name)
            if editor.currentScript?.id == script.id {
                editor.open(updated)
            }
            reload()
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func move(_ script: Script, to folder: String) {
        do {
            let updated = try scriptStore.move(script, toFolder: folder)
            if editor.currentScript?.id == script.id {
                editor.open(updated)
            }
            reload()
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func createFolder(named name: String, in parent: String = "") {
        do {
            try scriptStore.createFolder(named: name, in: parent)
            reload()
            showToast("Folder “\(name)” created")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func importScript(from url: URL) {
        do {
            let script = try scriptStore.importScript(from: url)
            reload()
            open(script)
            showToast("Imported “\(script.name)”")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func handle(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == AppInfo.urlScheme else {
            return
        }
        let host = components.host?.lowercased() ?? ""
        var query: [String: String] = [:]
        for item in components.queryItems ?? [] {
            if let value = item.value {
                query[item.name] = value
            }
        }
        let path = components.path
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let name = (query["name"] ?? query["script"] ?? path)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var arguments = ScriptArguments(
            queryParameters: query,
            text: query["text"] ?? query["input"],
            shortcutName: nil
        )

        switch host {
        case "run":
            guard !name.isEmpty else {
                showToast("The run link is missing a script name.", isError: true)
                return
            }
            guard let script = scriptStore.script(named: name) else {
                showToast("No script named “\(name)”.", isError: true)
                return
            }
            arguments.text = arguments.text ?? query["shortcutParameter"]
            let action = ExternalAction(
                kind: .run,
                name: script.name,
                content: nil,
                arguments: arguments
            )
            if settingsStore.settings.confirmExternalRuns {
                pendingAction = action
            } else {
                pendingAction = nil
                run(script, arguments: arguments)
            }
        case "open":
            guard let script = scriptStore.script(named: name) else {
                showToast("No script named “\(name)”.", isError: true)
                return
            }
            pendingAction = nil
            open(script)
        case "create":
            guard !name.isEmpty else {
                showToast("The create link is missing a name.", isError: true)
                return
            }
            pendingAction = nil
            _ = create(
                name: name,
                folder: query["folder"] ?? "",
                content: query["content"] ?? ScriptTemplate.starter
            )
        default:
            showToast("Unknown Scriptable X link.", isError: true)
        }
    }

    func confirmPendingAction() {
        guard let action = pendingAction else { return }
        pendingAction = nil
        switch action.kind {
        case .run:
            guard let script = scriptStore.script(named: action.name) else {
                showToast("No script named “\(action.name)”.", isError: true)
                return
            }
            run(script, arguments: action.arguments)
        case .open:
            guard let script = scriptStore.script(named: action.name) else { return }
            open(script)
        case .create:
            _ = create(
                name: action.name,
                content: action.content ?? ScriptTemplate.starter
            )
        }
    }

    func cancelPendingAction() {
        pendingAction = nil
    }

    func showToast(_ message: String, isError: Bool = false) {
        let state = ToastState(message: message, isError: isError)
        toast = state
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self?.toast?.id == state.id {
                self?.toast = nil
            }
        }
    }

    private func seedIfNeeded() {
        guard scriptStore.allScripts().isEmpty else {
            return
        }
        _ = try? scriptStore.create(
            name: "Hello World",
            folder: "Examples",
            content: Self.helloWorldScript
        )
        _ = try? scriptStore.create(
            name: "Widget Gallery",
            folder: "Examples",
            content: Self.widgetScript
        )
    }

    private static let helloWorldScript = """
    // Hello World — Scriptable X
    const now = new Date();

    console.log("Hello from Scriptable X!");
    console.log("Time:", now.toLocaleString());
    console.log("Device:", Device.name(), Device.systemName(), Device.systemVersion());

    const battery = Device.batteryLevel();
    if (battery !== null) {
      console.log("Battery:", Math.round(battery * 100) + "%");
    }

    Script.setShortcutOutput("Hello at " + now.toISOString());
    """

    private static let widgetScript = """
    // Widget Gallery — tap Widgets to preview
    const widget = new ListWidget();
    widget.backgroundColor = new Color("#171A21");
    widget.setPadding(16, 16, 16, 16);

    const title = widget.addText("Scriptable X");
    title.font = Font.boldSystemFont(18);
    title.textColor = new Color("#FFFFFF");

    const subtitle = widget.addText("Widgets are JavaScript");
    subtitle.font = Font.systemFont(11);
    subtitle.textColor = new Color("#9298A5");

    widget.addSpacer();

    const footer = widget.addStack();
    footer.layoutHorizontally();
    const date = footer.addDate(new Date());
    date.applyTimeStyle();
    date.font = Font.monospacedSystemFont(12);
    date.textColor = new Color("#8B7CFF");

    footer.addSpacer();

    const dot = footer.addText("●");
    dot.font = Font.systemFont(10);
    dot.textColor = new Color("#50D890");

    Script.setWidget(widget);
    """
}

final class ScriptNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    var onOpenURL: ((URL) -> Void)?

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let string = response.notification.request.content.userInfo["url"] as? String,
           let url = URL(string: string) {
            DispatchQueue.main.async {
                self.onOpenURL?(url)
            }
        }
        completionHandler()
    }
}
