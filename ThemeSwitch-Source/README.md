# ThemeSwitch

Save and reload macOS looks: wallpaper, accent color, highlight color, and
icon style/tint. Save the current appearance as a named look, then re-apply
it later from a card grid or the menu-bar icon.

## Requirements

- macOS 26 or later (developed for macOS 27)
- Swift 6.2 / SwiftPM (to build from source)

## Install (prebuilt)

1. Unzip `ThemeSwitch.zip` and move `ThemeSwitch.app` to `/Applications`
   (or anywhere you like).
2. The app is **not notarized**. The first time you open it, macOS may say
   it is damaged or from an unidentified developer. Go to
   **System Settings → Privacy & Security → Open Anyway**, then launch it
   again.

## Build from source

```sh
cd ThemeSwitch-Source
./build_app.sh        # builds a release app with SwiftPM
open ThemeSwitch.app
```

Or build manually:

```sh
swift build -c release
```

## Use

- The app lives in the menu bar (sun icon) and stays running when its window
  is closed. Left-click the icon to open the looks menu (or **Open
  ThemeSwitch**); right-click it for **Quit ThemeSwitch**.
- **Save current look** captures the current wallpaper, accent color,
  highlight color, and icon style/tint. Name it, then load it later.
- Loading a look first auto-saves the current appearance as a backup, so
  **Undo** restores it.
- Saved looks live in `~/Library/Application Support/ThemeSwitch/` (wallpaper
  copies included) and are not part of this package.

## Tests

```sh
swift test
```

**Warning:** tests change real appearance settings (accent, highlight, icon
style/tint) and restore them afterwards; they are not safe to run while you
are relying on those settings.

## Limitations

- Tested only on **macOS 27.3.1 with a single display**.
- Wallpaper previews come from the system wallpaper index; built-in
  dynamic/aerial wallpapers may show a neutral placeholder.
- Accent/highlight/icon settings are read from and written to the system
  defaults database; behavior on other macOS versions may differ.
