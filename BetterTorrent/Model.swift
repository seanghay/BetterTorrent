import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

enum Status: Int {
    case downloading, metadata, checking, moving, seeding, queued, paused, completed, missing, error
}

struct Torrent: Identifiable, Equatable {
    let id, name, savePath, error, tracker: String
    let status: Status
    let hasMetadata, autoManaged: Bool
    let progress, availability, ratio: Double
    let total, done, down, up, downloaded, uploaded, seedingTime: Int64
    let seeds, peers, seedsTotal, peersTotal, queue, downLimit, upLimit, eta: Int
    let added: Date
    let completed: Date?

    init(_ s: BTTorrentStatus) {
        id = s.ident; name = s.name; savePath = s.savePath; error = s.error; tracker = s.tracker
        hasMetadata = s.hasMetadata; autoManaged = s.autoManaged
        progress = s.progress; availability = s.availability
        total = s.total; done = s.done; down = s.downRate; up = s.upRate
        downloaded = s.downloaded; uploaded = s.uploaded; seedingTime = s.seedingTime
        seeds = Int(s.seeds); peers = Int(s.peers); seedsTotal = Int(s.seedsTotal); peersTotal = Int(s.peersTotal)
        queue = Int(s.queue); downLimit = Int(s.downLimit); upLimit = Int(s.upLimit)
        added = Date(timeIntervalSince1970: TimeInterval(s.added))
        completed = s.completed > 0 ? Date(timeIntervalSince1970: TimeInterval(s.completed)) : nil
        let base = downloaded > 0 ? downloaded : done
        ratio = base > 0 ? Double(uploaded) / Double(base) : 0
        let complete = s.hasMetadata && s.done >= s.total
        if s.missing { status = .missing }
        else if !s.error.isEmpty { status = .error }
        else if s.moving { status = .moving }
        else if s.paused { status = s.autoManaged ? .queued : (complete ? .completed : .paused) }
        else {
            switch s.state {
            case .checkingFiles, .checkingResume: status = .checking
            case .metadata: status = .metadata
            case .finished, .seeding: status = .seeding
            default: status = .downloading
            }
        }
        eta = status == .downloading && down > 0 ? Int((total - done) / down) : Int.max
    }

    var isComplete: Bool { hasMetadata && done >= total }
    var statusRank: Int { status.rawValue }
    var contentURL: URL { URL(fileURLWithPath: savePath).appendingPathComponent(name) }

    var statusText: String {
        switch status {
        case .downloading: "Downloading"
        case .metadata: "Fetching metadata"
        case .checking: "Checking \(Int(progress * 100))%"
        case .moving: "Moving"
        case .seeding: "Seeding"
        case .queued: "Queued"
        case .paused: "Paused"
        case .completed: "Completed"
        case .missing: "Files Missing"
        case .error: "Error"
        }
    }

    var symbol: String {
        switch status {
        case .downloading: "arrow.down.circle.fill"
        case .metadata: "magnifyingglass.circle.fill"
        case .checking, .moving: "arrow.triangle.2.circlepath.circle.fill"
        case .seeding: "arrow.up.circle.fill"
        case .queued: "clock.fill"
        case .paused: "pause.circle.fill"
        case .completed: "checkmark.circle.fill"
        case .missing: "questionmark.folder.fill"
        case .error: "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch status {
        case .downloading, .metadata: .accentColor
        case .seeding, .completed: .green
        case .error: .red
        case .checking, .moving, .missing: .orange
        default: .secondary
        }
    }
}

enum SidebarItem: Hashable {
    case all, downloading, seeding, completed, paused, errored, tracker(String)

    func matches(_ t: Torrent) -> Bool {
        switch self {
        case .all: true
        case .downloading: !t.isComplete && ![.paused, .error, .missing].contains(t.status)
        case .seeding: t.status == .seeding
        case .completed: t.isComplete && t.status != .missing
        case .paused: t.status == .paused || t.status == .completed
        case .errored: t.status == .error || t.status == .missing
        case .tracker(let host): t.tracker == host
        }
    }
}

