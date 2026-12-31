import SwiftUI
import AppKit

@main
struct ThemeSwitchApp: App {
    @StateObject private var store = LookStore()
    @NSApplicationDelegateAdaptor(StatusItemDelegate.self) private var delegate

    var body: some Scene {
        Window("ThemeSwitch", id: "main") {
            ContentView().environmentObject(store)
        }
        .defaultSize(width: 1080, height: 640)
    }
}

@MainActor
final class StatusItemDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var store: LookStore!
    private var lookItems: [UUID: NSMenuItem] = [:]

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Shared via the App's StateObject through a static holder set in init.
        store = ThemeSwitchApp.sharedStore
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: "ThemeSwitch")
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.target = self
        button.action = #selector(statusClicked)
    }

    @objc private func statusClicked() {
        let isRight = NSApp.currentEvent?.type == .rightMouseUp
        statusItem.menu = isRight ? quitMenu : looksMenu
        if let button = statusItem.button { button.performClick(nil) }
        statusItem.menu = nil
    }

    private var quitMenu: NSMenu {
        let menu = NSMenu()
        let quit = NSMenuItem(title: "Quit ThemeSwitch",
                              action: #selector(NSApplication.terminate(_:)),
                              keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        return menu
    }

    private var looksMenu: NSMenu {
        let menu = NSMenu()
        lookItems = [:]
        let open = NSMenuItem(title: "Open ThemeSwitch",
                              action: #selector(openMainWindow), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        if store.looks.isEmpty {
            menu.addItem(withTitle: "No looks saved", action: nil, keyEquivalent: "")
        }
        for look in store.looks {
            let item = NSMenuItem(title: look.name, action: #selector(loadLook(_:)), keyEquivalent: "")
            item.target = self
            if let url = store.previewURL(for: look),
               let image = NSImage(contentsOf: url) {
                image.size = NSSize(width: 24, height: 24)
                item.image = image
            }
            item.state = (store.appliedID == look.id) ? .on : .off
            lookItems[look.id] = item
            menu.addItem(item)
        }
        if store.hasBackup {
            menu.addItem(.separator())
            let undo = NSMenuItem(title: "Undo Last Change", action: #selector(undo), keyEquivalent: "")
            undo.target = self
            menu.addItem(undo)
        }
        return menu
    }

    @objc private func loadLook(_ sender: NSMenuItem) {
        guard let id = lookItems.first(where: { $0.value === sender })?.key,
              let look = store.looks.first(where: { $0.id == id }) else { return }
        store.load(look)
    }
    @objc private func undo() { store.undo() }
    @objc private func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.title == "ThemeSwitch" }) {
            window.makeKeyAndOrderFront(nil)
        }
    }
}

extension ThemeSwitchApp {
    static var sharedStore: LookStore {
        // Set by the App body on first evaluation; delegate reads it after launch.
        if let existing = _sharedStore { return existing }
        let created = LookStore()
        _sharedStore = created
        return created
    }
    private static var _sharedStore: LookStore?
}
