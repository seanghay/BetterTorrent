import QuickLook
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @SceneStorage("columns") private var columns = TableColumnCustomization<Torrent>()
    @SceneStorage("sidebar") private var showSidebar = true

    var body: some View {
        @Bindable var model = model
        NavigationSplitView(columnVisibility: Binding(get: { showSidebar ? .all : .detailOnly }, set: { showSidebar = $0 != .detailOnly })) {
            Sidebar()
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .navigationSplitViewColumnWidth(min: 220, ideal: 230, max: 300)
                .toolbar(removing: .sidebarToggle)
        } detail: {
            // Plain side panel, not .inspector: a second split view nested in this one loops AppKit's layout and crashes.
            HStack(spacing: 0) {
                TorrentTable(columns: $columns)
                    .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar() }
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                if model.showInspector {
                    InspectorPanel()
                        .transition(.move(edge: .trailing))
                }
            }
            .clipped()
            .frame(minWidth: 660, minHeight: 460)
            .navigationTitle("BetterTorrent")
            .navigationSubtitle(subtitle)
            .toolbar { toolbar }
        }
        .modifier(Presentations())
        .onAppear { model.openMainWindow = { openWindow(id: "main") } }
    }

    private var subtitle: String { model.activitySummary }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // Our own toggle: the system one moves into the sidebar while it opens, overflows, and rebuilds the toolbar.
        ToolbarItem(placement: .navigation) {
            Button("Sidebar", systemImage: "sidebar.left") {
                NSApp.sendAction(#selector(NSSplitViewController.toggleSidebar(_:)), to: nil, from: nil)
            }
                .help(showSidebar ? "Hide Sidebar" : "Show Sidebar")
        }
        ToolbarItem(placement: .navigation) {
            Menu {
                Button("Open Torrent File…", systemImage: "doc") { model.openPanel() }
                Button("Add Magnet Link…", systemImage: "link") { model.promptMagnet() }
                Divider()
                Button("Create Torrent…", systemImage: "doc.badge.plus") { model.showCreate = true }
            } label: {
                Label("Add", systemImage: "plus")
            } primaryAction: {
                model.openPanel()
            }
            .help("Add a torrent")
        }
        ToolbarItem {
            let pause = model.canPause(model.selection)
            Button(pause ? "Pause" : "Resume", systemImage: pause ? "pause.fill" : "play.fill") {
                pause ? model.pause(model.selection) : model.resume(model.selection)
            }
            .contentTransition(.symbolEffect(.replace))
            .help(pause ? "Pause selected torrents" : "Resume selected torrents")
            .disabled(!pause && !model.canResume(model.selection))
        }
        ToolbarItem {
            SearchButton(text: Binding(get: { model.search }, set: { model.search = $0 }))
        }
        ToolbarItem {
            Button("Inspector", systemImage: "info.circle") { withAnimation(.smooth(duration: 0.25)) { model.showInspector.toggle() } }
                .help(model.showInspector ? "Hide Inspector" : "Show Inspector")
        }
    }
}

struct Presentations: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content
            .sheet(item: Binding(get: { model.pendingAdds.first }, set: { _ in })) { p in
                AddTorrentSheet(pending: p)
            }
            .sheet(isPresented: $model.showCreate) { CreateTorrentSheet() }
            .alert("Add Magnet Link", isPresented: $model.showMagnetPrompt) {
                TextField("magnet:?xt=urn:btih:…", text: $model.magnetText)
                Button("Add") { model.addFromPrompt() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(model.magnetText.isEmpty ? "Enter a magnet link, info hash, or the URL of a torrent file." : "Found in the clipboard. Check it and click Add.")
            }
            .alert(item: $model.removeRequest) { r in
                removeAlert(r)
            }
            .alert("Something Went Wrong", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
                Button("OK") {}
            } message: {
                Text(model.errorMessage ?? "")
            }
            .dropDestination(for: URL.self) { urls, _ in
                model.open(urls)
                return !urls.isEmpty
            }
            .quickLookPreview($model.previewURL)
    }

    private func removeAlert(_ r: RemoveRequest) -> Alert {
        let name = r.ids.count == 1 ? "“\(model.torrent(r.ids.first!)?.name ?? "")”" : "\(r.ids.count) torrents"
        let title = r.deleteFiles ? "Delete \(name) and its files?" : "Remove \(name)?"
        let message = r.deleteFiles
            ? "The downloaded files will be moved to the Trash. This can’t be undone."
            : "The downloaded files will stay on your Mac."
        return Alert(title: Text(title), message: Text(message),
                     primaryButton: .destructive(Text(r.deleteFiles ? "Delete" : "Remove")) { model.remove(r) },
                     secondaryButton: .cancel())
    }

}

