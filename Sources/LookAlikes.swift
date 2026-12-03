import Foundation
import SQLite3
import Vision

/// Look-alike shots: which photos form a set, and which one in each set is the best shot.
/// Everything runs on this iPhone on small copies; only numbers are kept, never a picture.
enum LookAlikes {
    // MARK: Thresholds — CALIBRATE on Ben's iPhone (on device, nothing uploaded)

    /// CALIBRATE. A photo can join a set only if it was taken at most this long after the set's last photo.
    static let maxGap: TimeInterval = 60
    /// CALIBRATE. A set never spans more than this, first photo to last, so a long afternoon at one spot
    /// is not one giant set.
    static let maxSpan: TimeInterval = 300
    /// CALIBRATE. Feature-print distance (revision 2, 0 is identical) to the closest photo in the set
    /// at or under which a photo counts as the same shot.
    static let sameShot: Float = 0.35
    /// CALIBRATE. The photo must also stay this close to the set's first photo, so a slow pan does not
    /// chain into one set of different pictures.
    static let setDrift: Float = 0.50
    /// The newest members of a set that a new photo is compared with (plus the first).
    static let compareRecent = 8
    /// A burst bigger than this starts a new set.
    static let maxSetSize = 40
    /// Sets still open at once; the oldest closes first.
    static let maxOpenSets = 24

    /// Side of the picture read for the best-shot check (faces, eyes, aesthetics).
    static let shotSide: CGFloat = 640

    // MARK: Best-shot weights — CALIBRATE

    /// CALIBRATE. How much sharp detail counts, relative to the sharpest photo in the set.
    static let sharpWeight = 0.40
    /// CALIBRATE. How much Apple's face capture quality counts (0 to 1), when faces were found.
    static let faceWeight = 0.35
    /// CALIBRATE. How much Apple's aesthetics score counts (iOS 18 and later).
    static let aestheticsWeight = 0.25
    /// Scores closer than this are a tie; the sharper photo wins.
    static let scoreTie = 0.02

    /// Feature prints of different revisions can't be compared, so one revision is used and stored.
    static let printRevision: Int = {
        VNGenerateImageFeaturePrintRequest.supportedRevisions.contains(VNGenerateImageFeaturePrintRequestRevision2)
            ? VNGenerateImageFeaturePrintRequestRevision2 : VNGenerateImageFeaturePrintRequest.defaultRevision
    }()

    /// The numbers in a feature print, as plain floats.
    static func vector(of observation: VNFeaturePrintObservation) -> [Float]? {
        let count = observation.elementCount
        let data = observation.data
        guard count > 0 else { return nil }
        switch observation.elementType {
        case .float:
            guard data.count >= count * MemoryLayout<Float>.size else { return nil }
            var values = [Float](repeating: 0, count: count)
            _ = values.withUnsafeMutableBytes { data.copyBytes(to: $0) }
            return values
        case .double:
            guard data.count >= count * MemoryLayout<Double>.size else { return nil }
            var values = [Double](repeating: 0, count: count)
            _ = values.withUnsafeMutableBytes { data.copyBytes(to: $0) }
            return values.map(Float.init)
        default:
            return nil
        }
    }

    /// Euclidean distance, the same measure Vision's `computeDistance` uses for feature prints.
    static func distance(_ a: [Float], _ b: [Float]) -> Float? {
        guard a.count == b.count, !a.isEmpty else { return nil }
        var sum: Float = 0
        for index in a.indices {
            let difference = a[index] - b[index]
            sum += difference * difference
        }
        return sum.squareRoot()
    }

    /// Vision reads at once: one on small machines (and CI simulators), up to three on bigger ones.
    static let visionConcurrency = min(3, max(1, ProcessInfo.processInfo.activeProcessorCount - 3))

    /// Vision and the synchronous Photos thumbnail calls run here, at utility priority, never on the
    /// main thread or Swift's shared task threads, so the screen stays responsive while they work.
    private static let visionQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "TidyAway.vision"
        queue.qualityOfService = .utility
        queue.maxConcurrentOperationCount = visionConcurrency
        return queue
    }()

    private final class Results<Output>: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [Output] = []
        func add(_ item: Output) {
            lock.lock()
            items.append(item)
            lock.unlock()
        }
        var all: [Output] {
            lock.lock()
            defer { lock.unlock() }
            return items
        }
    }

    /// Runs `work` on every input on the Vision queue, a few at a time. Results come back in any order.
    static func concurrently<Input, Output>(_ inputs: [Input], _ work: @escaping @Sendable (Input) -> Output) async -> [Output] {
        guard !inputs.isEmpty else { return [] }
        let results = Results<Output>()
        return await withCheckedContinuation { continuation in
            let operations = inputs.map { input in
                BlockOperation { autoreleasepool { results.add(work(input)) } }
            }
            let finish = BlockOperation { continuation.resume(returning: results.all) }
            for operation in operations { finish.addDependency(operation) }
            visionQueue.addOperations(operations + [finish], waitUntilFinished: false)
        }
    }
}

