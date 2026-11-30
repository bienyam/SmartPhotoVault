import SwiftUI
import UniformTypeIdentifiers

/// One file found in a folder the person picked in Files.
struct LargeFile: Identifiable, Equatable, Sendable {
    let url: URL
    /// Where it is inside the picked folder, for display ("Downloads/Trips").
    let folder: String
    /// Its full size.
    let bytes: Int64
    /// Space it takes on this iPhone now. Zero when only its iCloud copy is kept.
    let localBytes: Int64
    /// True for iCloud Drive files, which can drop their download and stay in iCloud.
    let inICloud: Bool
    let modified: Date?
    var id: URL { url }
    var name: String { url.lastPathComponent }
    var downloaded: Bool { localBytes > 0 }
}

/// What a folder scan found: the biggest files first, and how much the folder holds on this iPhone.
struct LargeFileScan: Equatable, Sendable {
    var files: [LargeFile] = []
    var fileCount = 0
    var localBytes: Int64 = 0
    /// More big files than are listed.
    var more = false

    static let minimum: Int64 = 10_000_000
    static let listed = 300

    /// Walks the folder and everything in it. Reads sizes only, never file contents. Blocking: call it
    /// off the main thread, inside the folder's security scope.
    static func scan(_ folder: URL, minimum: Int64 = minimum, limit: Int = listed, cancelled: () -> Bool = { false },
                     counted: (Int) -> Void = { _ in }) -> LargeFileScan {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                      .isUbiquitousItemKey, .contentModificationDateKey]
        var result = LargeFileScan()
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys,
                                                        options: [.skipsPackageDescendants], errorHandler: { _, _ in true }) else {
            return result
        }
        let base = folder.standardizedFileURL.path
        var found: [LargeFile] = []
        for case let url as URL in walk {
            if cancelled() { break }
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            result.fileCount += 1
            if result.fileCount % 200 == 0 { counted(result.fileCount) }
            let local = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
            result.localBytes += local
            let bytes = Int64(values.fileSize ?? 0)
            guard bytes >= minimum else { continue }
            let parent = url.deletingLastPathComponent().standardizedFileURL.path
            let inside = parent.hasPrefix(base) ? String(parent.dropFirst(base.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/")) : ""
            found.append(LargeFile(url: url, folder: inside.isEmpty ? folder.lastPathComponent : "\(folder.lastPathComponent)/\(inside)",
                                   bytes: bytes, localBytes: local, inICloud: values.isUbiquitousItem == true,
                                   modified: values.contentModificationDate))
        }
        found.sort { $0.bytes == $1.bytes ? $0.url.path < $1.url.path : $0.bytes > $1.bytes }
        result.more = found.count > limit
        result.files = Array(found.prefix(limit))
        counted(result.fileCount)
        return result
    }
}

/// What can be done with the picked files. Both keep a way back.
enum LargeFileAction: String, Identifiable {
    /// iCloud Drive: drop the copy on this iPhone; the file stays in iCloud and downloads again when opened.
    case removeDownload
    /// Move to Recently Deleted in Files, where it can be restored for 30 days. If the place can't do
    /// that, the file stays: TidyAway never deletes a picked file outright.
    case moveToRecentlyDeleted
    var id: String { rawValue }

    func shortLine(count: Int) -> String {
        let files = "\(count.formatted()) \(count == 1 ? "file" : "files")"
        switch self {
        case .removeDownload: return "I understand \(files) stay in iCloud Drive and download again when I open them."
        case .moveToRecentlyDeleted: return "I understand \(files) move to Recently Deleted in Files, where I can restore them for 30 days."
        }
    }

    func fullText(count: Int, folder: String) -> String {
        switch self {
        case .removeDownload:
            return "I authorize TidyAway to remove the downloaded copy of \(count.formatted()) selected files in \(folder) from this \(Device.name). Each file stays in iCloud Drive and on your other devices, and downloads again when you open it. Files that aren't fully in iCloud yet keep their download."
        case .moveToRecentlyDeleted:
            return "I authorize TidyAway to move \(count.formatted()) selected files in \(folder) to Recently Deleted in the Files app. You can restore them there for 30 days; after that, or if you empty it, they are gone for good. In iCloud Drive they leave your other devices too. A file in a place that has no Recently Deleted stays where it is."
        }
    }

