import Combine
import ActivityKit
import AVFoundation
import CoreLocation
import SwiftData
import UIKit

/// A live run recorded with the iPhone's GPS. While it runs, a Live Activity mirrors the
/// green/red state to the Lock Screen and the Apple Watch Smart Stack, and each colour change
/// sends an alert that makes the Watch buzz. No paid entitlement is needed for any of it.
@MainActor
final class RunSession: NSObject, ObservableObject {
    enum Phase { case idle, running, paused, finished }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var snapshot = PaceSnapshot()
    @Published private(set) var target = PaceSettingsPayload()
    @Published private(set) var startedAt: Date?
    @Published var locationProblem: String?

    private let manager = CLLocationManager()
    private var engine: PaceEngine?
    private var timer: Timer?
    private var backgroundSession: CLBackgroundActivitySession?
    private var activity: Activity<PaceActivityAttributes>?
    private var lastActivityPush = Date.distantPast
    private let speech = AVSpeechSynthesizer()
    private var lastAlert = Date.distantPast
    private var routeFixes: [LocationFix] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        speech.delegate = self
    }

    // MARK: Controls

    func start(with settings: PaceSettingsPayload) {
        guard phase == .idle || phase == .finished else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            locationProblem = "Location is off for Pace. Turn it on in Settings › Pace › Location › While Using the App."
            return
        default:
            break
        }

        target = settings
        let engine = PaceEngine(config: .init(targetSecPerKm: settings.targetPaceSecPerKm,
                                              toleranceSec: settings.paceToleranceSec,
                                              goalKm: settings.distanceGoalKm > 0 ? settings.distanceGoalKm : nil,
                                              autoPause: settings.autoPause))
        engine.onZoneChange = { [weak self] zone, snap in self?.zoneChanged(zone, snap) }
        engine.onSplit = { [weak self] index, split, snap in self?.splitCompleted(index, split, snap) }
        self.engine = engine
        snapshot = engine.snapshot
        routeFixes = []
        startedAt = .now
        phase = .running

        configureAudio()
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        backgroundSession = CLBackgroundActivitySession()
        manager.startUpdatingLocation()
        engine.tick(at: .now)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        startActivity()
        say("Run started. Target \(spokenPace(settings.targetPaceSecPerKm)).")
    }

    func pause() {
        guard phase == .running else { return }
        engine?.pause()
        phase = .paused
        refresh(force: true)
        say("Paused.")
    }

    func resume() {
        guard phase == .paused else { return }
        engine?.resume()
        phase = .running
        refresh(force: true)
        say("Resumed.")
    }

    /// Stops recording and saves the run locally. Returns the saved record.
    @discardableResult
    func finish(context: ModelContext) -> RunRecord? {
        guard phase == .running || phase == .paused, let start = startedAt else { return nil }
        timer?.invalidate()
        timer = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        backgroundSession?.invalidate()
        backgroundSession = nil
        phase = .finished

        let s = snapshot
        endActivity()
        say("Run complete. \(String(format: "%.2f", s.distanceM / 1000)) kilometres.")

        guard s.distanceM >= 100 else { return nil } // don't save accidental starts
        let run = RunRecord(healthKitID: UUID(), start: start, end: .now,
                            distanceM: s.distanceM, movingSec: s.movingSec, source: .phone)
        run.splitsSecPerKm = s.splitsSec
        run.elevationGainM = s.elevationGainM
        run.gpxFileName = GPXWriter.save(routeFixes, runID: run.healthKitID, start: start)
        context.insert(run)
        try? context.save()
        return run
    }

    func reset() {
        guard phase == .finished else { return }
        phase = .idle
        snapshot = PaceSnapshot()
        engine = nil
    }

    // MARK: Engine events

    private func tick() {
        engine?.tick(at: .now)
        refresh()
    }

    private func refresh(force: Bool = false) {
        guard let engine else { return }
        snapshot = engine.snapshot
        if force || Date.now.timeIntervalSince(lastActivityPush) >= 3 {
            pushActivity(alert: nil)
        }
    }

    private func zoneChanged(_ zone: PaceZone, _ snap: PaceSnapshot) {
        snapshot = snap
        guard target.hapticAlerts || target.audioCues else {
            pushActivity(alert: nil)
            return
        }
        // At most one alert every 20 seconds.
        let canAlert = Date.now.timeIntervalSince(lastAlert) >= 20
        switch zone {
        case .onPace:
            if canAlert, target.hapticAlerts { UINotificationFeedbackGenerator().notificationOccurred(.success) }
            pushActivity(alert: canAlert ? ("On pace", "Back on target. \(Fmt.pace(snap.currentPaceSecPerKm)) /km") : nil)
            if canAlert { say("On pace.") }
        case .offPace:
            let faster = (snap.currentPaceSecPerKm ?? target.targetPaceSecPerKm) - (target.targetPaceSecPerKm + target.paceToleranceSec)
            if canAlert, target.hapticAlerts { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
            pushActivity(alert: canAlert ? ("Off pace", "Speed up \(Int(max(1, faster.rounded()))) s/km") : nil)
            if canAlert { say("Off pace. Speed up \(Int(max(1, faster.rounded()))) seconds.") }
        case .calibrating:
            break
        }
        if canAlert { lastAlert = .now }
    }

    private func splitCompleted(_ index: Int, _ split: Double, _ snap: PaceSnapshot) {
        let banked = snap.bankedSec
        let status = banked >= 0 ? "\(Int(banked.rounded())) seconds ahead" : "\(Int((-banked).rounded())) seconds behind"
        say("Kilometre \(index). \(spokenPace(split)). \(status).")
    }

    // MARK: Live Activity

    private func startActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = PaceActivityAttributes(targetSecPerKm: target.targetPaceSecPerKm,
                                                toleranceSec: target.paceToleranceSec,
                                                goalKm: target.distanceGoalKm)
        activity = try? Activity.request(attributes: attributes,
                                         content: ActivityContent(state: state(), staleDate: nil),
                                         pushType: nil)
    }

    private func state() -> PaceActivityAttributes.ContentState {
        .init(zoneRaw: snapshot.zone.rawValue,
              paceSecPerKm: snapshot.currentPaceSecPerKm,
              bankedSec: snapshot.bankedSec,
              distanceM: snapshot.distanceM,
              movingSec: snapshot.movingSec,
              isPaused: phase == .paused || snapshot.isAutoPaused)
    }

    private func pushActivity(alert: (title: String, body: String)?) {
        guard let activity else { return }
        lastActivityPush = .now
        let content = ActivityContent(state: state(), staleDate: Date.now.addingTimeInterval(60))
        let config = alert.map {
            AlertConfiguration(title: LocalizedStringResource(stringLiteral: $0.title),
                               body: LocalizedStringResource(stringLiteral: $0.body),
                               sound: .default)
        }
        Task { await activity.update(content, alertConfiguration: config) }
    }

    private func endActivity() {
        guard let activity else { return }
        let content = ActivityContent(state: state(), staleDate: nil)
        Task { await activity.end(content, dismissalPolicy: .after(.now.addingTimeInterval(15 * 60))) }
        self.activity = nil
    }

    // MARK: Audio

    private func configureAudio() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt,
                                                         options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
    }

    private func say(_ text: String) {
        guard target.audioCues else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-NZ") ?? AVSpeechSynthesisVoice(language: "en-AU")
        speech.speak(utterance)
    }

    private func spokenPace(_ secondsPerKm: Double) -> String {
        let t = Int(secondsPerKm.rounded())
        return "\(t / 60) \(t % 60 == 0 ? "flat" : String(t % 60)) per kilometre"
    }
}

extension RunSession: AVSpeechSynthesizerDelegate {
    /// Hand the audio back after each announcement so music returns to full volume.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

extension RunSession: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fixes = locations
            .filter { $0.timestamp.timeIntervalSinceNow > -5 }
            .map {
                LocationFix(timestamp: $0.timestamp,
                            latitude: $0.coordinate.latitude,
                            longitude: $0.coordinate.longitude,
                            horizontalAccuracy: $0.horizontalAccuracy,
                            altitude: $0.verticalAccuracy >= 0 ? $0.altitude : nil,
                            verticalAccuracy: $0.verticalAccuracy,
                            speed: $0.speed >= 0 ? $0.speed : nil)
            }
        Task { @MainActor in
            guard let engine = self.engine, self.phase == .running else { return }
            for fix in fixes {
                engine.ingest(fix)
                if fix.horizontalAccuracy >= 0 && fix.horizontalAccuracy <= PaceEngine.maxAccuracy {
                    self.routeFixes.append(fix)
                }
            }
            if self.phase == .running { self.refresh() }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if status == .denied || status == .restricted {
                self.locationProblem = "Location is off for Pace. Turn it on in Settings › Pace › Location › While Using the App."
            } else {
                self.locationProblem = nil
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