struct Sidebar: View {
    @Environment(AppModel.self) private var model

    private static let tiles: [(SidebarItem, String, String, Color)] = [
        (.all, "All", "tray.full.fill", .indigo),
        (.downloading, "Downloading", "arrow.down", .blue),
        (.seeding, "Seeding", "arrow.up", .green),
        (.completed, "Completed", "checkmark", .teal),
        (.paused, "Paused", "pause.fill", .gray),
        (.errored, "Errors", "exclamationmark", .red),
    ]

    var body: some View {
        List(selection: Binding(get: { trackerSelection }, set: { if let item = $0 { model.filter = item } })) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(Self.tiles, id: \.1) { item, title, symbol, color in
                    FilterTile(title: title, symbol: symbol, color: color, count: model.counts[item] ?? 0,
                               selected: model.filter == item) { model.filter = item }
                }
            }
            .padding(.vertical, 6)
            .listRowInsets(EdgeInsets(top: 0, leading: 2, bottom: 0, trailing: 2))
            .listRowSeparator(.hidden)
            .selectionDisabled()
            if !model.trackerHosts.isEmpty {
                Section("Trackers") {
                    ForEach(model.trackerHosts, id: \.self) { host in
                        Label(host, systemImage: "antenna.radiowaves.left.and.right")
                            .badge(model.counts[.tracker(host)] ?? 0)
                            .tag(SidebarItem.tracker(host))
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private var trackerSelection: SidebarItem? {
        if case .tracker = model.filter { return model.filter }
        return nil
    }
}

struct FilterTile: View {
    let title: String
    let symbol: String
    let color: Color
    let count: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center) {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(selected ? AnyShapeStyle(.white.opacity(0.28)) : AnyShapeStyle(color.gradient)))
                    Spacer(minLength: 4)
                    Text("\(count)")
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? AnyShapeStyle(color.gradient) : AnyShapeStyle(.quaternary.opacity(0.6))))
            .contentShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct TorrentTable: View {
    @Environment(AppModel.self) private var model
    @Binding var columns: TableColumnCustomization<Torrent>

    var body: some View {
        @Bindable var model = model
        Table(model.list, selection: $model.selection, sortOrder: $model.sortOrder, columnCustomization: $columns) {
            mainColumns
            extraColumns
        }
        .contextMenu(forSelectionType: String.self) { ids in
            TorrentMenuItems(model: model, ids: ids)
            Divider()
            Button("Copy Magnet Link") { model.copyMagnet(ids) }
                .disabled(ids.isEmpty)
        } primaryAction: { ids in
            model.reveal(ids)
        }
        .onKeyPress(.space) {
            model.quickLook()
            return .handled
        }
        .onPasteCommand(of: [.fileURL, .url, .plainText]) { _ in model.paste() }
        .overlay {
            if model.list.isEmpty {
                if model.search.isEmpty {
                    ContentUnavailableView {
                        Label("No Torrents", systemImage: "arrow.down.circle")
                    } description: {
                        Text("Drag a torrent file or magnet link here, or choose File > Open Torrent File.")
                    }
                } else {
                    ContentUnavailableView.search(text: model.search)
                }
            }
        }
    }
}

extension TorrentTable {
    @TableColumnBuilder<Torrent, KeyPathComparator<Torrent>>
    private var mainColumns: some TableColumnContent<Torrent, KeyPathComparator<Torrent>> {
        TableColumn("Name", value: \.name) { t in
            Label {
                Text(t.name).lineLimit(1).truncationMode(.middle)
            } icon: {
                Image(systemName: t.symbol).foregroundStyle(t.tint)
            }
            .help(t.error.isEmpty ? t.name : t.error)
        }
        .width(min: 180, ideal: 320)
        .customizationID("name")
        .disabledCustomizationBehavior(.visibility)

        TableColumn("Size", value: \.total) { t in
            Text(t.hasMetadata ? Fmt.bytes(t.total) : "—").monospacedDigit()
        }
        .width(min: 60, ideal: 75)
        .customizationID("size")

        TableColumn("Progress", value: \.progress) { t in
            HStack(spacing: 6) {
                RowProgress(value: t.progress)
                Text(Fmt.percent(t.progress)).monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
            }
        }
        .width(min: 100, ideal: 140)
        .customizationID("progress")

        TableColumn("Status", value: \.statusRank) { t in
            Text(t.statusText).foregroundStyle(t.status == .error ? .red : .primary)
        }
        .width(min: 70, ideal: 100)
        .customizationID("status")

        TableColumn("Down", value: \.down) { t in SpeedText(value: t.down) }
            .width(min: 60, ideal: 80)
            .customizationID("down")

        TableColumn("Up", value: \.up) { t in SpeedText(value: t.up) }
            .width(min: 60, ideal: 80)
            .customizationID("up")

        TableColumn("Time Left", value: \.eta) { t in Text(Fmt.eta(t.eta)).monospacedDigit() }
            .width(min: 60, ideal: 75)
            .customizationID("eta")
    }

