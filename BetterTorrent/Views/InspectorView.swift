import SwiftUI
import UniformTypeIdentifiers

struct InspectorView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if model.selection.count == 1, let t = model.torrent(model.selection.first!) {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    SummaryHeader(t: t)
                    TabBar(selection: $model.inspectorTab)
                        .padding(.horizontal, 10)
                }
                .padding(.top, 10)
                .padding(.bottom, 8)
                Divider()
                ZStack(alignment: .top) {
                    page(.general) { GeneralTab(t: t) }
                    page(.files) { FilesTab(t: t) }
                    page(.peers) { PeersTab() }
                    page(.trackers) { TrackersTab(t: t) }
                    page(.pieces) { PiecesTab() }
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
                .controlSize(.small)
                .font(.callout)
                .transaction { $0.animation = nil }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        } else {
            ContentUnavailableView(model.selection.isEmpty ? "No Selection" : "\(model.selection.count) Torrents Selected",
                                   systemImage: "info.circle")
        }
    }

    private func page<V: View>(_ tab: InspectorTab, @ViewBuilder _ content: () -> V) -> some View {
        let on = model.inspectorTab == tab
        return content()
            .opacity(on ? 1 : 0)
            .allowsHitTesting(on)
            .accessibilityHidden(!on)
    }
}

struct SummaryHeader: View {
    @Environment(AppModel.self) private var model
    let t: Torrent

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ProgressRing(progress: t.progress, tint: t.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.name).font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle).help(t.name)
                    Text(subtitle).foregroundStyle(t.status == .error ? .red : .secondary).lineLimit(2)
                    if t.hasMetadata {
                        Text(t.isComplete ? Fmt.bytes(t.total) : "\(Fmt.bytes(t.done)) of \(Fmt.bytes(t.total))")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                Spacer(minLength: 0)
            }
            VStack(spacing: 2) {
                SpeedRow(symbol: "arrow.down", value: t.down, history: model.downHistory, tint: .accentColor)
                SpeedRow(symbol: "arrow.up", value: t.up, history: model.upHistory, tint: .orange)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(.background, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            HStack(spacing: 5) {
                StatTile(title: "Ratio", value: Fmt.ratio(t.ratio), detail: nil)
                StatTile(title: "Peers", value: "\(t.peers)", detail: "/ \(t.peersTotal)")
                StatTile(title: "Seeds", value: "\(t.seeds)", detail: "/ \(t.seedsTotal)")
            }
        }
        .padding(.horizontal, 10)
    }

    private var subtitle: String {
        if t.status == .error { return t.error }
        let eta = Fmt.eta(t.eta)
        return eta.isEmpty ? t.statusText : "\(t.statusText) · \(eta) left"
    }
}

struct ProgressRing: View {
    let progress: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 4)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.4), value: progress)
            Text(Fmt.percent(progress)).font(.caption2.weight(.semibold)).monospacedDigit()
        }
        .frame(width: 42, height: 42)
        .accessibilityElement()
        .accessibilityLabel("\(Fmt.percent(progress)) downloaded")
    }
}

struct SpeedRow: View {
    let symbol: String
    let value: Int64
    let history: [Int64]
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            Label(Fmt.speed(value), systemImage: symbol)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(value > 0 ? .primary : .secondary)
                .frame(width: 80, alignment: .leading)
            Sparkline(values: history, tint: tint)
                .frame(height: 20)
        }
    }
}

struct Sparkline: View {
    let values: [Int64]
    let tint: Color

    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1 else { return }
            let maxV = Double(max(values.max() ?? 1, 1))
            let step = size.width / CGFloat(max(values.count - 1, 1))
            var line = Path()
            for (i, v) in values.enumerated() {
                let p = CGPoint(x: CGFloat(i) * step, y: size.height - CGFloat(Double(v) / maxV) * (size.height - 2) - 1)
                if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
            }
            var area = line
            area.addLine(to: CGPoint(x: CGFloat(values.count - 1) * step, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            ctx.fill(area, with: .color(tint.opacity(0.15)))
            ctx.stroke(line, with: .color(tint), lineWidth: 1.5)
        }
        .accessibilityHidden(true)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.callout.weight(.semibold)).monospacedDigit()
                if let detail { Text(detail).font(.caption2).foregroundStyle(.secondary).monospacedDigit() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(.background, in: .rect(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.separator))
    }
}

