import SwiftUI

struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if model.downRate > 0 || model.upRate > 0 {
                Text("\(Image("MenuBarIcon"))  ↓ \(short(model.downRate))  ↑ \(short(model.upRate))").monospacedDigit()
            } else {
                Image("MenuBarIcon")
            }
        }
        .onAppear {
            if model.openMainWindow == nil { model.openMainWindow = { openWindow(id: "main") } }
        }
    }

    private func short(_ n: Int64) -> String {
        Fmt.bytes(n).replacingOccurrences(of: " ", with: "")
    }
}

struct MenuBarMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("↓ \(Fmt.speed(model.downRate))   ↑ \(Fmt.speed(model.upRate))")
        Text(model.activitySummary.isEmpty ? "No torrents" : model.activitySummary)
        Divider()
        Button("Resume All") { model.resumeAll() }
        Button("Pause All") { model.pauseAll() }
        AltSpeedToggle()
        Divider()
        Button("Open BetterTorrent") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Button("Hide from Menu Bar") { UserDefaults.standard.set(false, forKey: "showMenuBar") }
        SettingsLink { Text("Settings…") }
            .keyboardShortcut(",")
        Divider()
        Button("Quit BetterTorrent") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