    /// Does it to one file. Blocking: call it off the main thread, inside the folder's security scope.
    func perform(_ url: URL) throws {
        var coordination: NSError?
        var failure: Error?
        let coordinator = NSFileCoordinator()
        switch self {
        case .removeDownload:
            coordinator.coordinate(writingItemAt: url, options: [], error: &coordination) { target in
                do { try FileManager.default.evictUbiquitousItem(at: target) } catch { failure = error }
            }
        case .moveToRecentlyDeleted:
            coordinator.coordinate(writingItemAt: url, options: .forDeleting, error: &coordination) { target in
                do { try FileManager.default.trashItem(at: target, resultingItemURL: nil) } catch { failure = error }
            }
        }
        if let error = coordination ?? failure { throw error }
    }
}

/// Storage Checkup › Large files in Files: pick a folder (iCloud Drive, On My iPhone, Downloads, a drive),
/// see its biggest files, and remove the download or move picked files to Recently Deleted.
struct LargeFilesView: View {
    @State private var folder: URL?
    @State private var scan: LargeFileScan?
    @State private var scanning = false
    @State private var counted = 0
    @State private var picking = false
    @State private var picked: Set<URL> = []
    @State private var action: LargeFileAction?
    @State private var agreed = false
    @State private var working = false
    @State private var message: String?
    @State private var scanTask: Task<Void, Never>?

    private var pickedFiles: [LargeFile] { (scan?.files ?? []).filter { picked.contains($0.url) } }
    private var pickedLocal: Int64 { pickedFiles.reduce(0) { $0 + $1.localBytes } }
    private var canRemoveDownload: Bool { !pickedFiles.isEmpty && pickedFiles.allSatisfy { $0.inICloud && $0.downloaded } }