struct GeneralTab: View {
    @Environment(AppModel.self) private var model
    let t: Torrent
    @State private var downLimit = 0
    @State private var upLimit = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                InfoGroup {
                    InfoRow("Downloaded", Fmt.bytes(t.downloaded))
                    InfoRow("Uploaded", Fmt.bytes(t.uploaded))
                    if t.availability >= 0 && t.progress < 1 {
                        InfoRow("Availability", t.availability.formatted(.number.precision(.fractionLength(2))))
                    }
                }
                InfoGroup("Speed Limits") {
                    limitField("Download", $downLimit)
                    limitField("Upload", $upLimit)
                }
                InfoGroup("Location") {
                    InfoRow("Where") { Text(t.savePath).truncationMode(.middle).lineLimit(1).textSelection(.enabled).help(t.savePath) }
                    HStack {
                        Spacer()
                        Button("Show in Finder") { model.reveal([t.id]) }
                        Button("Move…") { model.moveData([t.id]) }
                    }
                    .padding(.vertical, 4)
                }
                InfoGroup("Torrent") {
                    InfoRow("Added", t.added.formatted(date: .abbreviated, time: .shortened))
                    if let c = t.completed { InfoRow("Completed", c.formatted(date: .abbreviated, time: .shortened)) }
                    if let info = model.info {
                        if !info.hashV1.isEmpty { hash("Hash v1", info.hashV1) }
                        if !info.hashV2.isEmpty { hash("Hash v2", info.hashV2) }
                        InfoRow("Pieces", "\(info.pieces) × \(Fmt.bytes(Int64(info.pieceSize)))")
                        if info.isPrivate { InfoRow("Private", "Yes") }
                        if info.created > 0 { InfoRow("Created", Date(timeIntervalSince1970: TimeInterval(info.created)).formatted(date: .abbreviated, time: .shortened)) }
                        if !info.creator.isEmpty { InfoRow("Created By", info.creator) }
                        if !info.comment.isEmpty { InfoRow("Comment") { Text(info.comment).lineLimit(3).textSelection(.enabled) } }
                    } else if !t.hasMetadata {
                        hash("Hash", t.id)
                    }
                    HStack {
                        Spacer()
                        Button("Copy Magnet Link") { model.copyMagnet([t.id]) }
                    }
                    .padding(.vertical, 4)
                }
            }
            .padding(10)
        }
        .task(id: t.id) {
            downLimit = max(0, t.downLimit / 1024)
            upLimit = max(0, t.upLimit / 1024)
        }
    }

    private func hash(_ label: String, _ value: String) -> some View {
        InfoRow(label) {
            Text(value).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(value)
        }
    }

    private func limitField(_ label: String, _ value: Binding<Int>) -> some View {
        InfoRow(label) {
            HStack(spacing: 4) {
                TextField(label, value: value, format: .number, prompt: Text("Unlimited"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                    .onSubmit { model.session.setLimits(t.id, down: Int32(downLimit), up: Int32(upLimit)) }
                Text("KB/s").foregroundStyle(.secondary)
            }
        }
    }
}

struct InfoGroup<Content: View>: View {
    let title: String?
    @ViewBuilder let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let title {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.background.secondary, in: .rect(cornerRadius: 8))
        }
    }
}

struct InfoRow<Value: View>: View {
    let label: String
    @ViewBuilder let value: Value

    init(_ label: String, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).foregroundStyle(.secondary).fixedSize()
            Spacer(minLength: 4)
            value.multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 4)
    }
}

extension InfoRow where Value == Text {
    init(_ label: String, _ value: String) {
        self.init(label) { Text(value) }
    }
}

struct FilesTab: View {
    @Environment(AppModel.self) private var model
    let t: Torrent

