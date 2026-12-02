import Foundation
import Photos

/// How many items of a group are where (spec 4.5, mockup counts card): On phone, Both, Saved.
struct MemoryTally: Equatable, Sendable {
    var onPhone = 0
    var onPhoneAndSaved = 0
    var savedOnly = 0

    var total: Int { onPhone + onPhoneAndSaved + savedOnly }
    /// Everything in Apple Photos on this iPhone, saved or not.
    var onYourIPhone: Int { onPhone + onPhoneAndSaved }
    /// Everything with a checked copy on the person's storage.
    var saved: Int { onPhoneAndSaved + savedOnly }

    mutating func add(_ status: MemoryStatus) {
        switch status {
        case .onPhone: onPhone += 1
        case .onPhoneAndSaved: onPhoneAndSaved += 1
        case .saved: savedOnly += 1
        case .gone: break
        }
    }

    /// The one chip a year or event card shows (mockup: On phone, Saved, Both): where most of it is.
    /// Ties go to the safer-sounding state only when it is true for every item, so a chip never overstates.
    var chip: MemoryStatus {
        if total > 0, savedOnly == total { return .saved }
        if onPhone >= onPhoneAndSaved && onPhone >= savedOnly { return .onPhone }
        return onPhoneAndSaved >= savedOnly ? .onPhoneAndSaved : .saved
    }

    /// The sentence under the counts card on a year or event (mockup, event screen).
    var unsavedLine: String {
        onPhone == 0 ? "Everything here has a checked copy on your drive."
            : "\(onPhone.formatted()) \(onPhone == 1 ? "item is" : "items are") only on this \(Device.name). Save them and they are safe on your own drive."
    }
}

/// One year of the family's photos and videos.
struct MemoryYear: Identifiable, Equatable, Sendable {
    /// Nil collects items with no capture date ("Undated").
    let year: Int?
    var photos = 0
    var videos = 0
    var tally = MemoryTally()
    /// The newest photo on the phone, for the row's picture.
    var coverPhotoID: String?

    var id: String { year.map(String.init) ?? "undated" }
    var title: String { year.map(String.init) ?? "Undated" }
    var count: Int { photos + videos }
}

/// Builds the Years list from the last scan and the Memories database. Pure, so it is tested directly.
enum MemoryYears {
    /// - Parameters:
    ///   - assets: what is in Apple Photos now (the last scan).
    ///   - statusByPhoto: status of items Memories knows about, by Photos ID. Unknown photos are On phone.
    ///   - away: memory items no longer on the phone that still have a saved copy.
    static func make(assets: [AssetRecord], statusByPhoto: [String: MemoryStatus], away: [MemoryItem],
                     calendar: Calendar = .current) -> [MemoryYear] {
        var years: [Int?: MemoryYear] = [:]
        var newest: [Int?: Date] = [:]
        for asset in assets where asset.issue == nil {
            let year = asset.createdAt.map { calendar.component(.year, from: $0) }
            var entry = years[year] ?? MemoryYear(year: year)
            if asset.mediaType == PHAssetMediaType.video.rawValue { entry.videos += 1 } else { entry.photos += 1 }
            entry.tally.add(statusByPhoto[asset.id] ?? .onPhone)
            if asset.mediaType == PHAssetMediaType.image.rawValue,
               let taken = asset.createdAt, taken >= (newest[year] ?? .distantPast) {
                newest[year] = taken
                entry.coverPhotoID = asset.id
            }
            years[year] = entry
        }
        for item in away where item.status == .saved {
            var entry = years[item.year] ?? MemoryYear(year: item.year)
            if item.media == PHAssetMediaType.video.rawValue { entry.videos += 1 } else { entry.photos += 1 }
            entry.tally.add(.saved)
            years[item.year] = entry
        }
        // Newest year first; Undated last.
        return years.values.sorted { a, b in
            switch (a.year, b.year) {
            case let (x?, y?): return x > y
            case (nil, _): return false
            case (_, nil): return true
            }
        }
    }
}