// MARK: - Grouping

private struct SetMember<Print> {
    let id: String
    let date: Date
    let print: Print
}

/// Puts photos into look-alike sets within short time windows. A photo is compared with the set
/// (its first photo and its newest ones), not only with the photo just before it.
enum LookAlikeGrouper {
    struct Photo: Equatable, Sendable {
        let id: String
        let date: Date
    }

    /// Sets of two or more photo ids, each in the order taken; sets in the order they start.
    /// `print` gives a photo's feature print (nil leaves it out); `distance` compares two prints.
    static func sets<Print>(_ photos: [Photo], print: (String) -> Print?, distance: (Print, Print) -> Float?) -> [[String]] {
        let ordered = photos.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
        var open: [[SetMember<Print>]] = []
        var done: [[SetMember<Print>]] = []
        for photo in ordered {
            // Sets this photo is too late for can't grow any more.
            var still: [[SetMember<Print>]] = []
            for set in open {
                guard let first = set.first, let last = set.last else { continue }
                if photo.date.timeIntervalSince(last.date) > LookAlikes.maxGap
                    || photo.date.timeIntervalSince(first.date) > LookAlikes.maxSpan {
                    done.append(set)
                } else {
                    still.append(set)
                }
            }
            open = still
            guard let mark = print(photo.id) else { continue }
            var chosen: Int?
            var closest = Float.greatestFiniteMagnitude
            for (index, set) in open.enumerated() where set.count < LookAlikes.maxSetSize {
                guard let first = set.first, let anchor = distance(mark, first.print), anchor <= LookAlikes.setDrift else { continue }
                var nearest = anchor
                for member in set.suffix(LookAlikes.compareRecent) {
                    if let value = distance(mark, member.print), value < nearest { nearest = value }
                }
                if nearest <= LookAlikes.sameShot, nearest < closest {
                    chosen = index
                    closest = nearest
                }
            }
            let member = SetMember(id: photo.id, date: photo.date, print: mark)
            if let chosen {
                open[chosen].append(member)
            } else {
                open.append([member])
                if open.count > LookAlikes.maxOpenSets { done.append(open.removeFirst()) }
            }
        }
        done += open
        return done
            .filter { $0.count > 1 }
            .sorted { a, b in a[0].date == b[0].date ? a[0].id < b[0].id : a[0].date < b[0].date }
            .map { set in set.map { $0.id } }
    }
}

// MARK: - Best shot

/// Picks the photo that stays in a look-alike set, and says why.
enum LookAlikeBest {
    struct Shot: Equatable, Sendable {
        let id: String
        var favorite = false
        /// Kept for good in TidyAway (see `Protection`).
        var keptForGood = false
        var edited = false
        var sharpness: Double = 0
        /// Nil until the best-shot check has read the photo.
        var faces: Int?
        var eyesOpen: Int?
        /// Apple's face capture quality, 0 to 1, averaged over faces.
        var faceQuality: Double?
        /// Apple's aesthetics score, about -1 to 1 (iOS 18 and later).
        var aesthetics: Double?

        var isProtected: Bool { favorite || keptForGood || edited }
        var allEyesOpen: Bool { (faces ?? 0) > 0 && eyesOpen == faces }
    }