enum InspectorTab: String, CaseIterable {
    case general, files, peers, trackers
}

struct PendingAdd: Identifiable {
    let id = UUID()
    let source: String
    let isMagnet: Bool
    let name: String
    let size: Int64
    let files: [BTFile]
}

struct RemoveRequest: Identifiable {
    let id = UUID()
    let ids: Set<String>
    let deleteFiles: Bool
}

extension BTPeer: Identifiable { public var id: String { address } }
extension BTTracker: Identifiable { public var id: String { url } }

enum Pref {
    static let d = UserDefaults.standard

    static func register() {
        d.register(defaults: [
            "downloadDir": FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].path,
            "incompleteOn": false, "incompleteDir": "", "showAddSheet": true, "notify": true,
            "showMenuBar": true, "keepInMenuBar": false, "appearance": 0,
            "activeDownloads": 3, "activeSeeds": 5,
            "ratioOn": false, "ratio": 2.0, "seedTimeOn": false, "seedMinutes": 1440, "seedAction": 0,
            "downOn": false, "down": 1024, "upOn": false, "up": 512,
            "altSpeed": false, "altDown": 256, "altUp": 64,
            "scheduleOn": false, "scheduleFrom": 480, "scheduleTo": 1080, "scheduleDays": 0b0111110,
            "port": 0, "upnp": true, "dht": true, "pex": true, "lsd": true, "encryption": 0, "maxConnections": 500,
            "proxyType": 0, "proxyHost": "", "proxyPort": 1080, "proxyUser": "", "proxyPass": "",
            "interface": "", "ipFilterOn": false, "ipFilterPath": "",
        ])
        if d.integer(forKey: "port") == 0 { d.set(Int.random(in: 49152...65000), forKey: "port") }
    }

    static func engine() -> NSDictionary {
        let alt = d.bool(forKey: "altSpeed")
        let down = alt ? d.integer(forKey: "altDown") : d.bool(forKey: "downOn") ? d.integer(forKey: "down") : 0
        let up = alt ? d.integer(forKey: "altUp") : d.bool(forKey: "upOn") ? d.integer(forKey: "up") : 0
        var out: [String: Any] = ["downLimit": down, "upLimit": up]
        for k in ["activeDownloads", "activeSeeds", "maxConnections", "port", "encryption", "proxyType", "proxyPort"] { out[k] = d.integer(forKey: k) }
        for k in ["upnp", "dht", "pex", "lsd"] { out[k] = d.bool(forKey: k) }
        for k in ["interface", "proxyHost", "proxyUser", "proxyPass"] { out[k] = d.string(forKey: k) ?? "" }
        return out as NSDictionary
    }
}

@Observable
final class AppModel {
    static let shared = AppModel()

    @ObservationIgnored let session: BTSession
    @ObservationIgnored private let engine = DispatchQueue(label: "engine", qos: .userInitiated)
    private var all: [String: Torrent] = [:]
    @ObservationIgnored private var polling = false
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var fileTicks = 0
    @ObservationIgnored private var lastSchedule: Bool?
    @ObservationIgnored private var lastSettings: NSDictionary
    @ObservationIgnored private var lastFilter = ""
    @ObservationIgnored private var dockKey = ""
    @ObservationIgnored private let dockView = DockView()
    @ObservationIgnored var openMainWindow: (() -> Void)?

    var list: [Torrent] = []
    var counts: [SidebarItem: Int] = [:]
    var trackerHosts: [String] = []
    var filter: SidebarItem = .all { didSet { refreshList() } }
    var search = "" { didSet { refreshList() } }
    var sortOrder = [KeyPathComparator(\Torrent.added, order: .reverse)] { didSet { refreshList() } }
    var selection: Set<String> = [] { didSet { if selection != oldValue { clearDetail(); tick() } } }
    var activitySummary = ""
    var downRate: Int64 = 0
    var upRate: Int64 = 0
    var dhtNodes = 0
    var port = 0

