import Combine
import Sparkle
import SwiftUI

final class Updater: ObservableObject {
    static let shared = Updater()
    let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    @Published var canCheck = false

    var updater: SPUUpdater { controller.updater }

    private init() {
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
    }

    func check() { controller.checkForUpdates(nil) }
}

struct CheckForUpdatesButton: View {
    @ObservedObject private var updater = Updater.shared
    var body: some View {
        Button("Check for Updates…") { updater.check() }
            .disabled(!updater.canCheck)
    }
}

struct UpdateSettings: View {
    private let updater = Updater.shared.updater
    @State private var autoCheck: Bool
    @State private var autoDownload: Bool

    init() {
        let u = Updater.shared.updater
        _autoCheck = State(initialValue: u.automaticallyChecksForUpdates)
        _autoDownload = State(initialValue: u.automaticallyDownloadsUpdates)
    }

    var body: some View {
        Section("Updates") {
            Toggle("Automatically check for updates", isOn: $autoCheck)
                .onChange(of: autoCheck) { updater.automaticallyChecksForUpdates = autoCheck }
            Toggle("Automatically download and install updates", isOn: $autoDownload)
                .disabled(!autoCheck)
                .onChange(of: autoDownload) { updater.automaticallyDownloadsUpdates = autoDownload }
            LabeledContent("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")") {
                CheckForUpdatesButton()
            }
        }
    }
}
