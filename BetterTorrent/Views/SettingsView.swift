import SwiftUI
import SystemConfiguration
import UniformTypeIdentifiers

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, appearance, transfers, speed, network, notifications, menuBar, advanced
    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .transfers: "Transfers"
        case .speed: "Speed Limits"
        case .network: "Network"
        case .notifications: "Notifications"
        case .menuBar: "Menu Bar"
        case .advanced: "Advanced"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "circle.lefthalf.filled"
        case .transfers: "arrow.up.arrow.down"
        case .speed: "gauge.with.dots.needle.67percent"
        case .network: "network"
        case .notifications: "bell.badge.fill"
        case .menuBar: "menubar.rectangle"
        case .advanced: "slider.horizontal.3"
        }
    }

    var color: Color {
        switch self {
        case .general, .menuBar: .gray
        case .appearance: .black
        case .transfers: .green
        case .speed: .orange
        case .network: .blue
        case .notifications: .red
        case .advanced: .indigo
        }
    }

    var group: Int {
        switch self {
        case .general, .appearance: 0
        case .transfers, .speed, .network: 1
        case .notifications, .menuBar, .advanced: 2
        }
    }
}

struct SettingsView: View {
    @State private var pane: SettingsPane? = .general

    var body: some View {
        NavigationSplitView {
            List(selection: $pane) {
                ForEach(0..<3) { g in
                    Section {
                        ForEach(SettingsPane.allCases.filter { $0.group == g }) { p in
                            Label {
                                Text(p.title)
                            } icon: {
                                SettingsIcon(pane: p)
                            }
                            .tag(p)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 190, max: 190)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch pane ?? .general {
                case .general: GeneralSettings()
                case .appearance: AppearanceSettings()
                case .transfers: TransferSettings()
                case .speed: SpeedSettings()
                case .network: NetworkSettings()
                case .notifications: NotificationSettings()
                case .menuBar: MenuBarSettings()
                case .advanced: AdvancedSettings()
                }
            }
            .formStyle(.grouped)
            .navigationTitle((pane ?? .general).title)
        }
        .frame(minWidth: 640, maxWidth: .infinity, minHeight: 540, maxHeight: .infinity)
    }
}

struct SettingsIcon: View {
    let pane: SettingsPane

    var body: some View {
        Image(systemName: pane.symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(pane.color.gradient, in: .rect(cornerRadius: 6))
    }
}

struct AppearanceSettings: View {
    @AppStorage("appearance") private var appearance = 0

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Appearance")
                    HStack(alignment: .top, spacing: 18) {
                        tile(0, "Auto")
                        tile(1, "Light")
                        tile(2, "Dark")
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.vertical, 4)
            } footer: {
                Text("Auto switches between light and dark to match System Settings.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent {
                    Button("Open System Settings…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Appearance-Settings.extension")!)
                    }
                } label: {
                    Text("Accent and highlight color")
                    Text("BetterTorrent uses the colors chosen in System Settings.")
                }
            }
        }
    }

    private func tile(_ tag: Int, _ title: String) -> some View {
        let selected = appearance == tag
        return Button {
            appearance = tag
        } label: {
            VStack(spacing: 7) {
                preview(tag)
                    .frame(width: 104, height: 68)
                    .clipShape(.rect(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3))
                Text(title)
                    .font(.callout)
                    .fontWeight(selected ? .semibold : .regular)
                    .foregroundStyle(selected ? .primary : .secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) appearance")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func preview(_ tag: Int) -> some View {
        switch tag {
        case 1: scene(dark: false)
        case 2: scene(dark: true)
        default:
            scene(dark: false)
                .overlay(scene(dark: true).mask(HStack(spacing: 0) { Color.clear; Color.black }))
        }
    }

    private func scene(dark: Bool) -> some View {
        let wallpaper = dark
            ? LinearGradient(colors: [Color(red: 0.10, green: 0.13, blue: 0.30), Color(red: 0.28, green: 0.14, blue: 0.38)], startPoint: .topLeading, endPoint: .bottomTrailing)
            : LinearGradient(colors: [Color(red: 0.55, green: 0.75, blue: 0.98), Color(red: 0.86, green: 0.72, blue: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing)
        let window = dark ? Color(white: 0.17) : Color(white: 0.98)
        let sidebar = dark ? Color(white: 0.23) : Color(white: 0.90)
        let line = dark ? Color(white: 0.38) : Color(white: 0.80)
        return ZStack(alignment: .topLeading) {
            wallpaper
            VStack(spacing: 0) {
                HStack(spacing: 2.5) {
                    Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
                    Circle().fill(Color(red: 1, green: 0.74, blue: 0.18))
                    Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25))
                    Spacer()
                }
                .frame(height: 4)
                .padding(.horizontal, 5)
                .padding(.vertical, 4)
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 3) {
                        RoundedRectangle(cornerRadius: 1.5).fill(Color.accentColor).frame(width: 14, height: 4)
                        RoundedRectangle(cornerRadius: 1.5).fill(line).frame(width: 12, height: 3)
                        RoundedRectangle(cornerRadius: 1.5).fill(line).frame(width: 14, height: 3)
                        Spacer(minLength: 0)
                    }
                    .padding(4)
                    .frame(width: 22, alignment: .leading)
                    .frame(maxHeight: .infinity)
                    .background(sidebar)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(0..<4) { i in
                            HStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 1.5).fill(line).frame(width: 24, height: 3)
                                Capsule().fill(Color.accentColor.opacity(i == 0 ? 1 : 0.55)).frame(width: CGFloat(18 - i * 4), height: 3)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(width: 82, height: 52)
            .background(window)
            .clipShape(.rect(cornerRadius: 4))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .offset(x: 14, y: 10)
        }
    }
}

struct NotificationSettings: View {
    @AppStorage("notify") private var notify = true

    var body: some View {
        Form {
            Section {
                Toggle("Notify when downloads finish", isOn: $notify)
            } footer: {
                Text("Errors are also reported when notifications are on.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

struct MenuBarSettings: View {
    @AppStorage("showMenuBar") private var showMenuBar = true
    @AppStorage("keepInMenuBar") private var keepInMenuBar = false

    var body: some View {
        Form {
            Section {
                Toggle("Show in menu bar", isOn: $showMenuBar)
                Toggle("Keep running in the menu bar when the window is closed", isOn: $keepInMenuBar)
                    .disabled(!showMenuBar)
            } footer: {
                Text("Click the menu bar icon to see current speeds and quick controls.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

struct FolderPicker: View {
    let title: String
    @Binding var path: String

    var body: some View {
        LabeledContent(title) {
            HStack {
                if !path.isEmpty {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 16, height: 16)
                    Text((path as NSString).lastPathComponent).help(path)
                }
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.canCreateDirectories = true
                    if !path.isEmpty { panel.directoryURL = URL(fileURLWithPath: path) }
                    if panel.runModal() == .OK, let url = panel.url { path = url.path }
                }
            }
        }
    }
}

struct NumberField: View {
    let title: String
    @Binding var value: Int
    var unit = ""

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, value: $value, format: .number.grouping(.never))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                if !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
            }
        }
    }
}

struct GeneralSettings: View {
    @AppStorage("downloadDir") private var downloadDir = ""
    @AppStorage("incompleteOn") private var incompleteOn = false
    @AppStorage("incompleteDir") private var incompleteDir = ""
    @AppStorage("showAddSheet") private var showAddSheet = true
    @State private var isDefault = false

    var body: some View {
        Form {
            Section("Downloads") {
                FolderPicker(title: "Save downloads to", path: $downloadDir)
                Toggle("Keep incomplete downloads in a separate folder", isOn: $incompleteOn)
                if incompleteOn { FolderPicker(title: "Incomplete folder", path: $incompleteDir) }
                Toggle("Show options when adding torrents", isOn: $showAddSheet)
            }
            Section {
                LabeledContent("Default torrent app") {
                    if isDefault {
                        Text("BetterTorrent").foregroundStyle(.secondary)
                    } else {
                        Button("Make Default") { makeDefault() }
                    }
                }
            } footer: {
                Text("Opens magnet links and .torrent files with BetterTorrent.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            UpdateSettings()
        }
        .onAppear(perform: checkDefault)
    }

    private func checkDefault() {
        let url = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "magnet:?xt=urn:btih:0")!)
        isDefault = url?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
    }

    private func makeDefault() {
        let app = Bundle.main.bundleURL
        Task {
            try? await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "magnet")
            if let type = UTType("org.bittorrent.torrent") {
                try? await NSWorkspace.shared.setDefaultApplication(at: app, toOpen: type)
            }
            await MainActor.run { checkDefault() }
        }
    }
}

struct TransferSettings: View {
    @AppStorage("activeDownloads") private var activeDownloads = 3
    @AppStorage("activeSeeds") private var activeSeeds = 5
    @AppStorage("ratioOn") private var ratioOn = false
    @AppStorage("ratio") private var ratio = 2.0
    @AppStorage("seedTimeOn") private var seedTimeOn = false
    @AppStorage("seedMinutes") private var seedMinutes = 1440
    @AppStorage("seedAction") private var seedAction = 0

    var body: some View {
        Form {
            Section("Queue") {
                Stepper("Maximum active downloads: \(activeDownloads)", value: $activeDownloads, in: 1...50)
                Stepper("Maximum active uploads: \(activeSeeds)", value: $activeSeeds, in: 1...100)
            }
            Section("Seeding") {
                Toggle("Stop seeding at ratio", isOn: $ratioOn)
                if ratioOn {
                    LabeledContent("Ratio") {
                        TextField("Ratio", value: $ratio, format: .number.precision(.fractionLength(0...2)))
                            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 80)
                    }
                }
                Toggle("Stop seeding after a time", isOn: $seedTimeOn)
                if seedTimeOn { NumberField(title: "Seeding time", value: $seedMinutes, unit: "minutes") }
                if ratioOn || seedTimeOn {
                    Picker("When reached", selection: $seedAction) {
                        Text("Pause torrent").tag(0)
                        Text("Remove torrent").tag(1)
                    }
                }
            }
        }
    }
}

struct SpeedSettings: View {
    @AppStorage("downOn") private var downOn = false
    @AppStorage("down") private var down = 1024
    @AppStorage("upOn") private var upOn = false
    @AppStorage("up") private var up = 512
    @AppStorage("altDown") private var altDown = 256
    @AppStorage("altUp") private var altUp = 64
    @AppStorage("scheduleOn") private var scheduleOn = false
    @AppStorage("scheduleFrom") private var scheduleFrom = 480
    @AppStorage("scheduleTo") private var scheduleTo = 1080
    @AppStorage("scheduleDays") private var scheduleDays = 0b0111110

    var body: some View {
        Form {
            Section("Global") {
                Toggle("Limit download speed", isOn: $downOn)
                if downOn { NumberField(title: "Download", value: $down, unit: "KB/s") }
                Toggle("Limit upload speed", isOn: $upOn)
                if upOn { NumberField(title: "Upload", value: $up, unit: "KB/s") }
            }
            Section {
                NumberField(title: "Download", value: $altDown, unit: "KB/s")
                NumberField(title: "Upload", value: $altUp, unit: "KB/s")
                Toggle("Turn on automatically", isOn: $scheduleOn)
                if scheduleOn {
                    DatePicker("From", selection: time($scheduleFrom), displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: time($scheduleTo), displayedComponents: .hourAndMinute)
                    LabeledContent("On") {
                        HStack(spacing: 4) {
                            ForEach(0..<7) { i in
                                Toggle(Calendar.current.veryShortWeekdaySymbols[i], isOn: day(i))
                                    .toggleStyle(.button)
                            }
                        }
                    }
                }
            } header: {
                Label("Alternate Speed Limits", systemImage: "tortoise")
            }
        }
    }

    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(get: {
            Calendar.current.startOfDay(for: Date()).addingTimeInterval(TimeInterval(minutes.wrappedValue * 60))
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            minutes.wrappedValue = c.hour! * 60 + c.minute!
        })
    }

    private func day(_ i: Int) -> Binding<Bool> {
        Binding(get: { scheduleDays & (1 << i) != 0 }, set: { scheduleDays = $0 ? scheduleDays | (1 << i) : scheduleDays & ~(1 << i) })
    }
}

struct NetworkSettings: View {
    @AppStorage("port") private var port = 0
    @AppStorage("upnp") private var upnp = true
    @AppStorage("dht") private var dht = true
    @AppStorage("pex") private var pex = true
    @AppStorage("lsd") private var lsd = true
    @AppStorage("encryption") private var encryption = 0
    @AppStorage("maxConnections") private var maxConnections = 500
    @AppStorage("proxyType") private var proxyType = 0
    @AppStorage("proxyHost") private var proxyHost = ""
    @AppStorage("proxyPort") private var proxyPort = 1080
    @AppStorage("proxyUser") private var proxyUser = ""
    @AppStorage("proxyPass") private var proxyPass = ""

    var body: some View {
        Form {
            Section("Connection") {
                LabeledContent("Listening port") {
                    HStack {
                        TextField("Port", value: $port, format: .number.grouping(.never))
                            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 80)
                        Button("Random") { port = Int.random(in: 49152...65000) }
                    }
                }
                Toggle("Map port automatically (UPnP / NAT-PMP)", isOn: $upnp)
                NumberField(title: "Maximum connections", value: $maxConnections)
                Picker("Encryption", selection: $encryption) {
                    Text("Prefer encryption").tag(0)
                    Text("Require encryption").tag(1)
                    Text("Disable encryption").tag(2)
                }
            }
            Section("Peer Discovery") {
                Toggle("Distributed hash table (DHT)", isOn: $dht)
                Toggle("Peer exchange (PEX)", isOn: $pex)
                Toggle("Local peer discovery", isOn: $lsd)
            }
            Section("Proxy") {
                Picker("Type", selection: $proxyType) {
                    Text("None").tag(0)
                    Text("SOCKS5").tag(1)
                    Text("HTTP").tag(2)
                }
                if proxyType != 0 {
                    TextField("Server", text: $proxyHost, prompt: Text("proxy.example.com"))
                    NumberField(title: "Port", value: $proxyPort)
                    TextField("Username", text: $proxyUser, prompt: Text("Optional"))
                    SecureField("Password", text: $proxyPass, prompt: Text("Optional"))
                }
            }
        }
    }
}

struct AdvancedSettings: View {
    @AppStorage("interface") private var interface = ""
    @AppStorage("ipFilterOn") private var ipFilterOn = false
    @AppStorage("ipFilterPath") private var ipFilterPath = ""
    @AppStorage("ipFilterCount") private var ipFilterCount = 0

    private let interfaces: [(String, String)] = {
        guard let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return [] }
        return all.compactMap { i in
            guard let bsd = SCNetworkInterfaceGetBSDName(i) as String? else { return nil }
            let name = SCNetworkInterfaceGetLocalizedDisplayName(i) as String? ?? bsd
            return (bsd, "\(name) (\(bsd))")
        }
    }()

    var body: some View {
        Form {
            Section {
                Picker("Network interface", selection: $interface) {
                    Text("Any").tag("")
                    ForEach(interfaces, id: \.0) { Text($0.1).tag($0.0) }
                }
            } footer: {
                Text("Bind to an interface such as a VPN so traffic stops if it disconnects.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("IP Filter") {
                Toggle("Block IP addresses from a filter list", isOn: $ipFilterOn)
                if ipFilterOn {
                    LabeledContent("Filter file") {
                        HStack {
                            if !ipFilterPath.isEmpty { Text((ipFilterPath as NSString).lastPathComponent).help(ipFilterPath) }
                            Button("Choose…") {
                                let panel = NSOpenPanel()
                                if panel.runModal() == .OK, let url = panel.url { ipFilterPath = url.path }
                            }
                        }
                    }
                    if !ipFilterPath.isEmpty {
                        LabeledContent("Rules loaded", value: ipFilterCount.formatted())
                    }
                }
            }
        }
    }
}

