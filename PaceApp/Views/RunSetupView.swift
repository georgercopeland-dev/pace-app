import SwiftData
import SwiftUI
import WorkoutKit

/// Phase 1: pace preferences, saved locally. The live GPS run screen arrives in Phase 2.
struct RunSetupView: View {
    @Query private var settingsRows: [UserSettings]
    @EnvironmentObject private var session: RunSession
    @State private var previewOnPace = true
    @State private var showLiveRun = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let settings = settingsRows.first {
                    VStack(spacing: 16) {
                        Button {
                            session.start(with: settings.pacePayload)
                            showLiveRun = session.phase == .running
                        } label: {
                            Label("Start run", systemImage: "play.fill")
                                .font(.title3.weight(.heavy))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 18)
                                .background(Theme.gold, in: Capsule())
                                .foregroundStyle(.black)
                                .shadow(color: Theme.gold.opacity(0.45), radius: 12)
                        }
                        if let problem = session.locationProblem {
                            Text(problem).font(.footnote).foregroundStyle(Theme.signalRed)
                        }
                        RunSettingsForm(settings: settings, previewOnPace: $previewOnPace)
                    }
                    .padding(16)
                } else {
                    ProgressView().padding(40)
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Run")
            .fullScreenCover(isPresented: $showLiveRun) { LiveRunView().environmentObject(session) }
            .onAppear { if session.phase == .running || session.phase == .paused { showLiveRun = true } }
        }
    }
}

private struct RunSettingsForm: View {
    @Bindable var settings: UserSettings
    @Binding var previewOnPace: Bool
    @State private var watchPlan: WorkoutPlan?
    @State private var showWatchPreview = false
    @State private var watchMessage: String?
    @State private var watchFailed = false

    private var minutes: Binding<Int> {
        Binding(get: { Int(settings.targetPaceSecPerKm) / 60 },
                set: { settings.targetPaceSecPerKm = Double($0 * 60 + Int(settings.targetPaceSecPerKm) % 60) })
    }

    private var seconds: Binding<Int> {
        Binding(get: { Int(settings.targetPaceSecPerKm) % 60 },
                set: { settings.targetPaceSecPerKm = Double((Int(settings.targetPaceSecPerKm) / 60) * 60 + $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            preview

            Panel {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(text: "Target pace", trailing: "min/km")
                    HStack(spacing: 0) {
                        Picker("Minutes", selection: minutes) {
                            ForEach(3...9, id: \.self) { Text("\($0)").tag($0) }
                        }
                        .pickerStyle(.wheel)
                        Text(":").font(Theme.number(28))
                        Picker("Seconds", selection: seconds) {
                            ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                        }
                        .pickerStyle(.wheel)
                    }
                    .frame(height: 120)
                }
            }

            Panel {
                VStack(spacing: 14) {
                    Stepper(value: $settings.paceToleranceSec, in: 0...60, step: 5) {
                        row("Tolerance", "±\(Int(settings.paceToleranceSec)) s/km")
                    }
                    Stepper(value: $settings.distanceGoalKm, in: 1...50, step: 0.5) {
                        row("Distance goal", "\(Fmt.number(settings.distanceGoalKm, digits: 1)) km")
                    }
                    Toggle("Vibration alerts", isOn: $settings.hapticAlerts)
                    Toggle("Spoken announcements", isOn: $settings.audioCues)
                    Toggle("Auto-pause", isOn: $settings.autoPause)
                }
            }

            Panel {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Goal finish time").font(.subheadline.weight(.semibold))
                    Text(Fmt.duration(settings.targetPaceSecPerKm * settings.distanceGoalKm))
                        .font(Theme.number(30))
                    Text("On pace means \(Fmt.pace(settings.targetPaceSecPerKm + settings.paceToleranceSec)) /km or faster.")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                }
            }

            Panel {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: "Run with your Apple Watch")
                    Text("Sends this run to the Watch's Workout app. The Watch records GPS and heart rate into Apple Health and buzzes when you leave your pace range, without your iPhone.")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                    watchButton("Pace-alert run", systemImage: "applewatch.radiowaves.left.and.right") {
                        WatchWorkoutSender.paceAlertRun(targetSecPerKm: settings.targetPaceSecPerKm,
                                                        toleranceSec: settings.paceToleranceSec,
                                                        distanceKm: settings.distanceGoalKm)
                    }
                    watchButton("Pacer: ahead or behind", systemImage: "gauge.with.needle") {
                        WatchWorkoutSender.pacerRun(targetSecPerKm: settings.targetPaceSecPerKm,
                                                    distanceKm: settings.distanceGoalKm)
                    }
                    if let plan = watchPlan {
                        Button("Preview on iPhone") { showWatchPreview = true }
                            .font(.footnote)
                            .workoutPreview(plan, isPresented: $showWatchPreview)
                    }
                    if let watchMessage {
                        Text(watchMessage).font(.footnote)
                            .foregroundStyle(watchFailed ? Theme.signalRed : Theme.gold)
                    }
                }
            }

            Panel {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(text: "Green/red on your Watch")
                    Text("Start the run here and lock your iPhone. The green/red card appears on the Lock Screen and in your Watch's Smart Stack, and the Watch buzzes each time you go on or off pace. Raise your wrist to see it. Needs iOS 18 and watchOS 11 or later, and Live Activities allowed for Pace.")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }

    private func watchButton(_ title: String, systemImage: String, plan makePlan: @escaping () -> WorkoutPlan) -> some View {
        Button {
            let plan = makePlan()
            watchPlan = plan
            Task { @MainActor in
                do {
                    try await WatchWorkoutSender.scheduleForToday(plan)
                    watchFailed = false
                    watchMessage = "Sent. On your Watch open Workout and it's at the top of the list."
                } catch {
                    watchFailed = true
                    watchMessage = error.localizedDescription
                }
            }
        } label: {
            Label(title, systemImage: systemImage)
                .fontWeight(.bold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Theme.gold, in: Capsule())
                .foregroundStyle(.black)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).font(Theme.number(17, weight: .bold)).foregroundStyle(Theme.secondaryText)
        }
    }

    /// A static preview of the run screen look. Tap to switch colour.
    private var preview: some View {
        let color = previewOnPace ? Theme.neonGreen : Theme.signalRed
        return ZStack {
            RadialGradient(colors: [color.opacity(0.55), .black], center: .center, startRadius: 10, endRadius: 220)
            VStack(spacing: 6) {
                Text(previewOnPace ? "ON PACE" : "OFF PACE")
                    .font(Theme.label(13)).tracking(2).foregroundStyle(color)
                Text(Fmt.pace(settings.targetPaceSecPerKm + (previewOnPace ? -4 : 18)))
                    .font(Theme.number(72)).foregroundStyle(.white)
                    .shadow(color: color, radius: 16)
                Text("TARGET \(Fmt.pace(settings.targetPaceSecPerKm)) /km · PREVIEW")
                    .font(Theme.label(11)).foregroundStyle(Theme.gold)
            }
        }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture { withAnimation(.easeInOut(duration: 0.6)) { previewOnPace.toggle() } }
    }
}
