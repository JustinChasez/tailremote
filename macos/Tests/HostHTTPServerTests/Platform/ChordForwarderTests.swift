import CoreGraphics
import XCTest
@testable import FangRemote

final class ChordForwarderTests: XCTestCase {
    func testViewerChordGating() {
        // ⌘Tab and ⌘⇧Tab forward while a FangRemote viewer window is frontmost.
        XCTAssertTrue(ChordForwarder.isViewerChord(keyCode: 48, flags: [.maskCommand],
            frontmostBundleID: "com.google.Chrome", windowTitle: "work-pc · FangRemote"))
        XCTAssertTrue(ChordForwarder.isViewerChord(keyCode: 48, flags: [.maskCommand, .maskShift],
            frontmostBundleID: "com.apple.Safari", windowTitle: " home · Display 1 · FangRemote "))

        // Everything else stays local.
        XCTAssertFalse(ChordForwarder.isViewerChord(keyCode: 40, flags: [.maskCommand],
            frontmostBundleID: "com.google.Chrome", windowTitle: "work-pc · FangRemote")) // ⌘K, not Tab
        XCTAssertFalse(ChordForwarder.isViewerChord(keyCode: 48, flags: [],
            frontmostBundleID: "com.google.Chrome", windowTitle: "work-pc · FangRemote")) // no ⌘
        XCTAssertFalse(ChordForwarder.isViewerChord(keyCode: 12, flags: [.maskCommand],
            frontmostBundleID: "com.google.Chrome", windowTitle: "work-pc · FangRemote")) // ⌘Q
        XCTAssertFalse(ChordForwarder.isViewerChord(keyCode: 48, flags: [.maskCommand],
            frontmostBundleID: "com.apple.Terminal", windowTitle: "work-pc · FangRemote")) // not a known browser
        XCTAssertFalse(ChordForwarder.isViewerChord(keyCode: 48, flags: [.maskCommand],
            frontmostBundleID: "com.google.Chrome", windowTitle: "Some Other App")) // not a viewer window
        XCTAssertFalse(ChordForwarder.isViewerChord(keyCode: 48, flags: [.maskCommand],
            frontmostBundleID: nil, windowTitle: "work-pc · FangRemote"))
        XCTAssertFalse(ChordForwarder.isViewerChord(keyCode: 48, flags: [.maskCommand],
            frontmostBundleID: "com.google.Chrome", windowTitle: nil))
    }
}