    @TableColumnBuilder<Torrent, KeyPathComparator<Torrent>>
    private var extraColumns: some TableColumnContent<Torrent, KeyPathComparator<Torrent>> {
        TableColumn("Ratio", value: \.ratio) { t in Text(Fmt.ratio(t.ratio)).monospacedDigit() }
            .width(min: 40, ideal: 50)
            .customizationID("ratio")

        TableColumn("Seeds", value: \.seeds) { t in Text("\(t.seeds) (\(t.seedsTotal))").monospacedDigit() }
            .width(min: 50, ideal: 70)
            .customizationID("seeds")

        TableColumn("Peers", value: \.peers) { t in Text("\(t.peers) (\(t.peersTotal))").monospacedDigit() }
            .width(min: 50, ideal: 70)
            .customizationID("peers")

        TableColumn("Added", value: \.added) { t in Text(t.added, format: .dateTime.day().month().year()) }
            .width(min: 70, ideal: 90)
            .customizationID("added")

        TableColumn("Queue", value: \.queue) { t in Text(t.queue >= 0 ? "\(t.queue + 1)" : "").monospacedDigit() }
            .width(min: 40, ideal: 50)
            .customizationID("queue")
            .defaultVisibility(.hidden)

        TableColumn("Downloaded", value: \.downloaded) { t in Text(Fmt.bytes(t.downloaded)).monospacedDigit() }
            .width(min: 60, ideal: 80)
            .customizationID("downloaded")
            .defaultVisibility(.hidden)

        TableColumn("Uploaded", value: \.uploaded) { t in Text(Fmt.bytes(t.uploaded)).monospacedDigit() }
            .width(min: 60, ideal: 80)
            .customizationID("uploaded")
            .defaultVisibility(.hidden)

        TableColumn("Tracker", value: \.tracker) { t in Text(t.tracker) }
            .width(min: 80, ideal: 140)
            .customizationID("tracker")
            .defaultVisibility(.hidden)

        TableColumn("Location", value: \.savePath) { t in Text(t.savePath).truncationMode(.head) }
            .width(min: 80, ideal: 200)
            .customizationID("location")
            .defaultVisibility(.hidden)
    }
}

struct SpeedText: View {
    let value: Int64
    var body: some View {
        Text(Fmt.speed(value))
            .monospacedDigit()
            .foregroundStyle(value > 0 ? .primary : .tertiary)
    }
}

struct RowProgress: View {
    let value: Double
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let selected = prominence == .increased
        Capsule()
            .fill(selected ? AnyShapeStyle(.white.opacity(0.3)) : AnyShapeStyle(.quaternary))
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule()
                        .fill(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                        .frame(width: g.size.width * min(max(value, 0), 1))
                }
            }
            .frame(height: 5)
            .accessibilityElement()
            .accessibilityValue(Fmt.percent(value))
    }
}

