#if os(macOS)
import AppKit
import SwiftUI

/// Keeps the app out of the Dock while it lives only in the menu bar, and puts it back for as
/// long as one of its windows (the receipt or Settings) is open.
///
/// The app launches as an agent (`LSUIElement` in Info.plist), so no icon flashes in the Dock on
/// the way up. While a window is open the app is a regular one, with its Dock icon, its menus and
/// a place in the ⌘Tab switcher.
@MainActor
final class DockIconController: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NotificationCenter.default
        // Occlusion changes cover a window that is shown without becoming key, which is what
        // happens to the onboarding window when the app launches as an agent.
        let appeared = [NSWindow.didBecomeKeyNotification,
                        NSWindow.didBecomeMainNotification,
                        NSWindow.didChangeOcclusionStateNotification]
        for name in appeared {
            center.addObserver(self, selector: #selector(windowsChanged), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: nil)
        center.addObserver(self, selector: #selector(appDidUnhide),
                           name: NSApplication.didUnhideNotification, object: nil)
        // The onboarding window may already be up, shown before these observers existed.
        sync(closing: nil)
        DispatchQueue.main.async { self.sync(closing: nil) }
    }

    /// Launching the app again while it is running, or clicking its Dock icon. With no Dock icon
    /// most of the time, launching it again is how someone looks for the window, so show it.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // With a window on screen or in the Dock, AppKit's own handling is right.
        guard !Self.hasAppWindow(in: sender, except: nil) else { return true }
        NotificationCenter.default.post(name: Self.showMainWindowRequest, object: nil)
        return false
    }

    /// Posted to ask for the main window. Only a view can open a SwiftUI window, so the menu
    /// bar label, which is always alive, listens for this and calls `showMainWindow`.
    static let showMainWindowRequest = Notification.Name("WageDripShowMainWindow")

    /// Brings the main window forward, wherever it is (behind other apps, minimized, or hidden
    /// with the app), and calls `open` only if there is none: `openWindow` on a window group
    /// would add a second receipt next to the first.
    static func showMainWindow(orOpen open: @escaping @MainActor () -> Void) {
        let app = NSApplication.shared
        guard app.isHidden else {
            presentMainWindow(orOpen: open)
            return
        }
        // Windows hidden with the app only count as open again once it has been unhidden.
        pendingOpen = open
        app.unhide(nil)
    }

    private static var pendingOpen: (@MainActor () -> Void)?

    private static func presentMainWindow(orOpen open: @MainActor () -> Void) {
        let app = NSApplication.shared
        if let window = app.windows.first(where: { isMainWindow($0) && ($0.isVisible || $0.isMiniaturized) }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            open()
        }
        app.activate(ignoringOtherApps: true)
    }

    @objc private func appDidUnhide(_ notification: Notification) {
        sync(closing: nil)
        if let open = Self.pendingOpen {
            Self.pendingOpen = nil
            Self.presentMainWindow(orOpen: open)
        }
    }

    @objc private func windowsChanged(_ notification: Notification) {
        sync(closing: nil)
    }

    @objc private func windowWillClose(_ notification: Notification) {
        // The window still counts as visible while this is being delivered.
        sync(closing: notification.object as? NSWindow)
    }

    private func sync(closing: NSWindow?) {
        let app = NSApplication.shared
        // A hidden app reports no visible windows; dropping out of the Dock then would leave
        // the user with no way to bring them back.
        guard !app.isHidden else { return }
        let hasWindow = Self.hasAppWindow(in: app, except: closing)
        let policy: NSApplication.ActivationPolicy = hasWindow ? .regular : .accessory
        guard app.activationPolicy() != policy else { return }
        app.setActivationPolicy(policy)
        if hasWindow {
            // Becoming a regular app does not bring it forward; the menus should follow.
            app.activate(ignoringOtherApps: true)
        }
    }

    private static func hasAppWindow(in app: NSApplication, except closing: NSWindow?) -> Bool {
        app.windows.contains { window in
            window !== closing && isAppWindow(window) && (window.isVisible || window.isMiniaturized)
        }
    }

    /// The receipt windows, as reported by `MainWindowMarker`. Held weakly; a closed window may
    /// linger here, which is why callers also check that it is on screen or minimized.
    private static let mainWindows = NSHashTable<NSWindow>.weakObjects()

    static func registerMainWindow(_ window: NSWindow) {
        mainWindows.add(window)
    }

    private static func isMainWindow(_ window: NSWindow) -> Bool {
        mainWindows.contains(window)
    }

    /// The menu bar item and its drop-down receipt are windows too, but untitled ones.
    private static func isAppWindow(_ window: NSWindow) -> Bool {
        !(window is NSPanel) && window.styleMask.contains(.titled)
    }
}
/// Placed behind the receipt so `DockIconController` knows which window is the main one and
/// can bring it forward instead of opening a second.
struct MainWindowMarker: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { MarkerView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class MarkerView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { DockIconController.registerMainWindow(window) }
        }
    }
}
#endif
