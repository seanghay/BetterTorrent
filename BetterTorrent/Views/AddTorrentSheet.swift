import SwiftUI
import UniformTypeIdentifiers

struct AddTorrentSheet: View {
    @Environment(AppModel.self) private var model
    @AppStorage("downloadDir") private var downloadDir = ""
    @AppStorage("showAddSheet") private var showAddSheet = true
    let pending: PendingAdd

    @State private var savePath = ""
    @State private var start = true
    @State private var skipped: Set<Int> = []
    @State private var tree: [FileNode] = []

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    LabeledContent("Name") { Text(pending.name).lineLimit(2).truncationMode(.middle).textSelection(.enabled) }
                    if !pending.isMagnet {
                        LabeledContent("Size", value: "\(Fmt.bytes(selectedSize)) of \(Fmt.bytes(pending.size))")
                    }
                }
                Section {
                    LabeledContent("Save to") {
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: savePath)).resizable().frame(width: 16, height: 16)
                            Text((savePath as NSString).lastPathComponent).lineLimit(1).help(savePath)
                            Button("Choose…", action: choose)
                        }
                    }
                    Toggle("Start downloading", isOn: $start)
                }
                if pending.files.count > 1 {
                    Section {
                        Table(tree, children: \.children) {
                            TableColumn("Name") { node in
                                HStack(spacing: 4) {
                                    Toggle(sources: node.indexes.map(binding), isOn: \.self) { EmptyView() }
                                        .toggleStyle(.checkbox)
                                    Image(nsImage: icon(node)).resizable().frame(width: 16, height: 16)
                                    Text(node.name).lineLimit(1).truncationMode(.middle)
                                }
                            }
                            TableColumn("Size") { node in Text(Fmt.bytes(node.size)).monospacedDigit() }
                                .width(70)
                        }
                        .frame(minHeight: 200)
                    } header: {
                        HStack {
                            Text("Files")
                            Spacer()
                            Button("Select All") { skipped = [] }.buttonStyle(.link)
                            Button("Deselect All") { skipped = Set(pending.files.map { Int($0.index) }) }.buttonStyle(.link)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Toggle("Don’t ask again", isOn: Binding(get: { !showAddSheet }, set: { showAddSheet = !$0 }))
                    .toggleStyle(.checkbox)
                Spacer()
                Button("Cancel", role: .cancel) { model.finishAdd(pending) }
                    .keyboardShortcut(.cancelAction)
                Button("Add") { add() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!pending.isMagnet && pending.files.count > 1 && skipped.count == pending.files.count)
            }
            .padding(16)
        }
        .frame(width: 540, height: pending.files.count > 1 ? 560 : 300)
        .onAppear {
            savePath = downloadDir
            tree = FileNode.build(pending.files)
        }
    }

    private var selectedSize: Int64 {
        pending.files.reduce(0) { skipped.contains(Int($1.index)) ? $0 : $0 + $1.size }
    }

    private func binding(_ index: Int) -> Binding<Bool> {
        Binding(get: { !skipped.contains(index) }, set: { if $0 { skipped.remove(index) } else { skipped.insert(index) } })
    }

    private func icon(_ node: FileNode) -> NSImage {
        if node.children != nil { return NSWorkspace.shared.icon(for: .folder) }
        return NSWorkspace.shared.icon(for: UTType(filenameExtension: (node.name as NSString).pathExtension) ?? .data)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: savePath)
        if panel.runModal() == .OK, let url = panel.url { savePath = url.path }
    }

    private func add() {
        var priorities: [Int]?
        if !skipped.isEmpty, let maxIndex = pending.files.map({ Int($0.index) }).max() {
            priorities = (0...maxIndex).map { skipped.contains($0) ? 0 : 4 }
        }
        model.commit(pending, savePath: savePath, priorities: priorities, paused: !start)
        model.finishAdd(pending)
    }
}