    var showInspector = false { didSet { tick() } }
    var inspectorTab = InspectorTab.general { didSet { tick() } }
    var info: BTInfo?
    var files: [BTFile] = []
    var fileTree: [FileNode] = []
    @ObservationIgnored private var fileTreeID = ""
    var peers: [BTPeer] = []
    var trackers: [BTTracker] = []
    var downHistory: [Int64] = []
    var upHistory: [Int64] = []

    var pendingAdds: [PendingAdd] = []
    var showMagnetPrompt = false
    var magnetText = ""
    var showCreate = false
    var removeRequest: RemoveRequest?
    var errorMessage: String?
    var previewURL: URL?

    private init() {
        Pref.register()
        let dir = UserDefaults.standard.string(forKey: "stateDir").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("BetterTorrent")
        lastSettings = Pref.engine()
        session = BTSession(stateDirectory: dir.path, settings: lastSettings as! [String: Any])
        applyIPFilter()
        applyAppearance()
        if let tile = NSApp?.dockTile {
            dockView.frame = NSRect(origin: .zero, size: tile.size)
            tile.contentView = dockView
        }
        RunLoop.main.add(Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }, forMode: .common)
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.fileTicks = 0
            self?.tick()
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.settingsChanged()
        }
        if Pref.d.bool(forKey: "notify") {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
    }

    // MARK: Polling

    func tick() {
        guard !polling else { return }
        polling = true
        let id = showInspector && selection.count == 1 ? selection.first : nil
        let tab = inspectorTab
        let s = session
        let checkFiles = fileTicks % 30 == 0
        fileTicks += 1
        engine.async {
            if checkFiles { s.checkMissing() }
            let update = s.poll()
            var detail: (BTInfo?, [BTFile]?, [BTPeer]?, [BTTracker]?) = (nil, nil, nil, nil)
            if let id {
                switch tab {
                case .general: detail.0 = s.info(id)
                case .files: detail.1 = s.files(id)
                case .peers: detail.2 = s.peers(id).sorted { $0.downRate + $0.upRate > $1.downRate + $1.upRate }
                case .trackers: detail.3 = s.trackers(id)
                }
            }
            DispatchQueue.main.async {
                self.polling = false
                self.apply(update)
                guard let id, id == self.selection.first, self.selection.count == 1 else { return }
                if let v = detail.0 { self.info = v }
                if let v = detail.1 { self.setFiles(v, id: id) }
                if let v = detail.2 { self.peers = v }
                if let v = detail.3 { self.trackers = v }
            }
        }
    }

    func tickSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.tick() }
    }

    private func apply(_ u: BTUpdate) {
        for s in u.changed { all[s.ident] = Torrent(s) }
        for id in u.removed { all[id] = nil; selection.remove(id) }
        for e in u.events { handle(e) }
        if dhtNodes != Int(u.dhtNodes) { dhtNodes = Int(u.dhtNodes) }
        if port != Int(u.port) { port = Int(u.port) }
        if !u.changed.isEmpty || !u.removed.isEmpty {
            enforceSeedGoals()
            refreshList()
            updateDock()
        }
        if selection.count == 1, let t = all[selection.first!] {
            downHistory.append(t.down)
            upHistory.append(t.up)
            if downHistory.count > 120 { downHistory.removeFirst(downHistory.count - 120); upHistory.removeFirst(upHistory.count - 120) }
        }
        ticks += 1
        if ticks % 10 == 1 { checkSchedule() }
    }

    private func refreshList() {
        var c: [SidebarItem: Int] = [:]
        var hosts = Set<String>()
        var d: Int64 = 0, u: Int64 = 0
        for t in all.values {
            d += t.down; u += t.up
            c[.all, default: 0] += 1
            for item in [SidebarItem.downloading, .seeding, .completed, .paused, .errored] where item.matches(t) { c[item, default: 0] += 1 }
            if !t.tracker.isEmpty { hosts.insert(t.tracker); c[.tracker(t.tracker), default: 0] += 1 }
        }
        var arr = all.values.filter { filter.matches($0) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
        arr.sort(using: sortOrder)
        if arr != list { list = arr }
        if c != counts { counts = c }
        let h = hosts.sorted()
        if h != trackerHosts { trackerHosts = h }
        var active = 0, seeding = 0, paused = 0, missing = 0
        for t in all.values {
            switch t.status {
            case .downloading, .metadata: active += 1
            case .seeding: seeding += 1
            case .paused, .completed: paused += 1
            case .missing: missing += 1
            default: break
            }
        }
        let summary = [active > 0 ? "\(active) downloading" : nil, seeding > 0 ? "\(seeding) seeding" : nil, paused > 0 ? "\(paused) paused" : nil, missing > 0 ? "\(missing) missing" : nil]
            .compactMap { $0 }.joined(separator: ", ")
        if summary != activitySummary { activitySummary = summary }
        if d != downRate { downRate = d }
        if u != upRate { upRate = u }
    }

    private func handle(_ e: BTEvent) {
        switch e.kind {
        case .finished:
            notify("Download Finished", e.name)
            if let t = all[e.ident], Pref.d.bool(forKey: "incompleteOn"), t.savePath == Pref.d.string(forKey: "incompleteDir"),
               let dest = Pref.d.string(forKey: "downloadDir") {
                session.move(e.ident, to: dest)
            }
        case .error:
            notify("Torrent Error", "\(e.name): \(e.message)")
        case .missing:
            notify("Files Missing", "\(e.name) was moved or deleted.")
        case .addFailed:
            errorMessage = "Couldn't add “\(e.name)”. \(e.message)"
        @unknown default: break
        }
    }

    private func enforceSeedGoals() {
        let d = Pref.d
        let ratioOn = d.bool(forKey: "ratioOn"), timeOn = d.bool(forKey: "seedTimeOn")
        guard ratioOn || timeOn else { return }
        let ratio = d.double(forKey: "ratio"), seconds = Int64(d.integer(forKey: "seedMinutes") * 60)
        for t in all.values where t.status == .seeding {
            guard (ratioOn && t.ratio >= ratio) || (timeOn && t.seedingTime >= seconds) else { continue }
            if d.integer(forKey: "seedAction") == 1 { session.remove(t.id, deleteFiles: false) } else { session.pause(t.id) }
        }
    }

    private func checkSchedule() {
        let d = Pref.d
        guard d.bool(forKey: "scheduleOn") else { lastSchedule = nil; return }
        let c = Calendar.current.dateComponents([.weekday, .hour, .minute], from: Date())
        let mins = c.hour! * 60 + c.minute!, from = d.integer(forKey: "scheduleFrom"), to = d.integer(forKey: "scheduleTo")
        let inRange = from <= to ? (mins >= from && mins < to) : (mins >= from || mins < to)
        let active = inRange && d.integer(forKey: "scheduleDays") & (1 << (c.weekday! - 1)) != 0
        if active != lastSchedule {
            lastSchedule = active
            d.set(active, forKey: "altSpeed")
        }
    }

    private func applyAppearance() {
        let mode = Pref.d.integer(forKey: "appearance")
        let appearance = mode == 1 ? NSAppearance(named: .aqua) : mode == 2 ? NSAppearance(named: .darkAqua) : nil
        if NSApp?.appearance != appearance { NSApp?.appearance = appearance }
    }

    private func settingsChanged() {
        applyAppearance()
        let s = Pref.engine()
        if s != lastSettings {
            lastSettings = s
            session.applySettings(s as! [String: Any])
        }
        checkSchedule()
        applyIPFilter()
    }

    private func applyIPFilter() {
        let path = Pref.d.bool(forKey: "ipFilterOn") ? Pref.d.string(forKey: "ipFilterPath") ?? "" : ""
        guard path != lastFilter else { return }
        lastFilter = path
        let s = session
        engine.async {
            let n = s.loadIPFilter(path.isEmpty ? nil : path)
            DispatchQueue.main.async { Pref.d.set(n, forKey: "ipFilterCount") }
        }
    }

    private func updateDock() {
        let active = all.values.filter { $0.status == .downloading }
        let total = active.reduce(Int64(0)) { $0 + $1.total }, done = active.reduce(Int64(0)) { $0 + $1.done }
        let progress = active.isEmpty || total == 0 ? -1 : Double(done) / Double(total)
        let key = "\(active.count)-\(Int(progress * 100))"
        guard key != dockKey else { return }
        dockKey = key
        dockView.progress = progress
        NSApp.dockTile.badgeLabel = active.isEmpty ? nil : "\(active.count)"
        NSApp.dockTile.display()
    }

    private func notify(_ title: String, _ body: String) {
        guard Pref.d.bool(forKey: "notify") else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    // MARK: Detail

    private func clearDetail() {
        info = nil; files = []; peers = []; trackers = []; downHistory = []; upHistory = []
        if fileTreeID != selection.first { fileTree = []; fileTreeID = "" }
    }

    private func setFiles(_ v: [BTFile], id: String) {
        files = v
        if fileTreeID != id || fileTree.isEmpty != v.isEmpty {
            fileTreeID = id
            fileTree = FileNode.build(v)
        }
    }

    var selected: [Torrent] { selection.compactMap { all[$0] } }

    func canResume(_ ids: Set<String>) -> Bool {
        ids.contains { id in all[id].map { [.paused, .completed, .queued, .error, .missing].contains($0.status) } ?? false }
    }

    func canPause(_ ids: Set<String>) -> Bool {
        ids.contains { id in all[id].map { ![.paused, .completed, .missing].contains($0.status) } ?? false }
    }

    func canForceStart(_ ids: Set<String>) -> Bool {
        ids.contains { id in all[id].map { $0.autoManaged || [.paused, .completed].contains($0.status) } ?? false }
    }
    func torrent(_ id: String) -> Torrent? { all[id] }

    // MARK: Adding

    func open(_ urls: [URL]) {
        for url in urls {
            if url.isFileURL { openFile(url) }
            else if url.scheme == "magnet" { openMagnet(url.absoluteString) }
            else if url.scheme == "http" || url.scheme == "https" { download(url) }
        }
        openMainWindow?()
    }

    func open(text: String) {
        let magnets = Self.magnets(in: text)
        magnets.forEach(openMagnet)
        let urls = text.split(whereSeparator: \.isWhitespace).compactMap { URL(string: String($0)) }
            .filter { ["http", "https", "file"].contains($0.scheme?.lowercased() ?? "") }
        open(urls)
    }

    func addFromPrompt() {
        let text = magnetText
        let hasURL = text.split(whereSeparator: \.isWhitespace).contains { $0.lowercased().hasPrefix("http") }
        if Self.magnets(in: text).isEmpty && !hasURL {
            errorMessage = "No magnet link, info hash, or torrent URL was found."
            return
        }
        open(text: text)
    }

    static func magnets(in text: String) -> [String] {
        var out: [String] = []
        let ns = text as NSString
        let link = try! NSRegularExpression(pattern: "magnet:\\?[^\\s\"'<>]+", options: .caseInsensitive)
        for m in link.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out.append("magnet:" + ns.substring(with: m.range).dropFirst(7).replacingOccurrences(of: "&amp;", with: "&"))
        }
        if out.isEmpty {
            let hash = try! NSRegularExpression(pattern: "\\b([0-9a-f]{64}|[0-9a-f]{40}|[a-z2-7]{32})\\b", options: .caseInsensitive)
            for m in hash.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let h = ns.substring(with: m.range)
                out.append(h.count == 64 ? "magnet:?xt=urn:btmh:1220\(h.lowercased())" : "magnet:?xt=urn:btih:\(h)")
            }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }

    func openFile(_ url: URL) {
        var err: NSString?
        guard let info = BTSession.info(forFile: url.path, error: &err) else {
            errorMessage = "Couldn't open “\(url.lastPathComponent)”. \(err ?? "")"
            return
        }
        enqueue(PendingAdd(source: url.path, isMagnet: false, name: info.name, size: info.totalSize, files: info.files))
    }

    func openMagnet(_ uri: String) {
        guard let name = BTSession.name(forMagnet: uri) else {
            errorMessage = "The magnet link is not valid."
            return
        }
        enqueue(PendingAdd(source: uri, isMagnet: true, name: name, size: 0, files: []))
    }

    private func download(_ url: URL) {
        Task {
            do {
                let (tmp, _) = try await URLSession.shared.download(from: url)
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".torrent")
                try FileManager.default.moveItem(at: tmp, to: dest)
                await MainActor.run { openFile(dest) }
            } catch {
                await MainActor.run { errorMessage = "Couldn't download “\(url.absoluteString)”. \(error.localizedDescription)" }
            }
        }
    }

    private func enqueue(_ p: PendingAdd) {
        if Pref.d.bool(forKey: "showAddSheet") { pendingAdds.append(p) }
        else { commit(p, savePath: Pref.d.string(forKey: "downloadDir")!, priorities: nil, paused: false) }
    }

    func commit(_ p: PendingAdd, savePath: String, priorities: [Int]?, paused: Bool) {
        var path = savePath
        if Pref.d.bool(forKey: "incompleteOn"), let dir = Pref.d.string(forKey: "incompleteDir"), !dir.isEmpty, savePath == Pref.d.string(forKey: "downloadDir") {
            path = dir
        }
        let err = p.isMagnet
            ? session.addMagnet(p.source, savePath: path, paused: paused)
            : session.addFile(p.source, savePath: path, priorities: priorities?.map { NSNumber(value: $0) }, paused: paused)
        if let err { errorMessage = "Couldn't add “\(p.name)”. \(err)" }
        tickSoon()
    }

    func finishAdd(_ p: PendingAdd) { pendingAdds.removeAll { $0.id == p.id } }

    func openPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "torrent") ?? .data]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { open(panel.urls) }
    }

    func promptMagnet() {
        let s = NSPasteboard.general.string(forType: .string) ?? ""
        let found = Self.magnets(in: s)
        let torrentURL = s.split(whereSeparator: \.isWhitespace).first {
            let l = $0.lowercased()
            return (l.hasPrefix("http://") || l.hasPrefix("https://")) && l.contains(".torrent")
        }
        magnetText = !found.isEmpty ? found.joined(separator: " ") : torrentURL.map(String.init) ?? ""
        showMagnetPrompt = true
    }

    func paste() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { open(urls) }
        else if let s = pb.string(forType: .string) { open(text: s) }
    }

    // MARK: Actions

    func pause(_ ids: Set<String>) { ids.forEach(session.pause); tickSoon() }
    func resume(_ ids: Set<String>) { ids.forEach(session.resume); tickSoon() }
    func forceStart(_ ids: Set<String>) { ids.forEach(session.forceStart); tickSoon() }
    func pauseAll() { pause(Set(all.keys)) }
    func resumeAll() { resume(Set(all.keys)) }
    func recheck(_ ids: Set<String>) { ids.forEach(session.recheck); tickSoon() }

    func locate(_ id: String) {
        guard let t = all[id] else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose the folder that contains “\(t.name)”."
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent(t.name).path) else {
            errorMessage = "“\(t.name)” isn’t in that folder."
            return
        }
        session.locate(id, at: url.path)
        tickSoon()
    }
    func reannounce(_ ids: Set<String>) { ids.forEach(session.reannounce) }

    func queue(_ ids: Set<String>, _ direction: Int32) {
        let sorted = ids.compactMap { all[$0] }.sorted { direction < 0 ? $0.queue < $1.queue : $0.queue > $1.queue }
        for t in sorted { session.queue(t.id, direction: direction) }
        tickSoon()
    }

    func remove(_ r: RemoveRequest) {
        for id in r.ids { session.remove(id, deleteFiles: r.deleteFiles) }
        tickSoon()
    }

    func reveal(_ ids: Set<String>) {
        let urls = ids.compactMap { all[$0] }.map { t in
            FileManager.default.fileExists(atPath: t.contentURL.path) ? t.contentURL : URL(fileURLWithPath: t.savePath)
        }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func copyMagnet(_ ids: Set<String>) {
        let links = ids.compactMap { session.magnet($0) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(links.joined(separator: "\n"), forType: .string)
    }

    func moveData(_ ids: Set<String>) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Move"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        for id in ids { session.move(id, to: url.path) }
        tickSoon()
    }

    func quickLook() {
        guard let t = selected.first, FileManager.default.fileExists(atPath: t.contentURL.path) else { return }
        previewURL = previewURL == nil ? t.contentURL : nil
    }

    func setFilePriority(_ indexes: [Int], _ priority: Int) {
        guard let id = selection.first else { return }
        session.setFile(id, indexes: indexes.map { NSNumber(value: $0) }, priority: Int32(priority))
        tickSoon()
    }

    func shutdown() {
        engine.sync { session.shutdown() }
    }
}

