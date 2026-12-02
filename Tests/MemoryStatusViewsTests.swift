import XCTest
@testable import SmartPhotoVault

/// Wording of the status marks (mockup legend and accessibility labels), and the banned-word rule.
final class MemoryStatusViewsTests: XCTestCase {
    func testChipWordsMatchTheMockup() {
        XCTAssertEqual(MemoryStatus.onPhone.chipTitle, "On phone")
        XCTAssertEqual(MemoryStatus.saved.chipTitle, "Saved")
        XCTAssertEqual(MemoryStatus.onPhoneAndSaved.chipTitle, "Both")
    }

    func testVoiceOverSaysWhereInWords() {
        XCTAssertEqual(MemoryStatus.onPhone.chipAccessibility, "Only on your phone")
        XCTAssertEqual(MemoryStatus.saved.chipAccessibility, "Saved to your drive, not on your phone")
        XCTAssertEqual(MemoryStatus.onPhoneAndSaved.chipAccessibility, "On your phone and saved to your drive")
        XCTAssertEqual(MemoryStatus.saved.thumbnailAccessibility(video: false, protected: true), "Photo, saved to your drive only, protected best")
        XCTAssertEqual(MemoryStatus.onPhoneAndSaved.thumbnailAccessibility(video: true, protected: false), "Video, on your phone and saved")
    }

    /// Memories files never use the words the brand avoids, and never reach the network (spec 8.2).
    func testMemoriesSourcesAvoidBannedWordsAndNetworking() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        let files = ["MemoryStore.swift", "MemoryYears.swift", "MemoryStatusViews.swift", "MemoriesTab.swift", "Protection.swift", "BringBack.swift",
                     "MemoryEvents.swift", "MemoryChildren.swift", "MemorySheets.swift", "MemoryViewer.swift", "MemoryChildPage.swift", "MilestoneRules.swift", "MilestoneReview.swift", "MemorySave.swift", "MemoryBringBack.swift", "MemoryMakeRoom.swift", "MemoryBestOf.swift", "MemoryPrivacy.swift", "ArchiveLayout.swift", "BestOf.swift"]
        for name in files {
            guard let text = try? String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8) else { continue }
            let lower = text.lowercased()
            for banned in ["junk", "boost", "cleaner", "cache", "byte for byte"] {
                XCTAssertFalse(lower.contains(banned), "\(name) uses \"\(banned)\".")
            }
            for network in ["URLSession", "URLRequest", "NWConnection", "CLGeocoder"] {
                XCTAssertFalse(text.contains(network), "\(name) mentions \(network).")
            }
        }
    }
}
