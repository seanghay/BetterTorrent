import SwiftUI
import UserNotifications

@main
struct BetterTorrentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("showMenuBar") private var showMenuBar = true

    var body: some Scene {
        Window("BetterTorrent", id: "main") {
            ContentView()
                .environment(AppModel.shared)
        }
        .defaultSize(width: 900, height: 560)
        .commands { AppCommands(model: AppModel.shared) }

        Settings {
            SettingsView()
                .environment(AppModel.shared)
        }
        .defaultSize(width: 640, height: 540)
        .windowResizability(.contentMinSize)

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarMenu()
                .environment(AppModel.shared)
        } label: {
            MenuBarLabel()
                .environment(AppModel.shared)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var pending: [URL] = []
    private var launched = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didUpdateNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                guard let w = note.object as? NSWindow, w.identifier?.rawValue.contains("Settings") == true,
                      !w.styleMask.contains(.resizable) else { return }
                w.styleMask.insert(.resizable)
                w.contentMinSize = NSSize(width: 640, height: 540)
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        launched = true
        _ = AppModel.shared
        _ = Updater.shared
        if !pending.isEmpty { AppModel.shared.open(pending); pending = [] }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if launched { AppModel.shared.open(urls) } else { pending += urls }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        let d = UserDefaults.standard
        return !(d.bool(forKey: "showMenuBar") && d.bool(forKey: "keepInMenuBar"))
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.shutdown()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

struct AppCommands: Commands {
    let model: AppModel

    var body: some Commands {
        SidebarCommands()
        CommandGroup(after: .appInfo) { CheckForUpdatesButton() }
        CommandGroup(replacing: .newItem) {
            Button("Open Torrent File…") { model.openPanel() }
                .keyboardShortcut("o")
            Button("Add Magnet Link…") { model.promptMagnet() }
                .keyboardShortcut("u")
            Divider()
            Button("Create Torrent…") { model.showCreate = true }
                .keyboardShortcut("n")
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Copy Magnet Link") { model.copyMagnet(model.selection) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(model.selection.isEmpty)
        }
        CommandGroup(after: .sidebar) {
            Button(model.showInspector ? "Hide Inspector" : "Show Inspector") { withAnimation(.smooth(duration: 0.25)) { model.showInspector.toggle() } }
                .keyboardShortcut("i", modifiers: [.command, .option])
            MenuBarToggle()
        }
        CommandMenu("Torrent") {
            TorrentMenuItems(model: model, ids: nil)
            Divider()
            Button("Resume All") { model.resumeAll() }
                .keyboardShortcut("/", modifiers: [.command, .option])
            Button("Pause All") { model.pauseAll() }
                .keyboardShortcut(".", modifiers: [.command, .option])
            Divider()
            AltSpeedToggle()
                .keyboardShortcut("t", modifiers: [.command, .shift])
        }
    }
}

struct MenuBarToggle: View {
    @AppStorage("showMenuBar") private var showMenuBar = true
    var body: some View {
        Toggle("Show in Menu Bar", isOn: $showMenuBar)
    }
}

struct AltSpeedToggle: View {
    @AppStorage("altSpeed") private var altSpeed = false
    var body: some View {
        Toggle("Alternate Speed Limits", isOn: $altSpeed)
    }
}

struct TorrentMenuItems: View {
    let model: AppModel
    let fixed: Set<String>?

    init(model: AppModel, ids: Set<String>?) {
        self.model = model
        self.fixed = ids
    }

    private var ids: Set<String> { fixed ?? model.selection }

    var body: some View {
        let none = ids.isEmpty
        Button("Resume") { model.resume(ids) }
            .keyboardShortcut("/")
            .disabled(!model.canResume(ids))
        Button("Pause") { model.pause(ids) }
            .keyboardShortcut(".")
            .disabled(!model.canPause(ids))
        Button("Force Start") { model.forceStart(ids) }
            .disabled(!model.canForceStart(ids))
        Divider()
        Menu("Queue") {
            Button("Move to Top") { model.queue(ids, -2) }
            Button("Move Up") { model.queue(ids, -1) }
            Button("Move Down") { model.queue(ids, 1) }
            Button("Move to Bottom") { model.queue(ids, 2) }
        }
        .disabled(none)
        Button("Verify Local Data") { model.recheck(ids) }
            .disabled(none)
        Button("Ask Trackers for More Peers") { model.reannounce(ids) }
            .disabled(none)
        Divider()
        Button("Show in Finder") { model.reveal(ids) }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(none)
        Button("Move Data To…") { model.moveData(ids) }
            .disabled(none)
        if ids.count == 1, let id = ids.first, model.torrent(id)?.status == .missing {
            Button("Locate Files…") { model.locate(id) }
        }
        Divider()
        Button("Remove…") { model.removeRequest = RemoveRequest(ids: ids, deleteFiles: false) }
            .keyboardShortcut(.delete)
            .disabled(none)
        Button("Remove and Delete Files…") { model.removeRequest = RemoveRequest(ids: ids, deleteFiles: true) }
            .keyboardShortcut(.delete, modifiers: [.command, .option])
            .disabled(none)
    }
}