    var body: some View {
        if !t.hasMetadata {
            ContentUnavailableView("Waiting for Metadata", systemImage: "hourglass", description: Text("The file list appears once the torrent’s metadata has been downloaded."))
        } else if model.fileTree.isEmpty {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let byIndex = Dictionary(uniqueKeysWithValues: model.files.map { (Int($0.index), $0) })
            Table(model.fileTree, children: \.children) {
                TableColumn("Name") { node in
                    let prios = node.indexes.compactMap { byIndex[$0]?.priority }
                    HStack(spacing: 4) {
                        Toggle("", isOn: Binding(get: { prios.contains { $0 > 0 } }, set: { model.setFilePriority(node.indexes, $0 ? 4 : 0) }))
                            .toggleStyle(.checkbox)
                            .labelsHidden()
                        Image(nsImage: icon(node))
                            .resizable()
                            .frame(width: 16, height: 16)
                        Text(node.name).lineLimit(1).truncationMode(.middle)
                    }
                    .help(node.name)
                }
                .width(min: 140, ideal: 200)
                TableColumn("Size") { node in Text(Fmt.bytes(node.size)).monospacedDigit() }
                    .width(min: 55, ideal: 65)
                TableColumn("Done") { node in
                    let done = node.indexes.reduce(0.0) { $0 + (byIndex[$1].map { $0.progress * Double($0.size) } ?? 0) }
                    Text(Fmt.percent(node.size > 0 ? done / Double(node.size) : 1)).monospacedDigit()
                }
                .width(min: 40, ideal: 45)
                TableColumn("Priority") { node in
                    let prios = Set(node.indexes.compactMap { byIndex[$0]?.priority })
                    Picker("Priority", selection: Binding(get: { prios.count == 1 ? Int(prios.first!) : -1 }, set: { model.setFilePriority(node.indexes, $0) })) {
                        if prios.count > 1 { Text("Mixed").tag(-1) }
                        Text("Skip").tag(0)
                        Text("Low").tag(1)
                        Text("Normal").tag(4)
                        Text("High").tag(7)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
                .width(min: 70, ideal: 80)
            }
        }
    }

    private func icon(_ node: FileNode) -> NSImage {
        if node.children != nil { return NSWorkspace.shared.icon(for: .folder) }
        let ext = (node.name as NSString).pathExtension
        return NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data)
    }
}

struct PeersTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.peers.isEmpty {
            ContentUnavailableView("No Peers", systemImage: "person.2.slash")
        } else {
            Table(model.peers) {
                TableColumn("Address") { p in Text(p.address).lineLimit(1).truncationMode(.middle).help(p.address) }
                    .width(min: 90, ideal: 130)
                TableColumn("Client") { p in Text(p.client).lineLimit(1) }
                    .width(min: 70, ideal: 110)
                TableColumn("Done") { p in Text(Fmt.percent(p.progress)).monospacedDigit() }
                    .width(min: 36, ideal: 42)
                TableColumn("Down") { p in SpeedText(value: p.downRate) }
                    .width(min: 55, ideal: 70)
                TableColumn("Up") { p in SpeedText(value: p.upRate) }
                    .width(min: 55, ideal: 70)
                TableColumn("Flags") { p in Text(p.flags).font(.caption.monospaced()).help(flagHelp) }
                    .width(min: 36, ideal: 45)
            }
        }
    }

    private var flagHelp: String {
        "D downloading · U uploading · E encrypted · P µTP · I incoming · H DHT · X PEX · L local discovery"
    }
}

struct TrackersTab: View {
    @Environment(AppModel.self) private var model
    let t: Torrent
    @State private var editing = false
    @State private var text = ""

