#if os(macOS)
import AppKit

/// Keeps the app out of the Dock while it lives only in the menu bar, and puts it back for as
/// long as one of its windows (the receipt or Settings) is open.
///
/// The app launches as an agent (`LSUIElement` in Info.plist), so no icon flashes in the Dock on
/// the way up. While a window is open the app is a regular one, with its Dock icon, its menus and
/// a place in the ⌘Tab switcher.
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
        center.addObserver(self, selector: #selector(windowsChanged),
                           name: NSApplication.didUnhideNotification, object: nil)
    }

    /// Launching the app again while it is running: with no Dock icon to click, that is how
    /// someone looks for the window, so open it.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !Self.hasAppWindow(in: sender, except: nil) else { return true }
        NotificationCenter.default.post(name: Self.openMainWindow, object: nil)
        return false
    }

    /// Posted to ask for the main window. Only a view can open a SwiftUI window, so the menu
    /// bar label, which is always alive, listens for this.
    static let openMainWindow = Notification.Name("WageDripOpenMainWindow")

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

    /// The menu bar item and its drop-down receipt are windows too, but untitled ones.
    private static func isAppWindow(_ window: NSWindow) -> Bool {
        !(window is NSPanel) && window.styleMask.contains(.titled)
    }
}
#endif