    /// The photo to keep and why. A favorite, then one kept for good, then an edited one always stays.
    /// Otherwise: everyone's eyes open, then a score from sharpness, face quality and aesthetics,
    /// using only what was measured for every photo in the set.
    static func pick(_ shots: [Shot]) -> (id: String, reason: String)? {
        guard let first = shots.first else { return nil }
        let maxSharp = shots.map(\.sharpness).max() ?? 0
        let facesKnown = shots.allSatisfy { $0.faces != nil }
        let anyFaces = facesKnown && shots.contains { ($0.faces ?? 0) > 0 }
        let useQuality = anyFaces && shots.contains { $0.faceQuality != nil }
        let useAesthetics = shots.allSatisfy { $0.aesthetics != nil }

        func score(_ shot: Shot) -> Double {
            var total = 0.0, weights = 0.0
            if maxSharp > 0 {
                total += LookAlikes.sharpWeight * shot.sharpness / maxSharp
                weights += LookAlikes.sharpWeight
            }
            if useQuality {
                total += LookAlikes.faceWeight * (shot.faceQuality ?? 0)
                weights += LookAlikes.faceWeight
            }
            if useAesthetics, let value = shot.aesthetics {
                total += LookAlikes.aestheticsWeight * min(max((value + 1) / 2, 0), 1)
                weights += LookAlikes.aestheticsWeight
            }
            return weights > 0 ? total / weights : 0
        }

        /// True when `a` should stay rather than `b`.
        func better(_ a: Shot, _ b: Shot) -> Bool {
            if a.favorite != b.favorite { return a.favorite }
            if a.keptForGood != b.keptForGood { return a.keptForGood }
            if a.edited != b.edited { return a.edited }
            if anyFaces {
                if a.allEyesOpen != b.allEyesOpen { return a.allEyesOpen }
                let openA = a.eyesOpen ?? 0, openB = b.eyesOpen ?? 0
                if openA != openB { return openA > openB }
            }
            let scoreA = score(a), scoreB = score(b)
            if abs(scoreA - scoreB) > LookAlikes.scoreTie { return scoreA > scoreB }
            if a.sharpness != b.sharpness { return a.sharpness > b.sharpness }
            return a.id < b.id
        }

        let best = shots.dropFirst().reduce(first) { better($1, $0) ? $1 : $0 }
        return (best.id, reason(for: best, among: shots, anyFaces: anyFaces, useQuality: useQuality, useAesthetics: useAesthetics))
    }

    private static func reason(for best: Shot, among shots: [Shot], anyFaces: Bool, useQuality: Bool, useAesthetics: Bool) -> String {
        var parts: [String] = []
        if anyFaces, best.allEyesOpen, shots.contains(where: { !$0.allEyesOpen }) {
            parts.append((best.faces ?? 0) == 1 ? "eyes open" : "everyone's eyes open")
        }
        if useQuality, (best.faces ?? 0) > 0, let quality = best.faceQuality,
           quality >= (shots.compactMap(\.faceQuality).max() ?? 0) {
            parts.append((best.faces ?? 0) == 1 ? "the clearest face" : "the clearest faces")
        }
        if best.sharpness > 0, best.sharpness >= (shots.map(\.sharpness).max() ?? 0) { parts.append("the sharpest") }
        if useAesthetics, let value = best.aesthetics, value >= (shots.compactMap(\.aesthetics).max() ?? value) {
            parts.append("the best looking")
        }
        return parts.isEmpty ? "the best shot" : parts.joined(separator: ", ")
    }
}

/// What the best-shot check reads in one photo.
struct ShotRead: Equatable, Sendable {
    var faces = 0
    var eyesOpen = 0
    var faceQuality: Double?
    var aesthetics: Double?
}

struct ShotResult: Sendable {
    let id: String
    let read: ShotRead?
}

/// Reads faces, eyes and (iOS 18 and later) Apple's aesthetics score on a small copy, on this iPhone.
enum ShotReader {
    static func read(_ id: String) -> ShotRead? {
        guard let image = BestShotReader.picture(id, side: LookAlikes.shotSide) else { return nil }
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let quality = VNDetectFaceCaptureQualityRequest()
        let landmarks = VNDetectFaceLandmarksRequest()
        guard (try? handler.perform([quality, landmarks])) != nil else { return nil }
        var read = ShotRead()
        let faces = landmarks.results ?? []
        read.faces = faces.count
        read.eyesOpen = faces.filter { face in
            guard let left = face.landmarks?.leftEye?.normalizedPoints, let right = face.landmarks?.rightEye?.normalizedPoints else { return false }
            return BestShot.openness(left) > BestShot.openEye && BestShot.openness(right) > BestShot.openEye
        }.count
        let qualities = (quality.results ?? []).compactMap(\.faceCaptureQuality).map(Double.init)
        if !qualities.isEmpty { read.faceQuality = qualities.reduce(0, +) / Double(qualities.count) }
        if #available(iOS 18.0, *) {
            // Its own perform: if it fails, the face results still count.
            let aesthetics = VNCalculateImageAestheticsScoresRequest()
            if (try? handler.perform([aesthetics])) != nil,
               let found = aesthetics.results?.first as? VNImageAestheticsScoresObservation {
                read.aesthetics = Double(found.overallScore)
            }
        }
        return read
    }
}

// MARK: - Feature print cache

/// Feature prints saved per photo with the Vision revision that made them, so a rescan or a change
/// of thresholds never reads a photo again. Numbers only, on this iPhone.
final class FeaturePrintStore: @unchecked Sendable {
    private var database: OpaquePointer?
    private let lock = NSLock()
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private static let sharedLock = NSLock()
    private static var shared: FeaturePrintStore?