    var body: some View {
        VStack(spacing: 0) {
            List(model.trackers) { tr in
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr.url).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    HStack(spacing: 10) {
                        Text(tr.status).foregroundStyle(tr.status == "Working" ? .green : .secondary).lineLimit(1)
                        if tr.seeds >= 0 { Text("Seeds \(tr.seeds)") }
                        if tr.peers >= 0 { Text("Peers \(tr.peers)") }
                        if tr.nextAnnounce >= 0 { Text("Next \(Fmt.eta(Int(tr.nextAnnounce)))") }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
            .overlay {
                if model.trackers.isEmpty { ContentUnavailableView("No Trackers", systemImage: "antenna.radiowaves.left.and.right.slash") }
            }
            Divider()
            HStack {
                Button("Edit Trackers…") {
                    text = trackerText()
                    editing = true
                }
                Spacer()
                Button("Ask for More Peers") { model.reannounce([t.id]) }
            }
            .padding(10)
        }
        .sheet(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Edit Trackers").font(.headline)
                Text("One tracker URL per line. Separate tiers with an empty line.")
                    .font(.callout).foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .frame(minWidth: 460, minHeight: 220)
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { editing = false }
                        .keyboardShortcut(.cancelAction)
                    Button("Save") {
                        model.session.setTrackers(t.id, tiers: Self.tiers(text))
                        editing = false
                        model.tickSoon()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
        }
    }

    private func trackerText() -> String {
        var out: [String] = []
        var tier = model.trackers.first?.tier ?? 0
        for tr in model.trackers {
            if tr.tier != tier { out.append(""); tier = tr.tier }
            out.append(tr.url)
        }
        return out.joined(separator: "\n")
    }

    static func tiers(_ text: String) -> [[String]] {
        text.components(separatedBy: "\n\n")
            .map { $0.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
            .filter { !$0.isEmpty }
    }
}

struct PiecesTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let data = model.pieces
        let have = data.reduce(0) { $0 + Int($1) }
        VStack(alignment: .leading, spacing: 10) {
            if data.isEmpty {
                ContentUnavailableView("No Pieces", systemImage: "square.grid.3x3")
            } else {
                Text("\(have) of \(data.count) pieces" + (model.info.map { " · \(Fmt.bytes(Int64($0.pieceSize))) each" } ?? ""))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Canvas { ctx, size in
                    let cells = min(data.count, 4096)
                    let cols = max(1, Int(sqrt(Double(cells) * size.width / max(size.height, 1))))
                    let rows = (cells + cols - 1) / cols
                    let w = size.width / CGFloat(cols), h = min(w, size.height / CGFloat(rows))
                    let per = Double(data.count) / Double(cells)
                    data.withUnsafeBytes { raw in
                        let bytes = raw.bindMemory(to: UInt8.self)
                        for i in 0..<cells {
                            let lo = Int(Double(i) * per), hi = max(lo + 1, Int(Double(i + 1) * per))
                            var n = 0
                            for j in lo..<min(hi, bytes.count) { n += Int(bytes[j]) }
                            let frac = Double(n) / Double(hi - lo)
                            let rect = CGRect(x: CGFloat(i % cols) * w, y: CGFloat(i / cols) * h, width: w - 1, height: h - 1)
                            ctx.fill(Path(rect), with: .color(frac > 0 ? Color.accentColor.opacity(0.25 + 0.75 * frac) : Color.secondary.opacity(0.15)))
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct TabBar: NSViewRepresentable {
    @Binding var selection: InspectorTab
    private static let tabs: [(InspectorTab, String)] = [(.general, "Info"), (.files, "Files"), (.peers, "Peers"), (.trackers, "Trackers"), (.pieces, "Pieces")]

    func makeNSView(context: Context) -> NSSegmentedControl {
        let c = EqualSegments(labels: Self.tabs.map(\.1), trackingMode: .selectOne, target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        c.segmentDistribution = .fillEqually
        c.controlSize = .small
        c.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        c.setAccessibilityLabel("Inspector")
        c.setContentHuggingPriority(.defaultLow, for: .horizontal)
        c.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return c
    }

    func updateNSView(_ c: NSSegmentedControl, context: Context) {
        context.coordinator.selection = $selection
        let i = Self.tabs.firstIndex { $0.0 == selection } ?? 0
        if c.selectedSegment != i { c.selectedSegment = i }
    }

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

    final class EqualSegments: NSSegmentedControl {
        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: super.intrinsicContentSize.height) }

        override func layout() {
            let w = floor(bounds.width / CGFloat(max(segmentCount, 1))) - 6
            if w > 0 {
                for i in 0..<segmentCount where width(forSegment: i) != w { setWidth(w, forSegment: i) }
            }
            super.layout()
        }
    }

    final class Coordinator: NSObject {
        var selection: Binding<InspectorTab>
        init(selection: Binding<InspectorTab>) { self.selection = selection }
        @objc func changed(_ c: NSSegmentedControl) { selection.wrappedValue = TabBar.tabs[max(c.selectedSegment, 0)].0 }
    }
}
