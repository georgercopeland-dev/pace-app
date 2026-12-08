import SwiftData
import SwiftUI

/// Full-screen run display: the whole screen breathes green when on pace and red when off.
struct LiveRunView: View {
    @EnvironmentObject private var session: RunSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var breathe = false
    @State private var savedRun: RunRecord?

    private var s: PaceSnapshot { session.snapshot }

    private var zoneColor: Color {
        switch s.zone {
        case .onPace: return Theme.neonGreen
        case .offPace: return Theme.signalRed
        case .calibrating: return Theme.secondaryText
        }
    }

    private var paused: Bool { session.phase == .paused || s.isAutoPaused }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(colors: [zoneColor.opacity(paused ? 0.15 : (breathe ? 0.65 : 0.45)), .black],
                           center: .center, startRadius: 20, endRadius: 520)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.8), value: s.zone)

            if session.phase == .finished {
                summary
            } else {
                running
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { breathe = true }
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .statusBarHidden()
    }

    private var running: some View {
        VStack(spacing: 18) {
            Text(paused ? "PAUSED" : zoneLabel)
                .font(Theme.label(16)).tracking(3)
                .foregroundStyle(paused ? Theme.secondaryText : zoneColor)
                .padding(.top, 24)

            Spacer()

            Text(Fmt.pace(s.currentPaceSecPerKm))
                .font(Theme.number(120))
                .foregroundStyle(.white)
                .shadow(color: zoneColor.opacity(0.9), radius: 24)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text("TARGET \(Fmt.pace(session.target.targetPaceSecPerKm)) /km")
                .font(Theme.label(13)).foregroundStyle(Theme.gold)

            bankedBar

            if s.zone == .offPace, let current = s.currentPaceSecPerKm {
                let faster = current - (session.target.targetPaceSecPerKm + session.target.paceToleranceSec)
                Text("SPEED UP \(Int(max(1, faster.rounded()))) s/km")
                    .font(Theme.number(22)).foregroundStyle(Theme.signalRed)
            } else if let required = s.requiredPaceSecPerKm, s.bankedSec < 0 {
                Text("NEED \(Fmt.pace(required)) /km TO FINISH ON TIME")
                    .font(Theme.label(13)).foregroundStyle(Theme.amber)
            }

            Spacer()

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                tile("Distance", Fmt.km(s.distanceM), "km")
                tile("Time", Fmt.duration(s.movingSec), nil)
                tile("Average", Fmt.pace(s.averagePaceSecPerKm), "/km")
                tile("Split \(s.splitsSec.count + 1)", Fmt.duration(s.currentSplitSec), nil)
                tile("Finish est.", s.estimatedFinishSec.map(Fmt.duration) ?? "--", nil)
                tile("Climb", Fmt.number(s.elevationGainM), "m")
            }
            .padding(.horizontal, 20)

            HStack(spacing: 16) {
                if session.phase == .paused {
                    controlButton("Resume", Theme.gold) { session.resume() }
                    controlButton("Finish", Theme.signalRed) { savedRun = session.finish(context: context) }
                } else {
                    Text("Hold to pause")
                        .font(Theme.label(15))
                        .frame(maxWidth: .infinity).padding(.vertical, 18)
                        .foregroundStyle(Theme.gold)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .overlay(Capsule().stroke(Theme.gold, lineWidth: 1.5))
                        .onLongPressGesture(minimumDuration: 0.8) { session.pause() }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            if let problem = session.locationProblem {
                Text(problem).font(.footnote).foregroundStyle(Theme.signalRed).padding(.horizontal)
            }
        }
    }

    private var zoneLabel: String {
        switch s.zone {
        case .onPace: return "ON PACE"
        case .offPace: return "OFF PACE"
        case .calibrating: return "FINDING GPS PACE"
        }
    }

    /// Seconds ahead of (green, right) or behind (red, left) the target.
    private var bankedBar: some View {
        let clamped = max(-60, min(60, s.bankedSec))
        return VStack(spacing: 6) {
            GeometryReader { geo in
                let mid = geo.size.width / 2
                let w = abs(clamped) / 60 * mid
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Rectangle()
                        .fill(clamped >= 0 ? Theme.neonGreen : Theme.signalRed)
                        .frame(width: w)
                        .offset(x: clamped >= 0 ? mid : mid - w)
                    Rectangle().fill(.white).frame(width: 2).offset(x: mid - 1)
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
            Text(s.bankedSec >= 0 ? "\(Fmt.duration(s.bankedSec)) AHEAD" : "\(Fmt.duration(-s.bankedSec)) BEHIND")
                .font(Theme.number(18, weight: .bold))
                .foregroundStyle(s.bankedSec >= 0 ? Theme.neonGreen : Theme.signalRed)
        }
        .padding(.horizontal, 40)
    }

    private var summary: some View {
        VStack(spacing: 20) {
            Text("RUN COMPLETE").font(Theme.label(16)).tracking(3).foregroundStyle(Theme.gold)
            Text("\(Fmt.km(s.distanceM)) km").font(Theme.number(64))
            HStack {
                StatTile(title: "Time", value: Fmt.duration(s.movingSec))
                StatTile(title: "Average", value: Fmt.pace(s.averagePaceSecPerKm), unit: "/km")
                StatTile(title: "Climb", value: Fmt.number(s.elevationGainM), unit: "m")
            }
            .padding(.horizontal, 24)
            if !s.splitsSec.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(s.splitsSec.enumerated()), id: \.offset) { index, split in
                        HStack {
                            Text("KM \(index + 1)").font(Theme.label(13)).foregroundStyle(Theme.secondaryText)
                            Spacer()
                            Text(Fmt.pace(split)).font(Theme.number(17, weight: .bold))
                                .foregroundStyle(split <= session.target.targetPaceSecPerKm + session.target.paceToleranceSec ? Theme.neonGreen : Theme.signalRed)
                        }
                    }
                }
                .padding(.horizontal, 40)
            }
            Text(savedRun == nil ? "Runs under 100 m are not saved." : "Saved to Progress. Route saved as GPX in Files › Pace › Routes.")
                .font(.footnote).foregroundStyle(Theme.secondaryText)
            controlButton("Done", Theme.text) {
                session.reset()
                dismiss()
            }
            .padding(.horizontal, 40)
        }
    }

    private func tile(_ title: String, _ value: String, _ unit: String?) -> some View {
        VStack(spacing: 2) {
            Text(title.uppercased()).font(Theme.label(11)).tracking(1).foregroundStyle(Theme.secondaryText)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(Theme.number(28, weight: .bold))
                if let unit { Text(unit).font(Theme.label(12)).foregroundStyle(Theme.secondaryText) }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 16))
    }

    private func controlButton(_ title: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).fontWeight(.heavy)
                .frame(maxWidth: .infinity).padding(.vertical, 18)
                .background(color, in: Capsule())
                .foregroundStyle(.black)
        }
    }
}
