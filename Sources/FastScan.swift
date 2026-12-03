import Foundation

/// What the fast scan knows about one item before reading any file: the size Photos reports for
/// each of its files (`DuplicateScanner.reportedSize`), and when Photos last changed it.
struct ScanMetadata: Sendable, Equatable {
    struct File: Sendable, Equatable {
        let type: Int
        /// Nil when Photos doesn't report a size for this file.
        let size: Int64?
    }
    let id: String
    let mediaType: Int
    let modifiedAt: Date?
    let files: [File]

    /// Every file's size is known.
    var sizesKnown: Bool { !files.isEmpty && files.allSatisfy { $0.size != nil } }
    var reportedBytes: Int64 { files.reduce(0) { $0 + ($1.size ?? 0) } }
}

/// Decides which items the scan reads in full (SHA-256 of every file) and which it only checks.
/// Two items can only be exact duplicates when every file has the same size, so an item whose
/// sizes match no other item's can't be one; reading it would only cost time.
enum FastScanPlan {
    /// Media type plus every file's type and size, in a fixed order. Nil when a size is unknown.
    static func sizeKey(_ item: ScanMetadata) -> String? {
        guard item.sizesKnown else { return nil }
        return "\(item.mediaType)|" + item.files.map { "\($0.type):\($0.size ?? 0)" }.sorted().joined(separator: "|")
    }

    /// The items to read in full:
    /// - their sizes match another item's (a possible exact duplicate),
    /// - a file's size matches a file TidyAway already archived (so "already archived" still finds
    ///   an item saved again in Photos, `ArchiveRepeats`),
    /// - or Photos reports no size for a file, so nothing can be ruled out.
    /// Items with no files are never read; the scan notes them as unreadable, as before.
    static func itemsToRead(_ items: [ScanMetadata], archivedSizes: Set<Int64>) -> Set<String> {
        var counts: [String: Int] = [:]
        for item in items { if let key = sizeKey(item) { counts[key, default: 0] += 1 } }
        var read: Set<String> = []
        for item in items where !item.files.isEmpty {
            guard let key = sizeKey(item) else { read.insert(item.id); continue }
            if counts[key, default: 0] > 1 || item.files.contains(where: { archivedSizes.contains($0.size ?? -1) }) {
                read.insert(item.id)
            }
        }
        return read
    }

    /// The previous scan's fingerprints for an item, when they still hold: the same item, read in
    /// full last time, Photos reports the same modification date, and the same files with the same
    /// sizes. Otherwise nil and the item is read again.
    static func reusable(_ previous: AssetRecord?, for item: ScanMetadata) -> [ResourceFingerprint]? {
        guard let previous, previous.id == item.id, previous.isHashed, previous.mediaType == item.mediaType,
              let then = previous.modifiedAt, let now = item.modifiedAt, then == now, item.sizesKnown else { return nil }
        let before = previous.resources.map { "\($0.type):\($0.bytes)" }.sorted()
        let after = item.files.map { "\($0.type):\($0.size ?? -1)" }.sorted()
        return before == after ? previous.resources : nil
    }

    /// Files recorded for an item that was checked but not read: Photos' size and no digest.
    static func unread(_ item: ScanMetadata) -> [ResourceFingerprint] {
        item.files.map { ResourceFingerprint(type: $0.type, digest: "", bytes: $0.size ?? 0) }
    }
}

/// Counts and durations of the last scan, for the Activity log. Never file names.
struct ScanStats: Sendable, Equatable {
    var items = 0
    /// Read in full this time.
    var read = 0
    /// Read in full last time and unchanged since, so last time's fingerprints were kept.
    var reused = 0
    /// Only checked to be on this iPhone (no possible duplicate).
    var checked = 0
    var listSeconds: Double = 0
    var readSeconds: Double = 0

    var summary: String {
        let total = listSeconds + readSeconds
        func seconds(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) + " s" }
        return "Scan timings: \(items.formatted()) items in \(seconds(total)) (listing \(seconds(listSeconds)), reading \(seconds(readSeconds))). "
            + "\(read.formatted()) read in full, \(reused.formatted()) unchanged since the last scan, \(checked.formatted()) checked quickly."
    }
}

/// Lets a long loop report progress a few times a second instead of on every item.
struct ProgressThrottle {
    let interval: TimeInterval
    private var last: Date?

    init(interval: TimeInterval = 0.2) { self.interval = interval }

    /// True when enough time has passed since the last report, or when this is the last item.
    mutating func shouldReport(done: Int, total: Int, now: Date = Date()) -> Bool {
        if done >= total { last = now; return true }
        if let last, now.timeIntervalSince(last) < interval { return false }
        last = now
        return true
    }
}