struct FileNode: Identifiable {
    let id: String
    let name: String
    let size: Int64
    let indexes: [Int]
    var children: [FileNode]?

    static func build(_ files: [BTFile]) -> [FileNode] {
        final class Box { var dirs: [String: Box] = [:]; var order: [String] = []; var files: [BTFile] = [] }
        let root = Box()
        for f in files {
            var node = root
            let parts = f.path.split(separator: "/").map(String.init)
            for p in parts.dropLast() {
                if node.dirs[p] == nil { node.dirs[p] = Box(); node.order.append(p) }
                node = node.dirs[p]!
            }
            node.files.append(f)
        }
        func convert(_ box: Box, _ path: String) -> [FileNode] {
            var out: [FileNode] = box.order.map { name in
                let kids = convert(box.dirs[name]!, path + name + "/")
                return FileNode(id: path + name + "/", name: name, size: kids.reduce(0) { $0 + $1.size },
                                indexes: kids.flatMap(\.indexes), children: kids)
            }
            out += box.files.map { f in
                FileNode(id: f.path, name: (f.path as NSString).lastPathComponent, size: f.size, indexes: [Int(f.index)], children: nil)
            }
            return out
        }
        var nodes = convert(root, "")
        if nodes.count == 1, let kids = nodes[0].children { nodes = kids }
        return nodes
    }
}

