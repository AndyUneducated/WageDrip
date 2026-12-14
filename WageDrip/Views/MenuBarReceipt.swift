#if os(macOS)
import AppKit
import SwiftUI
import WageDripCore

/// Drives the menu bar title. A menu bar label is rendered as a static snapshot, so a
/// self-updating view inside it never refreshes; the title has to change as observed state.
@Observable @MainActor
final class MenuBarTicker {
    /// Plain text of the title, for accessibility.
    private(set) var title = ""
    /// The title drawn as an image: menu bar text cannot mix sizes, an image can.
    private(set) var image: NSImage?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private weak var store: SettingsStore?
    /// The menu bar item runs for weeks without a window ever becoming active, so the daily
    /// exchange rate, holiday data and the week of scheduled milestone alerts are renewed from
    /// here as well. The first tick does it too: launching the app opens no window that would.
    @ObservationIgnored private var lastUpkeep = Date.distantPast
    private static let upkeepInterval: TimeInterval = 3600

    func start(store: SettingsStore) {
        self.store = store
        tick()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard let store else { return }
        if Date().timeIntervalSince(lastUpkeep) >= Self.upkeepInterval {
            lastUpkeep = Date()
            Task { await store.appBecameActive() }
        }
        let amount = store.converter.display(store.engine.snapshot(at: Date()).today)
        // Two decimals: finer digits would make the title jitter and crowd the menu bar.
        let digits = min(store.settings.fractionDigits, 2)
        let text = MoneyFormatter.string(amount, currency: store.settings.displayCurrency, fractionDigits: digits)
        guard text != title || image == nil else { return }
        title = text
        image = Self.render(MoneyFormatter.parts(amount, fractionDigits: digits))
    }

    /// Large integer, small decimals on the same baseline, like the receipt's headline. Drawn as
    /// a template image so the menu bar tints it for light and dark.
    private static func render(_ parts: (integer: String, fraction: String)) -> NSImage? {
        var text = Text(verbatim: parts.integer).font(.system(size: 15))
        if !parts.fraction.isEmpty {
            text = text + Text(verbatim: "." + parts.fraction).font(.system(size: 11))
        }
        // The drop goes into the same image: the menu bar label shows only one image.
        let content = HStack(alignment: .center, spacing: 4) {
            Image(systemName: "drop.fill").font(.system(size: 13))
            text.monospacedDigit()
        }
        .foregroundStyle(.black)
        .fixedSize()
        let renderer = ImageRenderer(content: content)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage
        image?.isTemplate = true
        return image
    }
}

/// Menu bar title: a drop and today's amount, ticking every second. No currency symbol, to match
/// the receipt's headline; the mini receipt below names the currency.
struct MenuBarLabel: View {
    let ticker: MenuBarTicker
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        title
            .onReceive(NotificationCenter.default.publisher(for: DockIconController.showMainWindowRequest)) { _ in
                DockIconController.showMainWindow { openWindow(id: "main") }
            }
    }

    @ViewBuilder private var title: some View {
        if let image = ticker.image {
            Image(nsImage: image)
                .accessibilityLabel(Text(verbatim: ticker.title))
        } else {
            HStack(spacing: 4) {
                Image(systemName: "drop.fill")
                Text(verbatim: ticker.title)
                    .monospacedDigit()
            }
        }
    }
}

/// The mini receipt that drops down from the menu bar.
struct MenuBarReceipt: View {
    @Environment(SettingsStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
                ReceiptContent(model: store.receipt(at: context.date), date: context.date,
                               settings: store.settings, compact: true)
            }
            DashedDivider()
            HStack {
                Button("打开窝囊费") {
                    DockIconController.showMainWindow { openWindow(id: "main") }
                }
                Spacer()
                Button("退出") { NSApplication.shared.terminate(nil) }
            }
            .buttonStyle(.link)
            .font(ReceiptTheme.font(.footnote))
        }
        .padding(16)
        .frame(width: 320)
        .background(ReceiptTheme.paper)
    }
}
#endif