    init(url: URL) throws {
        guard sqlite3_open(url.path, &database) == SQLITE_OK else {
            sqlite3_close(database)
            database = nil
            throw NSError(domain: "FeaturePrintStore", code: 1)
        }
        guard sqlite3_exec(database, "CREATE TABLE IF NOT EXISTS prints (id TEXT PRIMARY KEY, revision INTEGER NOT NULL, data BLOB NOT NULL)",
                           nil, nil, nil) == SQLITE_OK else {
            sqlite3_close(database)
            database = nil
            throw NSError(domain: "FeaturePrintStore", code: 2)
        }
    }

    deinit { sqlite3_close(database) }

    static func standard() -> FeaturePrintStore? {
        sharedLock.lock()
        defer { sharedLock.unlock() }
        if let shared { return shared }
        guard let folder = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("SmartPhotoVault", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = try? FeaturePrintStore(url: folder.appendingPathComponent("feature-prints.sqlite"))
        shared = store
        return store
    }

    func save(_ prints: [String: [Float]], revision: Int) {
        guard !prints.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        sqlite3_exec(database, "BEGIN IMMEDIATE", nil, nil, nil)
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(database, "INSERT OR REPLACE INTO prints(id, revision, data) VALUES(?,?,?)", -1, &statement, nil) == SQLITE_OK {
            for (id, values) in prints {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                sqlite3_bind_text(statement, 1, id, -1, transient)
                sqlite3_bind_int64(statement, 2, Int64(revision))
                values.withUnsafeBytes { bytes in
                    _ = sqlite3_bind_blob(statement, 3, bytes.baseAddress, Int32(bytes.count), transient)
                }
                sqlite3_step(statement)
            }
        }
        sqlite3_finalize(statement)
        sqlite3_exec(database, "COMMIT", nil, nil, nil)
    }

    /// Photos with a print of this revision.
    func ids(revision: Int) -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        var found = Set<String>()
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT id FROM prints WHERE revision=?", -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(revision))
        while sqlite3_step(statement) == SQLITE_ROW {
            if let text = sqlite3_column_text(statement, 0) { found.insert(String(cString: text)) }
        }
        return found
    }

    func vector(_ id: String, revision: Int) -> [Float]? {
        lock.lock()
        defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT data FROM prints WHERE id=? AND revision=?", -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        return load(statement, id: id, revision: revision)
    }

    /// Groups photos with saved prints into look-alike sets. Prints are read one at a time and only
    /// held while their set is open. Also gives back which photos had a print.
    func lookAlikeSets(_ photos: [LookAlikeGrouper.Photo], revision: Int = LookAlikes.printRevision) -> (sets: [[String]], printed: Set<String>) {
        lock.lock()
        defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT data FROM prints WHERE id=? AND revision=?", -1, &statement, nil) == SQLITE_OK else { return ([], []) }
        defer { sqlite3_finalize(statement) }
        var printed = Set<String>()
        let sets = LookAlikeGrouper.sets(photos, print: { id -> [Float]? in
            let found = self.load(statement, id: id, revision: revision)
            if found != nil { printed.insert(id) }
            return found
        }, distance: LookAlikes.distance)
        return (sets, printed)
    }

    /// Keeps only photos that are still in the library.
    func keep(only ids: Set<String>) {
        let stale = self.allIDs().subtracting(ids)
        guard !stale.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        sqlite3_exec(database, "BEGIN IMMEDIATE", nil, nil, nil)
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(database, "DELETE FROM prints WHERE id=?", -1, &statement, nil) == SQLITE_OK {
            for id in stale {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                sqlite3_bind_text(statement, 1, id, -1, transient)
                sqlite3_step(statement)
            }
        }
        sqlite3_finalize(statement)
        sqlite3_exec(database, "COMMIT", nil, nil, nil)
    }

    private func allIDs() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        var found = Set<String>()
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT id FROM prints", -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            if let text = sqlite3_column_text(statement, 0) { found.insert(String(cString: text)) }
        }
        return found
    }

    /// Runs a prepared "SELECT data ... WHERE id=? AND revision=?". The caller holds the lock.
    private func load(_ statement: OpaquePointer?, id: String, revision: Int) -> [Float]? {
        sqlite3_reset(statement)
        sqlite3_clear_bindings(statement)
        sqlite3_bind_text(statement, 1, id, -1, transient)
        sqlite3_bind_int64(statement, 2, Int64(revision))
        guard sqlite3_step(statement) == SQLITE_ROW, let blob = sqlite3_column_blob(statement, 0) else { return nil }
        let bytes = Int(sqlite3_column_bytes(statement, 0))
        let count = bytes / MemoryLayout<Float>.size
        guard count > 0 else { return nil }
        var values = [Float](repeating: 0, count: count)
        _ = values.withUnsafeMutableBytes { memcpy($0.baseAddress!, blob, count * MemoryLayout<Float>.size) }
        return values
    }
}