    var body: some View {
        List {
            Section {
                Text("Find the biggest files in a folder you choose in Files: iCloud Drive, On My \(Device.name), Downloads or a drive. TidyAway reads sizes only, never what's inside.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button(folder == nil ? "Choose a folder" : "Choose another folder") { picking = true }
                    .font(.headline)
                    .disabled(scanning || working)
                    .accessibilityIdentifier("large-files-choose")
            }
            if scanning {
                Section {
                    ProgressView("Looking through \(counted.formatted()) files…")
                    Button("Stop") { scanTask?.cancel() }
                }
            }
            if let message {
                Section { Text(message).font(.subheadline).accessibilityIdentifier("large-files-message") }
            }
            if let scan, let folder, !scanning {
                Section {
                    LabeledContent("On this \(Device.name)", value: scan.localBytes.fileSize)
                        .accessibilityIdentifier("large-files-local")
                    LabeledContent("Files looked at", value: scan.fileCount.formatted())
                } header: {
                    Text(folder.lastPathComponent)
                }
                if scan.files.isEmpty {
                    Section { Text("No files of 10 MB or more here.").foregroundStyle(.secondary) }
                } else {
                    Section {
                        Button(picked.count == scan.files.count ? "Select none" : "Select all") {
                            picked = picked.count == scan.files.count ? [] : Set(scan.files.map(\.url))
                            agreed = false
                        }
                        .accessibilityIdentifier("large-files-select-all")
                        ForEach(scan.files) { file in
                            Button { toggle(file) } label: { row(file) }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(picked.contains(file.url) ? .isSelected : [])
                                .accessibilityIdentifier("large-file")
                        }
                    } header: {
                        Text("10 MB or more, biggest first")
                    } footer: {
                        if scan.more { Text("Showing the biggest \(LargeFileScan.listed). Choose a smaller folder to see the rest.") }
                    }
                }
            }
        }
        .navigationTitle("Large files in Files")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(working)
        .safeAreaInset(edge: .bottom) {
            if !picked.isEmpty { bar }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { start(url) }
        }
        .onDisappear { scanTask?.cancel() }
    }

    private func row(_ file: LargeFile) -> some View {
        HStack(spacing: 12) {
            Image(systemName: picked.contains(file.url) ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(picked.contains(file.url) ? Brand.primary : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).lineLimit(2)
                Text(file.folder).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(file.downloaded ? (file.inICloud ? "On this \(Device.name) and in iCloud" : "On this \(Device.name)") : "In iCloud only, not taking space here")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(file.bytes.fileSize).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(picked.count.formatted()) selected · \(pickedLocal.fileSize) on this \(Device.name)")
                .font(.subheadline.weight(.semibold))
            if let action {
                HStack(spacing: 4) {
                    Button { agreed.toggle() } label: {
                        Label(action.shortLine(count: picked.count), systemImage: agreed ? "checkmark.square.fill" : "square")
                            .font(.footnote).multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityAddTraits(agreed ? .isSelected : [])
                    .accessibilityIdentifier("large-files-signoff")
                    InfoButton(title: "What you're agreeing to", text: action.fullText(count: picked.count, folder: folder?.lastPathComponent ?? "this folder"))
                }
                HStack {
                    Button("Back") { self.action = nil; agreed = false }
                        .frame(minHeight: 50)
                    Button { Task { await run(action) } } label: {
                        Group {
                            if working { ProgressView() } else {
                                Text(action == .removeDownload ? "Remove \(picked.count.formatted()) downloads" : "Move \(picked.count.formatted()) to Recently Deleted")
                            }
                        }
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.primary)
                    .disabled(!agreed || working)
                    .accessibilityIdentifier("large-files-confirm")
                }
            } else {
                if canRemoveDownload {
                    Button("Remove download, keep in iCloud") { action = .removeDownload; agreed = false }
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("large-files-remove-download")
                }
                Button("Move to Recently Deleted") { action = .moveToRecentlyDeleted; agreed = false }
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("large-files-delete")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial)
    }

    private func toggle(_ file: LargeFile) {
        if picked.contains(file.url) { picked.remove(file.url) } else { picked.insert(file.url) }
        agreed = false
        action = nil
    }

    private func start(_ url: URL, keepMessage: Bool = false) {
        scanTask?.cancel()
        folder = url
        picked = []
        action = nil
        if !keepMessage { message = nil }
        scanning = true
        counted = 0
        scanTask = Task {
            let gate = ArchiveGate()
            let found = await withTaskCancellationHandler {
                await Task.detached(priority: .userInitiated) { () -> LargeFileScan in
                    let active = url.startAccessingSecurityScopedResource()
                    defer { if active { url.stopAccessingSecurityScopedResource() } }
                    return LargeFileScan.scan(url, cancelled: { !gate.isOpen }) { count in
                        Task { @MainActor in counted = count }
                    }
                }.value
            } onCancel: { gate.close() }
            scan = found
            scanning = false
            if Task.isCancelled, !keepMessage { message = "Stopped. These are the biggest files found so far." }
        }
    }

    /// Does the chosen action to each picked file, one at a time. A file that can't be done stays.
    private func run(_ action: LargeFileAction) async {
        guard agreed, !working, let folder else { return }
        let files = pickedFiles
        working = true
        let store = try? InventoryStore.openDefault()
        let what = action == .removeDownload ? "remove the download of" : "move to Recently Deleted"
        try? store?.log("Authorized TidyAway to \(what) \(files.count) file(s) picked in Files.")
        let before = DeviceStorage.current()?.available
        let outcome = await Task.detached(priority: .userInitiated) { () -> (done: [URL], kept: Int) in
            let active = folder.startAccessingSecurityScopedResource()
            defer { if active { folder.stopAccessingSecurityScopedResource() } }
            var done: [URL] = []
            var kept = 0
            for file in files {
                do { try action.perform(file.url); done.append(file.url) } catch { kept += 1 }
            }
            return (done, kept)
        }.value
        try? store?.log("Files: \(outcome.done.count) done, \(outcome.kept) stayed where they were.")
        var lines: [String] = []
        if !outcome.done.isEmpty {
            lines.append(action == .removeDownload
                         ? "Removed the download of \(outcome.done.count.formatted()) \(outcome.done.count == 1 ? "file" : "files"). They stay in iCloud Drive."
                         : "Moved \(outcome.done.count.formatted()) \(outcome.done.count == 1 ? "file" : "files") to Recently Deleted in Files.")
        }
        if outcome.kept > 0 {
            lines.append(action == .removeDownload
                         ? "\(outcome.kept.formatted()) kept their download (not fully in iCloud yet, or the place doesn't allow it)."
                         : "\(outcome.kept.formatted()) stayed: that place has no Recently Deleted. Delete them in the Files app if you want.")
        }
        if let before, let after = DeviceStorage.current()?.available, let gained = SpaceGained.bytes(before: before, after: after) {
            lines.append("Free space rose \(gained.fileSize).")
        }
        message = lines.joined(separator: " ")
        working = false
        agreed = false
        self.action = nil
        picked = []
        start(folder, keepMessage: true)
    }
}
