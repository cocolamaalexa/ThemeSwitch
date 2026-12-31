import AppKit
import Foundation

@MainActor
final class LookStore: ObservableObject {
    @Published var looks: [SavedLook] = []
    @Published var selectedID: UUID?
    @Published var statusMessage: String = ""
    @Published var hasBackup: Bool = false
    /// UI only: which look was most recently loaded (checkmark). Not persisted.
    @Published var appliedID: UUID?

    private let fm = FileManager.default
    private var root: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appending(path: "ThemeSwitch")
    }
    private var snapshotsDir: URL { root.appending(path: "snapshots") }
    private var wallpapersDir: URL { root.appending(path: "wallpapers") }
    private var looksFile: URL { root.appending(path: "looks.json") }
    private var backupFile: URL { root.appending(path: "backup.json") }
    private var originalBackup: URL { root.appending(path: "Index.original.plist") }
    private var storeIndex: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appending(path: "com.apple.wallpaper/Store/Index.plist")
    }

    init() {
        try? fm.createDirectory(at: snapshotsDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: wallpapersDir, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: looksFile),
           let decoded = try? JSONDecoder().decode([SavedLook].self, from: data) {
            looks = decoded.filter { !$0.indexFileName.isEmpty }
        }
        hasBackup = fm.fileExists(atPath: backupFile.path)
    }

    // MARK: - Snapshot capture / apply

    func captureSnapshot(for id: UUID) -> (String, String) {
        if !fm.fileExists(atPath: originalBackup.path) {
            try? fm.copyItem(at: storeIndex, to: originalBackup)
        }
        guard let data = try? Data(contentsOf: storeIndex),
              let plistDict = try? PropertyListSerialization.propertyList(
                  from: data, options: [], format: nil) as? [String: Any] else {
            return ("", "Could not read Index.plist")
        }
        var plist: Any = plistDict
        var summary = "Unknown"
        visitChoices(in: plist) { provider, config, _ in
            if summary == "Unknown" { summary = describe(provider: provider, config: config) }
        }
        rewriteImageURLs(in: &plist, for: id)
        let outName = "\(id.uuidString)-Index.plist"
        if let out = try? PropertyListSerialization.data(
            fromPropertyList: plist, format: .binary, options: 0) {
            try? out.write(to: snapshotsDir.appending(path: outName))
        }
        return (outName, summary)
    }

    func applySnapshot(named fileName: String) -> Bool {
        guard !fileName.isEmpty else { return false }
        let src = snapshotsDir.appending(path: fileName)
        guard fm.fileExists(atPath: src.path) else { return false }
        let tmp = storeIndex.deletingLastPathComponent()
            .appending(path: "Index.plist.tmp-\(UUID().uuidString)")
        guard (try? fm.copyItem(at: src, to: tmp)) != nil else { return false }
        try? fm.removeItem(at: storeIndex)
        guard (try? fm.moveItem(at: tmp, to: storeIndex)) != nil else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["WallpaperAgent"]
        try? p.run()
        return true
    }

    func previewURL(for look: SavedLook) -> URL? {
        guard !look.indexFileName.isEmpty,
              let data = try? Data(contentsOf: snapshotsDir.appending(path: look.indexFileName)),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data, options: [], format: nil) as? [String: Any] else { return nil }
        // The wallpaper that actually applies is the single most recently
        // set Desktop entry (Displays/<uuid>/Desktop or Spaces/<space>/...).
        // Idle entries (e.g. the aerials lake) and stale entries (the
        // DefaultDesktop.heic placeholder) must never be used. If that
        // latest Desktop entry has no file (e.g. the built-in Sequoia
        // extension), return nil — the caller shows a neutral placeholder.
        struct Candidate { let url: URL?; let lastSet: Date; let isDisplay: Bool }
        var best: Candidate?
        func scan(_ obj: Any, path: [String]) {
            guard let dict = obj as? [String: Any] else { return }
            if let content = dict["Content"] as? [String: Any],
               let choices = content["Choices"] as? [[String: Any]],
               let choice = choices.first,
               let provider = choice["Provider"] as? String,
               let raw = choice["Configuration"] as? Data,
               let config = try? PropertyListSerialization.propertyList(
                   from: raw, options: [], format: nil) as? [String: Any] {
                var url: URL?
                if let rel = (config["url"] as? [String: Any])?["relative"] as? String {
                    url = URL(string: rel)
                } else if let abs = (config["url"] as? [String: Any])?["absolute"] as? String {
                    url = URL(string: abs)
                }
                let resolved = previewURL(provider: provider, config: config, fallback: url)
                let lastSet = dict["LastSet"] as? Date ?? .distantPast
                if path.last == "Desktop" {
                    let isDisplay = path.first == "Displays"
                    if best == nil || lastSet > best!.lastSet
                        || (lastSet == best!.lastSet && isDisplay && !best!.isDisplay) {
                        best = Candidate(url: resolved, lastSet: lastSet, isDisplay: isDisplay)
                    }
                }
            }
            for (key, value) in dict { scan(value, path: path + [key]) }
        }
        scan(plist, path: [])
        return best?.url
    }

    // MARK: - CRUD / Load / Undo

    func saveCurrentLook(named name: String) {
        let id = UUID()
        let (file, summary) = captureSnapshot(for: id)
        guard !file.isEmpty else { statusMessage = "Save failed: Index.plist unreadable."; return }
        let (accent, highlight) = captureColors()
        let (theme, tint) = captureIconStyle()
        looks.insert(SavedLook(id: id, name: name, indexFileName: file,
                               wallpaperSummary: summary,
                               accentRaw: accent, highlightRaw: highlight,
                               iconThemeRaw: theme, iconTintRaw: tint), at: 0)
        selectedID = id
        persist()
        statusMessage = "Saved \(name) - \(summary)."
    }

    func rename(_ look: SavedLook, to name: String) {
        guard let i = looks.firstIndex(where: { $0.id == look.id }) else { return }
        looks[i].name = name; persist()
    }

    func delete(_ look: SavedLook) {
        if !look.indexFileName.isEmpty {
            try? fm.removeItem(at: snapshotsDir.appending(path: look.indexFileName))
        }
        looks.removeAll { $0.id == look.id }
        if selectedID == look.id { selectedID = looks.first?.id }
        persist()
    }

    func load(_ look: SavedLook) {
        let backupID = UUID()
        let (file, summary) = captureSnapshot(for: backupID)
        let (accent, highlight) = captureColors()
        let (theme, tint) = captureIconStyle()
        try? JSONEncoder().encode(SavedLook(id: backupID, name: "Previous look (auto-saved)",
                                            indexFileName: file, wallpaperSummary: summary,
                                            accentRaw: accent, highlightRaw: highlight,
                                            iconThemeRaw: theme, iconTintRaw: tint))
            .write(to: backupFile)
        hasBackup = true
        applyColors(accent: look.accentRaw, highlight: look.highlightRaw)
        applyIconStyle(theme: look.iconThemeRaw, tint: look.iconTintRaw)
        appliedID = look.id
        statusMessage = applySnapshot(named: look.indexFileName)
            ? "Loaded \(look.name). Previous look backed up - Undo is available."
            : "Load failed for \(look.name) (missing snapshot)."
    }

    func undo() {
        guard let data = try? Data(contentsOf: backupFile),
              let backup = try? JSONDecoder().decode(SavedLook.self, from: data) else {
            statusMessage = "Nothing to undo."; return
        }
        applyColors(accent: backup.accentRaw, highlight: backup.highlightRaw)
        applyIconStyle(theme: backup.iconThemeRaw, tint: backup.iconTintRaw)
        appliedID = nil
        statusMessage = applySnapshot(named: backup.indexFileName)
            ? "Undid - previous look restored." : "Undo failed (missing backup snapshot)."
    }

    // MARK: - Step 2: accent / highlight colors (NSGlobalDomain)

    /// Reads the two keys via `defaults read -g`. A missing key returns
    /// `nil` (macOS default) — distinguished from any present value.
    func captureColors() -> (accent: Int?, highlight: String?) {
        let accent: Int? = {
            guard let out = runDefaults(["read", "-g", "AppleAccentColor"]) else { return nil }
            return Int(out.trimmingCharacters(in: .whitespacesAndNewlines))
        }()
        let highlight: String? = runDefaults(["read", "-g", "AppleHighlightColor"])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
        return (accent, highlight)
    }

    /// `nil` → `defaults delete` (restore the macOS default); value →
    /// `defaults write`. Then `killall SystemUIServer` so the menu bar and
    /// newly launched apps pick it up. Already-running NSColor apps cache
    /// on first use and update on relaunch (verified on macOS 27.3.1).
    func applyColors(accent: Int?, highlight: String?) {
        if let accent {
            runDefaults(["write", "-g", "AppleAccentColor", "-int", "\(accent)"])
        } else {
            runDefaults(["delete", "-g", "AppleAccentColor"])
        }
        if let highlight {
            runDefaults(["write", "-g", "AppleHighlightColor", "-string", highlight])
        } else {
            runDefaults(["delete", "-g", "AppleHighlightColor"])
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["SystemUIServer"]
        try? p.run()
        // Verified on macOS 27.3.1: without these, already-running NSColor
        // apps cache the old values. AppleAquaColorVariantChanged flips
        // both accent + highlight; AppleColorPreferencesChangedNotification
        // flips highlight only. Post both.
        for name in ["AppleAquaColorVariantChanged",
                     "AppleColorPreferencesChangedNotification"] {
            DistributedNotificationCenter.default()
                .post(name: Notification.Name(name), object: nil)
        }
    }

    // MARK: - Step 3: icon & widget style + tint (NSGlobalDomain)
    // Verified by hand-diffing `defaults` on macOS 27.3.1:
    //   AppleIconAppearanceTheme: absent=Default, RegularDark=Dark,
    //     ClearLight/ClearDark/ClearAutomatic, TintedLight/TintedDark/
    //     TintedAutomatic (Clear/Tinted × Light/Dark/Auto).
    //   AppleIconAppearanceTintColor: absent=Automatic, else colour name
    //     ("Blue", "Orange", ...). Missing key = default → `defaults delete`.

    func captureIconStyle() -> (theme: String?, tint: String?) {
        func read(_ key: String) -> String? {
            runDefaults(["read", "-g", key])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .flatMap { $0.isEmpty ? nil : $0 }
        }
        return (read("AppleIconAppearanceTheme"), read("AppleIconAppearanceTintColor"))
    }

    func applyIconStyle(theme: String?, tint: String?) {
        if let theme {
            runDefaults(["write", "-g", "AppleIconAppearanceTheme", "-string", theme])
        } else {
            runDefaults(["delete", "-g", "AppleIconAppearanceTheme"])
        }
        if let tint {
            runDefaults(["write", "-g", "AppleIconAppearanceTintColor", "-string", tint])
        } else {
            runDefaults(["delete", "-g", "AppleIconAppearanceTintColor"])
        }
        for proc in ["Dock", "SystemUIServer"] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            p.arguments = [proc]
            try? p.run()
        }
        for name in ["AppleAquaColorVariantChanged",
                     "AppleColorPreferencesChangedNotification"] {
            DistributedNotificationCenter.default()
                .post(name: Notification.Name(name), object: nil)
        }
    }

    func iconLabel(for look: SavedLook) -> String {
        guard let raw = look.iconThemeRaw else { return "Default" }
        switch raw {
        case "RegularDark": return "Dark"
        case "ClearLight": return "Clear · Light"
        case "ClearDark": return "Clear · Dark"
        case "ClearAutomatic": return "Clear · Auto"
        case "TintedLight": return "Tinted · Light"
        case "TintedDark": return "Tinted · Dark"
        case "TintedAutomatic": return "Tinted · Auto"
        default: return raw
        }
    }
    func iconTintLabel(for look: SavedLook) -> String {
        look.iconTintRaw ?? "Automatic"
    }
    func iconTintSwatch(for look: SavedLook) -> NSColor {
        switch look.iconTintRaw {
        case "Blue": return NSColor(deviceRed: 0.000, green: 0.478, blue: 1.000, alpha: 1)
        case "Orange": return NSColor(deviceRed: 0.969, green: 0.510, blue: 0.106, alpha: 1)
        case "Green": return NSColor(deviceRed: 0.384, green: 0.729, blue: 0.275, alpha: 1)
        case "Yellow": return NSColor(deviceRed: 1.000, green: 0.776, blue: 0.000, alpha: 1)
        case "Pink": return NSColor(deviceRed: 0.969, green: 0.310, blue: 0.620, alpha: 1)
        case "Purple": return NSColor(deviceRed: 0.647, green: 0.314, blue: 0.655, alpha: 1)
        case "Red": return NSColor(deviceRed: 1.000, green: 0.322, blue: 0.341, alpha: 1)
        case "Graphite": return NSColor(deviceRed: 0.549, green: 0.549, blue: 0.549, alpha: 1)
        default: return NSColor(deviceRed: 0.000, green: 0.478, blue: 1.000, alpha: 1)
        }
    }

    private func runDefaults(_ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(),
                      encoding: .utf8)
    }

    // MARK: - Swatches

    static let accentNames: [Int: String] = [-1: "Graphite", 0: "Red", 1: "Orange",
        2: "Yellow", 3: "Green", 4: "Blue", 5: "Purple", 6: "Pink"]
    static let accentRGB: [Int: (CGFloat, CGFloat, CGFloat)] = [
        -1: (0.549, 0.549, 0.549), 0: (1.000, 0.322, 0.341), 1: (0.969, 0.510, 0.106),
        2: (1.000, 0.776, 0.000), 3: (0.384, 0.729, 0.275), 4: (0.000, 0.478, 1.000),
        5: (0.647, 0.314, 0.655), 6: (0.969, 0.310, 0.620)]

    func accentSwatch(for look: SavedLook) -> NSColor {
        if let raw = look.accentRaw, let rgb = Self.accentRGB[raw] {
            return NSColor(deviceRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        }
        return NSColor(deviceRed: 0.000, green: 0.478, blue: 1.000, alpha: 1) // default
    }
    func accentLabel(for look: SavedLook) -> String {
        if let raw = look.accentRaw, let name = Self.accentNames[raw] {
            return "\(name) (\(raw))"
        }
        return "Default (key absent)"
    }
    func highlightSwatch(for look: SavedLook) -> NSColor {
        if let raw = look.highlightRaw {
            let parts = raw.split(separator: " ").prefix(3).compactMap { Double($0).map { CGFloat($0) } }
            if parts.count == 3 {
                return NSColor(deviceRed: parts[0], green: parts[1], blue: parts[2], alpha: 1)
            }
        }
        return NSColor(deviceRed: 0.698039, green: 0.843137, blue: 1.000, alpha: 1) // default Blue
    }
    func highlightLabel(for look: SavedLook) -> String {
        guard let raw = look.highlightRaw, !raw.isEmpty else {
            return "Default (key absent)"
        }
        return raw
    }
    /// UI only: plain names, no numbers / RGB / "key absent" wording.
    func accentPlainName(for look: SavedLook) -> String {
        if let raw = look.accentRaw, let name = Self.accentNames[raw] { return name }
        return "Blue"
    }
    func highlightPlainName(for look: SavedLook) -> String {
        if let raw = look.highlightRaw, let last = raw.split(separator: " ").last {
            return String(last)
        }
        return "Blue"
    }

    private func persist() { try? JSONEncoder().encode(looks).write(to: looksFile) }



    // MARK: - Index.plist walking

    private func visitChoices(in obj: Any, visit: (String, [String: Any], URL?) -> Void) {
        if let dict = obj as? [String: Any] {
            if let content = dict["Content"] as? [String: Any],
               let choices = content["Choices"] as? [[String: Any]] {
                for choice in choices {
                    guard let provider = choice["Provider"] as? String,
                          let raw = choice["Configuration"] as? Data,
                          let config = try? PropertyListSerialization.propertyList(
                              from: raw, options: [], format: nil) as? [String: Any] else { continue }
                    var url: URL?
                    if let rel = (config["url"] as? [String: Any])?["relative"] as? String {
                        url = URL(string: rel)
                    }
                    visit(provider, config, url)
                }
            }
            for value in dict.values { visitChoices(in: value, visit: visit) }
        } else if let arr = obj as? [Any] {
            for item in arr { visitChoices(in: item, visit: visit) }
        }
    }


    private func rewriteImageURLs(in obj: inout Any, for id: UUID) {
        if var dict = obj as? [String: Any] {
            if var content = dict["Content"] as? [String: Any],
               var choices = content["Choices"] as? [[String: Any]] {
                for i in choices.indices {
                    guard let raw = choices[i]["Configuration"] as? Data,
                          var config = try? PropertyListSerialization.propertyList(
                              from: raw, options: [], format: nil) as? [String: Any],
                          config["type"] as? String == "imageFile",
                          let rel = (config["url"] as? [String: Any])?["relative"] as? String,
                          let srcURL = URL(string: rel) else { continue }
                    let path = srcURL.path
                    if path.hasPrefix("/System/") || path.hasPrefix("/Library/")
                        || path.hasPrefix(wallpapersDir.path) { continue }
                    let dest = wallpapersDir.appending(path: "\(id.uuidString)-\(srcURL.lastPathComponent)")
                    try? fm.removeItem(at: dest)
                    guard (try? fm.copyItem(at: srcURL, to: dest)) != nil else { continue }
                    config["url"] = ["relative": dest.absoluteString]
                    choices[i]["Configuration"] = try? PropertyListSerialization.data(
                        fromPropertyList: config, format: .binary, options: 0)
                }
                content["Choices"] = choices
                dict["Content"] = content
            }
            for (key, value) in dict {
                var copy = value
                rewriteImageURLs(in: &copy, for: id)
                dict[key] = copy
            }
            obj = dict
        } else if var arr = obj as? [Any] {
            for i in arr.indices {
                var item = arr[i]
                rewriteImageURLs(in: &item, for: id)
                arr[i] = item
            }
            obj = arr
        }
    }


    private func describe(provider: String, config: [String: Any]) -> String {
        if provider == "com.apple.wallpaper.choice.aerials",
           let asset = config["assetID"] as? String {
            return "Aerials (asset \(String(asset.prefix(8)))...)"
        }
        if let rel = (config["url"] as? [String: Any])?["relative"] as? String,
           let url = URL(string: rel) {
            return (url.path.hasPrefix("/System/") || url.path.hasPrefix("/Library/"))
                ? "Built-in wallpaper: \(url.lastPathComponent)"
                : "Image file: \(url.lastPathComponent)"
        }
        return provider
    }

    private func previewURL(provider: String, config: [String: Any], fallback: URL?) -> URL? {
        if provider == "com.apple.wallpaper.choice.aerials",
           let asset = config["assetID"] as? String {
            let thumb = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                .appending(path: "com.apple.wallpaper/aerials/thumbnails/\(asset).png")
            return fm.fileExists(atPath: thumb.path) ? thumb : nil
        }
        // imageFile / built-in: only a file that actually exists. If the
        // thumbnail is gone, return nil (placeholder) — never another image.
        guard let fallback, fm.fileExists(atPath: fallback.path) else { return nil }
        return fallback
    }
}
