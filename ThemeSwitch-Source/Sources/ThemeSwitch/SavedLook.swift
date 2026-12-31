import Foundation

/// One saved look. Step 1: wallpaper via a whole-file snapshot of
/// ~/Library/Application Support/com.apple.wallpaper/Store/Index.plist.
/// Provider-agnostic (built-in, aerials, own photos), so desktopImageURL
/// (which returns DefaultDesktop.heic for aerials) is never used to capture.
struct SavedLook: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var indexFileName: String
    var wallpaperSummary: String
    /// Step 2: raw `AppleAccentColor` int (-1 Graphite … 6 Pink).
    /// `nil` = key absent in NSGlobalDomain → restore by deleting the key
    /// (macOS default), never by writing a value.
    var accentRaw: Int?
    /// Step 2: raw `AppleHighlightColor` string "r g b Name".
    /// `nil` = key absent → restore by deleting the key.
    var highlightRaw: String?
    /// Step 3: raw `AppleIconAppearanceTheme` (e.g. "TintedDark", "ClearLight").
    /// `nil` = key absent → Default style.
    var iconThemeRaw: String?
    /// Step 3: raw `AppleIconAppearanceTintColor` (e.g. "Blue", "Orange").
    /// `nil` = key absent → Automatic.
    var iconTintRaw: String?
    var capturedAt: Date

    init(id: UUID = UUID(), name: String, indexFileName: String,
         wallpaperSummary: String, accentRaw: Int? = nil,
         highlightRaw: String? = nil, iconThemeRaw: String? = nil,
         iconTintRaw: String? = nil, capturedAt: Date = .now) {
        self.id = id; self.name = name
        self.indexFileName = indexFileName
        self.wallpaperSummary = wallpaperSummary
        self.accentRaw = accentRaw
        self.highlightRaw = highlightRaw
        self.iconThemeRaw = iconThemeRaw
        self.iconTintRaw = iconTintRaw
        self.capturedAt = capturedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        let newName = try c.decodeIfPresent(String.self, forKey: .indexFileName)
        let legacyName = try c.decodeIfPresent(String.self, forKey: .legacyWallpaperFileName)
        indexFileName = newName ?? legacyName ?? ""
        wallpaperSummary = try c.decodeIfPresent(String.self, forKey: .wallpaperSummary)
            ?? "Legacy look (no Index snapshot)"
        // Pre-Step-2 looks have no color keys → nil = "key absent / default".
        accentRaw = try c.decodeIfPresent(Int.self, forKey: .accentRaw)
        highlightRaw = try c.decodeIfPresent(String.self, forKey: .highlightRaw)
        iconThemeRaw = try c.decodeIfPresent(String.self, forKey: .iconThemeRaw)
        iconTintRaw = try c.decodeIfPresent(String.self, forKey: .iconTintRaw)
        capturedAt = try c.decodeIfPresent(Date.self, forKey: .capturedAt) ?? .now
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(indexFileName, forKey: .indexFileName)
        try c.encode(wallpaperSummary, forKey: .wallpaperSummary)
        try c.encodeIfPresent(accentRaw, forKey: .accentRaw)
        try c.encodeIfPresent(highlightRaw, forKey: .highlightRaw)
        try c.encodeIfPresent(iconThemeRaw, forKey: .iconThemeRaw)
        try c.encodeIfPresent(iconTintRaw, forKey: .iconTintRaw)
        try c.encode(capturedAt, forKey: .capturedAt)
    }
    enum CodingKeys: String, CodingKey {
        case id, name, indexFileName, wallpaperSummary, accentRaw, highlightRaw,
             iconThemeRaw, iconTintRaw, capturedAt
        case legacyWallpaperFileName = "wallpaperFileName"
    }
}
