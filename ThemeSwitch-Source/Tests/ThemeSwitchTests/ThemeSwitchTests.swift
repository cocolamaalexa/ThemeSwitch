import XCTest
@testable import ThemeSwitch

final class ThemeSwitchTests: XCTestCase {
    @MainActor
    func testCaptureAndApplyOwnPhoto() async throws {
        // Desktop is currently Index.A (Golden Gate copy). Set RED via the
        // same NSWorkspace call a user would make, then capture a snapshot.
        try NSWorkspace.shared.setDesktopImageURL(
            URL(fileURLWithPath: "/tmp/ThemeSwitchTest-RED.png"),
            for: NSScreen.main!, options: [:])
        try await Task.sleep(nanoseconds: 1_000_000_000) // let agent flush Index.plist
        let store = LookStore()
        let id = UUID()
        let (file, _) = store.captureSnapshot(for: id)
        XCTAssertFalse(file.isEmpty)
        XCTAssertTrue(store.applySnapshot(named: file))
        try await Task.sleep(nanoseconds: 1_000_000_000) // let agent re-read Index.plist
        let url = NSWorkspace.shared.desktopImageURL(for: NSScreen.main!)!
        XCTAssertEqual(url.lastPathComponent, "\(id.uuidString)-ThemeSwitchTest-RED.png")
        XCTAssertTrue(url.path.contains("/ThemeSwitch/wallpapers/"))
        // Restore the real desktop afterwards.
        defer {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/cp")
            p.arguments = ["/tmp/Index.A.plist",
                           "\(NSHomeDirectory())/Library/Application Support/com.apple.wallpaper/Store/Index.plist"]
            try? p.run()
            let k = Process()
            k.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            k.arguments = ["WallpaperAgent"]
            try? k.run()
        }
    }

    @MainActor
    func testColorsCaptureApplyAndMissingKeyRestore() async throws {
        let store = LookStore()
        // Save the real colors (incl. key absence) and restore them in defer.
        let orig = store.captureColors()
        defer { store.applyColors(accent: orig.accent, highlight: orig.highlight) }
        // Set test colors, capture, then apply and verify via defaults read.
        store.applyColors(accent: 0, highlight: "1.000000 0.000000 0.000000 Red")
        let captured = store.captureColors()
        XCTAssertEqual(captured.accent, 0)
        XCTAssertEqual(captured.highlight, "1.000000 0.000000 0.000000 Red")
        store.applyColors(accent: 3, highlight: "0.384000 0.729000 0.275000 Green")
        store.applyColors(accent: captured.accent, highlight: captured.highlight)
        XCTAssertEqual(store.captureColors().accent, 0)
        // Missing keys: capture nil, apply nil → keys deleted, not written.
        store.applyColors(accent: nil, highlight: nil)
        XCTAssertNil(store.captureColors().accent)
        XCTAssertNil(store.captureColors().highlight)
        XCTAssertEqual(store.accentLabel(for: SavedLook(name: "x", indexFileName: "i",
                                                        wallpaperSummary: "s")),
                       "Default (key absent)")
    }

    @MainActor
    func testIconStyleCaptureApplyAndMissingKeyRestore() async throws {
        let store = LookStore()
        let orig = store.captureIconStyle()
        defer { store.applyIconStyle(theme: orig.theme, tint: orig.tint) }
        store.applyIconStyle(theme: "ClearLight", tint: "Orange")
        let captured = store.captureIconStyle()
        XCTAssertEqual(captured.theme, "ClearLight")
        XCTAssertEqual(captured.tint, "Orange")
        store.applyIconStyle(theme: "TintedDark", tint: "Blue")
        store.applyIconStyle(theme: captured.theme, tint: captured.tint)
        XCTAssertEqual(store.captureIconStyle().theme, "ClearLight")
        store.applyIconStyle(theme: nil, tint: nil) // Default + Automatic
        XCTAssertNil(store.captureIconStyle().theme)
        XCTAssertNil(store.captureIconStyle().tint)
        XCTAssertEqual(store.iconLabel(for: SavedLook(name: "x", indexFileName: "i",
                                                     wallpaperSummary: "s",
                                                     iconThemeRaw: "TintedAutomatic",
                                                     iconTintRaw: nil)),
                       "Tinted · Auto")
        XCTAssertEqual(store.iconTintLabel(for: SavedLook(name: "x", indexFileName: "i",
                                                         wallpaperSummary: "s")),
                       "Automatic")
    }

    func testSavedLookRoundTrip() throws {
        let look = SavedLook(name: "Test", indexFileName: "x-Index.plist",
                             wallpaperSummary: "Aerials")
        let data = try JSONEncoder().encode(look)
        XCTAssertEqual(try JSONDecoder().decode(SavedLook.self, from: data).name, "Test")
    }
}
