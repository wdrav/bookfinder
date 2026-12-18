#if canImport(SwiftUI)
import SwiftUI
import AppKit

@main
struct BookFinderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    // No regular windows; everything lives in the menu bar icon.
    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // menu bar only, no Dock icon

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.isVisible = true
        if let button = item.button {
            if let image = NSImage(systemSymbolName: "book.fill", accessibilityDescription: "Book Finder") {
                image.isTemplate = true
                button.image = image
            } else {
                button.title = "Books"
            }
            button.target = self
            button.action = #selector(showWindowAction)
        }
        statusItem = item

        // Show a window the first time so it's obvious the app started,
        // even if the menu bar is too crowded to show the icon.
        showWindow()
    }

    @objc private func showWindowAction() {
        showWindow()
    }

    // Opening the app again (from Applications, Spotlight, or Terminal) brings up the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return false
    }

    func showWindow() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: ContentView()))
            w.title = "Book Finder"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            // Follow the user to whatever desktop they're on instead of
            // switching back to the one where the window was first opened.
            w.collectionBehavior.insert(.moveToActiveSpace)
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
#endif