struct StatusBar: View {
    @Environment(AppModel.self) private var model
    @AppStorage("altSpeed") private var altSpeed = false

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            // Overlay on a fixed-height clear view: live text must not change the column's min size.
            Color.clear.frame(height: 26).overlay(alignment: .leading) { content }.clipped()
        }
        .background(.bar)
    }

    private var content: some View {
            HStack(spacing: 14) {
                Label(Fmt.speed(model.downRate), systemImage: "arrow.down").fixedSize()
                Label(Fmt.speed(model.upRate), systemImage: "arrow.up").fixedSize()
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) {
                        if altSpeed {
                            Label("Alternate speed limits on", systemImage: "tortoise.fill").foregroundStyle(.orange).fixedSize()
                        }
                        Spacer(minLength: 0)
                        details
                    }
                    HStack(spacing: 14) {
                        if altSpeed { Image(systemName: "tortoise.fill").foregroundStyle(.orange) }
                        Spacer(minLength: 0)
                        details
                    }
                    HStack {
                        if altSpeed { Image(systemName: "tortoise.fill").foregroundStyle(.orange) }
                        Spacer(minLength: 0)
                    }
                }
            }
            .lineLimit(1)
            .labelStyle(StatusLabelStyle())
            .font(.callout)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
    }

    private var details: some View {
        HStack(spacing: 14) {
            Text("DHT: \(model.dhtNodes) nodes").fixedSize()
            if model.port > 0 { Text("Port \(String(model.port))").fixedSize() }
        }
    }
}

struct StatusLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}


struct SearchButton: View {
    @Binding var text: String
    @State private var open = false
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if open || !text.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search", text: $text)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .frame(width: 160)
                        .onExitCommand { text = ""; focused = false }
                    if !text.isEmpty {
                        Button("Clear", systemImage: "xmark.circle.fill") { text = ""; focused = true }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 8)
                .onAppear { focused = true }
                .onChange(of: focused) { if !focused && text.isEmpty { withAnimation(.smooth(duration: 0.2)) { open = false } } }
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))
            } else {
                Button("Search", systemImage: "magnifyingglass") { withAnimation(.smooth(duration: 0.2)) { open = true } }
                    .help("Search torrents")
                    .transition(.opacity)
            }
        }
        .background {
            Button("") { withAnimation(.smooth(duration: 0.2)) { open = true }; focused = true }
                .keyboardShortcut("f")
                .hidden()
        }
    }
}

struct InspectorPanel: View {
    @AppStorage("inspectorWidth") private var width = 300.0
    @State private var start: Double?

    var body: some View {
        InspectorView()
            .frame(width: min(520, max(280, width)))
            .frame(maxHeight: .infinity)
            .background(.background, ignoresSafeAreaEdges: [])
            .overlay(alignment: .leading) {
                Divider()
                    .overlay {
                        Color.clear.frame(width: 8).contentShape(.rect)
                            .onHover { $0 ? NSCursor.columnResize.push() : NSCursor.pop() }
                            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                .onChanged { g in
                                    let s = start ?? min(520, max(280, width))
                                    start = s
                                    width = min(520, max(280, s - g.translation.width))
                                }
                                .onEnded { _ in start = nil })
                    }
            }
    }
}