struct CreateTorrentSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var source: URL?
    @State private var trackers = ""
    @State private var webSeeds = ""
    @State private var comment = ""
    @State private var pieceSize = 0
    @State private var version = 0
    @State private var isPrivate = false
    @State private var startSeeding = true
    @State private var progress: Double?
    @State private var result: (url: URL, magnet: String)?
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            if let result {
                done(result)
            } else {
                form
            }
            Divider()
            HStack {
                if let progress {
                    ProgressView(value: progress).frame(width: 200)
                    Text("Hashing…").foregroundStyle(.secondary)
                }
                Spacer()
                if result != nil {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .disabled(progress != nil)
                    Button("Create…", action: create)
                        .keyboardShortcut(.defaultAction)
                        .disabled(source == nil || progress != nil)
                }
            }
            .padding(16)
        }
        .frame(width: 560)
        .alert("Couldn’t Create Torrent", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: {
            Text(error ?? "")
        }
    }

    private var form: some View {
        Form {
            Section {
                LabeledContent("Source") {
                    HStack {
                        if let source {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: source.path)).resizable().frame(width: 16, height: 16)
                            Text(source.lastPathComponent).lineLimit(1).truncationMode(.middle).help(source.path)
                        }
                        Button("Choose…", action: chooseSource)
                    }
                }
            }
            Section("Trackers") {
                TextEditor(text: $trackers)
                    .font(.body.monospaced())
                    .frame(height: 80)
                    .overlay(alignment: .topLeading) {
                        if trackers.isEmpty {
                            Text("One URL per line, empty line between tiers").foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false)
                        }
                    }
            }
            Section("Web Seeds") {
                TextEditor(text: $webSeeds).font(.body.monospaced()).frame(height: 44)
            }
            Section {
                TextField("Comment", text: $comment)
                Picker("Piece size", selection: $pieceSize) {
                    Text("Automatic").tag(0)
                    ForEach(4..<15) { p in Text(Fmt.bytes(Int64(16384 << (p - 4)))).tag(16384 << (p - 4)) }
                }
                Picker("Format", selection: $version) {
                    Text("Hybrid (v1 + v2)").tag(0)
                    Text("v1 only").tag(1)
                    Text("v2 only").tag(2)
                }
                Toggle("Private torrent", isOn: $isPrivate)
                Toggle("Start seeding", isOn: $startSeeding)
            }
        }
        .formStyle(.grouped)
        .disabled(progress != nil)
        .frame(height: 520)
    }

    private func done(_ r: (url: URL, magnet: String)) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.green)
            Text("Torrent Created").font(.title2.bold())
            Text(r.url.lastPathComponent).foregroundStyle(.secondary)
            Text(r.magnet).font(.caption.monospaced()).lineLimit(3).truncationMode(.middle).textSelection(.enabled)
                .padding(.horizontal, 30)
            HStack {
                Button("Copy Magnet Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(r.magnet, forType: .string)
                }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([r.url]) }
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity)
    }

    private func chooseSource() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.prompt = "Choose"
        panel.message = "Choose a file or folder to share"
        if panel.runModal() == .OK { source = panel.url }
    }

    private func create() {
        guard let source else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "torrent") ?? .data]
        panel.nameFieldStringValue = source.lastPathComponent + ".torrent"
        guard panel.runModal() == .OK, let output = panel.url else { return }
        let tiers = TrackersTab.tiers(trackers)
        let seeds = webSeeds.split(whereSeparator: \.isWhitespace).map(String.init)
        let (comment, pieceSize, version, isPrivate) = (comment, pieceSize, version, isPrivate)
        progress = 0
        Task.detached(priority: .userInitiated) {
            var link: NSString?
            let err = BTSession.createTorrent(source.path, output: output.path, trackers: tiers, webSeeds: seeds,
                                              pieceSize: Int32(pieceSize), isPrivate: isPrivate, comment: comment,
                                              version: Int32(version), progress: { p in
                DispatchQueue.main.async { progress = p }
            }, magnet: &link)
            let magnet = (link as String?) ?? ""
            await MainActor.run {
                progress = nil
                if let err { error = err; return }
                result = (output, magnet)
                if startSeeding {
                    model.commit(PendingAdd(source: output.path, isMagnet: false, name: source.lastPathComponent, size: 0, files: []),
                                 savePath: source.deletingLastPathComponent().path, priorities: nil, paused: false)
                }
            }
        }
    }
}