final class DockView: NSView {
    var progress: Double = -1

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage.draw(in: bounds)
        guard progress >= 0 else { return }
        let bar = NSRect(x: bounds.width * 0.1, y: bounds.height * 0.06, width: bounds.width * 0.8, height: bounds.height * 0.11)
        NSColor.black.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: bar, xRadius: bar.height / 2, yRadius: bar.height / 2).fill()
        var fill = bar.insetBy(dx: 2, dy: 2)
        fill.size.width = max(fill.height, fill.width * progress)
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: fill, xRadius: fill.height / 2, yRadius: fill.height / 2).fill()
    }
}

enum Fmt {
    static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false
        return f
    }()

    static func bytes(_ n: Int64) -> String { byteFormatter.string(fromByteCount: n) }
    static func speed(_ n: Int64) -> String { n > 0 ? bytes(n) + "/s" : "0 KB/s" }
    static func percent(_ v: Double) -> String { v.formatted(.percent.precision(.fractionLength(v < 1 && v > 0.999 ? 1 : 0))) }

    static let etaFormatter: DateComponentsFormatter = {
        let f = DateComponentsFormatter()
        f.unitsStyle = .abbreviated
        f.maximumUnitCount = 2
        f.allowedUnits = [.day, .hour, .minute, .second]
        return f
    }()

    static func eta(_ s: Int) -> String { s == Int.max ? "" : etaFormatter.string(from: TimeInterval(s)) ?? "" }
    static func ratio(_ r: Double) -> String { r.formatted(.number.precision(.fractionLength(2))) }
}
