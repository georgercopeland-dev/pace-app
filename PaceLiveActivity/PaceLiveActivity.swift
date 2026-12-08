import ActivityKit
import SwiftUI
import WidgetKit

@main
struct PaceWidgets: WidgetBundle {
    var body: some Widget {
        PaceLiveActivity()
    }
}

/// The live run card. iOS 18 mirrors it to the Apple Watch Smart Stack (watchOS 11+),
/// where the `.small` family below is shown, tinted green or red.
struct PaceLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PaceActivityAttributes.self) { context in
            PaceActivityView(context: context)
                .activityBackgroundTint(zoneColor(context.state).opacity(0.35))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(zoneLabel(context.state))
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(zoneColor(context.state))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(Fmt.km(context.state.distanceM)) km")
                        .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(Fmt.pace(context.state.paceSecPerKm))
                        .font(.system(size: 40, weight: .heavy, design: .rounded).monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(banked(context.state.bankedSec))
                        .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(context.state.bankedSec >= 0 ? Theme.neonGreen : Theme.signalRed)
                }
            } compactLeading: {
                Circle().fill(zoneColor(context.state)).frame(width: 12, height: 12)
            } compactTrailing: {
                Text(Fmt.pace(context.state.paceSecPerKm))
                    .font(.system(size: 14, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(zoneColor(context.state))
            } minimal: {
                Circle().fill(zoneColor(context.state)).frame(width: 12, height: 12)
            }
            .keylineTint(zoneColor(context.state))
        }
        .supplementalActivityFamilies([.small])
    }
}

struct PaceActivityView: View {
    let context: ActivityViewContext<PaceActivityAttributes>
    @Environment(\.activityFamily) private var family
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        switch family {
        case .small:
            watchView
        case .medium:
            lockScreenView
        @unknown default:
            lockScreenView
        }
    }

    /// Apple Watch Smart Stack: colour, pace, ahead/behind. Nothing else.
    private var watchView: some View {
        let s = context.state
        return VStack(alignment: .leading, spacing: 2) {
            Text(zoneLabel(s))
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(dimmed ? .white.opacity(0.7) : zoneColor(s))
            Text(Fmt.pace(s.paceSecPerKm))
                .font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
            HStack {
                Text(banked(s.bankedSec))
                Spacer()
                Text("\(Fmt.km(s.distanceM)) km")
            }
            .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.horizontal, 4)
    }

    private var lockScreenView: some View {
        let s = context.state
        return HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(zoneLabel(s))
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(zoneColor(s))
                Text(Fmt.pace(s.paceSecPerKm))
                    .font(.system(size: 44, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                Text("target \(Fmt.pace(context.attributes.targetSecPerKm)) /km")
                    .font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text(banked(s.bankedSec))
                    .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(s.bankedSec >= 0 ? Theme.neonGreen : Theme.signalRed)
                Text("\(Fmt.km(s.distanceM)) km")
                    .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                Text(Fmt.duration(s.movingSec))
                    .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(16)
    }
}

private func zoneColor(_ s: PaceActivityAttributes.ContentState) -> Color {
    if s.isPaused { return Theme.secondaryText }
    switch s.zone {
    case .onPace: return Theme.neonGreen
    case .offPace: return Theme.signalRed
    case .calibrating: return Theme.secondaryText
    }
}

private func zoneLabel(_ s: PaceActivityAttributes.ContentState) -> String {
    if s.isPaused { return "PAUSED" }
    switch s.zone {
    case .onPace: return "ON PACE"
    case .offPace: return "OFF PACE"
    case .calibrating: return "FINDING PACE"
    }
}

private func banked(_ seconds: Double) -> String {
    seconds >= 0 ? "+\(Fmt.duration(seconds)) ahead" : "−\(Fmt.duration(-seconds)) behind"
}
