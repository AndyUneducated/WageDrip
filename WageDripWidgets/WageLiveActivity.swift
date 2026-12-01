#if os(iOS)
import ActivityKit
import SwiftUI
import WidgetKit
import WageDripCore

/// Lock Screen card, Dynamic Island, watch Smart Stack and CarPlay. Every layout shows today's
/// amount only, with the "as of" time and the countdown as secondary text. No progress bar.
struct WageLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WageActivityAttributes.self) { context in
            LiveContent(state: context.state, isStale: context.isStale)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    LiveCard(state: context.state, isStale: context.isStale, onDark: true)
                        .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: "drop.fill")
            } compactTrailing: {
                Text(verbatim: context.state.todayText)
                    .font(.system(.footnote, design: .monospaced, weight: .medium))
                    .minimumScaleFactor(0.7)
            } minimal: {
                Image(systemName: "drop.fill")
            }
        }
        // iPhone Live Activities always show on a paired Apple Watch; Apple offers no opt-out, and
        // an empty list here was tested and does not hide it. So give the watch a layout of its own.
        .supplementalActivityFamilies([.small])
    }
}

/// Chooses the layout for where the Live Activity is being shown.
private struct LiveContent: View {
    @Environment(\.activityFamily) private var family
    let state: LiveState
    let isStale: Bool

    var body: some View {
        switch family {
        case .small:
            WatchCard(state: state, isStale: isStale)
        default:
            LiveCard(state: state, isStale: isStale)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .activityBackgroundTint(ReceiptTheme.paper)
                .activitySystemActionForegroundColor(ReceiptTheme.ink)
        }
    }
}

/// Apple Watch Smart Stack (and CarPlay): a drop, today's amount, and the countdown or the
/// time the amount was last refreshed. The watch draws its own dark background.
private struct WatchCard: View {
    let state: LiveState
    let isStale: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "drop.fill")
                .font(.title3)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: state.todayText)
                    .font(.system(.title3, design: .monospaced, weight: .medium))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .opacity(isStale ? 0.6 : 1)
                if let end = state.countdownEnd, end > state.asOf {
                    HStack(spacing: 4) {
                        Text("距下班")
                            .lineLimit(1)
                            .fixedSize()
                        Text(timerInterval: state.asOf...end, countsDown: true)
                            .monospacedDigit()
                    }
                    .font(.system(.caption2, design: .monospaced))
                    .minimumScaleFactor(0.7)
                    .opacity(0.7)
                } else {
                    HStack(spacing: 4) {
                        Text(state.isFinal ? LocalizedStringKey("今日已结清") : LocalizedStringKey("截至"))
                        if !state.isFinal {
                            Text(state.asOf, style: .time)
                        }
                    }
                    .font(.system(.caption2, design: .monospaced))
                    .opacity(0.7)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 4)
    }
}

private struct LiveCard: View {
    let state: LiveState
    let isStale: Bool
    /// The Dynamic Island is always black, so it cannot use the paper palette.
    var onDark = false

    private var ink: Color { onDark ? .white : ReceiptTheme.ink }
    private var secondary: Color { onDark ? .white.opacity(0.65) : ReceiptTheme.inkSecondary }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.isFinal ? LocalizedStringKey("今日已结清") : Period.today.headlineLabel)
                Spacer()
                HStack(spacing: 4) {
                    Text("截至")
                    Text(state.asOf, style: .time)
                }
            }
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(secondary)

            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: state.todayText)
                    .font(.system(size: 34, weight: .medium, design: .monospaced))
                    .foregroundStyle(isStale ? secondary : ink)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let end = state.countdownEnd, end > state.asOf {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("距下班")
                        Text(timerInterval: state.asOf...end, countsDown: true)
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80, alignment: .trailing)
                    }
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(secondary)
                }
            }
        }
    }
}
#endif
