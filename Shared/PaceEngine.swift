import Foundation

/// One GPS fix, independent of Core Location so the engine can be unit tested.
struct LocationFix {
    var timestamp: Date
    var latitude: Double
    var longitude: Double
    var horizontalAccuracy: Double   // metres, negative = invalid
    var altitude: Double?            // metres
    var verticalAccuracy: Double     // metres, negative = invalid
    var speed: Double?               // m/s from the GPS chip, nil or negative = invalid
}

enum PaceZone: String, Codable {
    case calibrating, onPace, offPace
}

struct PaceSnapshot: Equatable {
    var movingSec: Double = 0
    var distanceM: Double = 0
    var currentPaceSecPerKm: Double?
    var averagePaceSecPerKm: Double?
    var zone: PaceZone = .calibrating
    /// Seconds ahead (+) or behind (−) the target pace over the distance so far.
    var bankedSec: Double = 0
    /// Pace needed from here to hit the distance goal on time; nil once past the goal.
    var requiredPaceSecPerKm: Double?
    var estimatedFinishSec: Double?
    var splitsSec: [Double] = []
    var currentSplitSec: Double = 0
    var elevationGainM: Double = 0
    var isPaused = false
    var isAutoPaused = false
}

/// The live pace logic: GPS filtering, smoothing, auto-pause, splits and the green/red decision.
///
/// 1. Fixes worse than 20 m accuracy or implying more than 8 m/s are dropped.
/// 2. Speed is an exponential moving average with a 10 s time constant.
/// 3. On pace = smoothed pace ≤ target + tolerance. To stop flicker the screen turns red only
///    after 5 s beyond the limit plus a 3 s/km margin, and green again after 3 s back inside it.
final class PaceEngine {
    struct Config {
        var targetSecPerKm: Double
        var toleranceSec: Double
        var goalKm: Double?
        var autoPause: Bool
    }

    var config: Config
    var onZoneChange: ((PaceZone, PaceSnapshot) -> Void)?
    var onSplit: ((Int, Double, PaceSnapshot) -> Void)?

    private(set) var snapshot = PaceSnapshot()

    private var lastFix: LocationFix?
    private var smoothedSpeed: Double?
    private var lastTick: Date?
    private var manualPause = false
    private var slowSince: Date?
    private var candidateSince: Date?
    private var splitStartMoving: Double = 0
    private var lastAltitude: Double?

    static let maxAccuracy = 20.0
    static let maxSpeed = 8.0
    static let smoothingSeconds = 10.0
    static let offPaceHold = 5.0
    static let onPaceHold = 3.0
    static let offPaceMargin = 3.0

    init(config: Config) { self.config = config }

    var isPaused: Bool { manualPause || snapshot.isAutoPaused }

    func pause() { manualPause = true; snapshot.isPaused = true }

    func resume(at time: Date = .now) {
        manualPause = false
        snapshot.isPaused = false
        snapshot.isAutoPaused = false
        slowSince = nil
        lastTick = time
        lastFix = nil  // don't count distance covered while paused
    }

    /// Call about once a second to advance moving time.
    func tick(at time: Date) {
        defer { lastTick = time }
        guard let last = lastTick, !isPaused else { return }
        let dt = time.timeIntervalSince(last)
        guard dt > 0, dt < 10 else { return }
        snapshot.movingSec += dt
        snapshot.currentSplitSec = snapshot.movingSec - splitStartMoving
        recompute()
    }

    func ingest(_ fix: LocationFix) {
        guard fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= Self.maxAccuracy else { return }
        guard let prev = lastFix else {
            lastFix = fix
            return
        }
        let dt = fix.timestamp.timeIntervalSince(prev.timestamp)
        guard dt > 0 else { return }
        let d = Self.distance(prev, fix)
        guard d / dt <= Self.maxSpeed else { return } // GPS jump: ignore this fix
        lastFix = fix

        let measured = (fix.speed ?? -1) >= 0 ? fix.speed! : d / dt
        let alpha = 1 - exp(-dt / Self.smoothingSeconds)
        let speed = smoothedSpeed.map { $0 + alpha * (measured - $0) } ?? measured
        smoothedSpeed = speed

        updateAutoPause(speed: speed, at: fix.timestamp)
        guard !isPaused else { return }

        snapshot.distanceM += d
        updateElevation(fix)

        while snapshot.distanceM >= Double(snapshot.splitsSec.count + 1) * 1000 {
            let split = snapshot.movingSec - splitStartMoving
            snapshot.splitsSec.append(split)
            splitStartMoving = snapshot.movingSec
            snapshot.currentSplitSec = 0
            onSplit?(snapshot.splitsSec.count, split, snapshot)
        }

        recompute()
        updateZone(at: fix.timestamp)
    }

    // MARK: Internals

    private func updateAutoPause(speed: Double, at time: Date) {
        guard config.autoPause, !manualPause else { return }
        if speed < 0.8 {
            if slowSince == nil { slowSince = time }
            if let since = slowSince, time.timeIntervalSince(since) >= 5, !snapshot.isAutoPaused {
                snapshot.isAutoPaused = true
            }
        } else {
            slowSince = nil
            if snapshot.isAutoPaused, speed > 1.4 {
                snapshot.isAutoPaused = false
                lastTick = time
            }
        }
    }

    private func updateElevation(_ fix: LocationFix) {
        guard let alt = fix.altitude, fix.verticalAccuracy >= 0, fix.verticalAccuracy <= 10 else { return }
        guard let last = lastAltitude else { lastAltitude = alt; return }
        // Only count climbs of 3 m or more, so GPS altitude noise doesn't add up.
        if alt - last >= 3 {
            snapshot.elevationGainM += alt - last
            lastAltitude = alt
        } else if last - alt >= 3 {
            lastAltitude = alt
        }
    }

    private func recompute() {
        let target = config.targetSecPerKm
        let km = snapshot.distanceM / 1000
        snapshot.currentPaceSecPerKm = (smoothedSpeed ?? 0) > 0.5 ? 1000 / smoothedSpeed! : nil
        snapshot.averagePaceSecPerKm = snapshot.distanceM > 50 ? snapshot.movingSec / km : nil
        snapshot.bankedSec = km * target - snapshot.movingSec

        if let goal = config.goalKm, goal > km {
            let remainingKm = goal - km
            snapshot.requiredPaceSecPerKm = max(60, (goal * target - snapshot.movingSec) / remainingKm)
            let finishPace = snapshot.currentPaceSecPerKm ?? snapshot.averagePaceSecPerKm ?? target
            snapshot.estimatedFinishSec = snapshot.movingSec + remainingKm * finishPace
        } else {
            snapshot.requiredPaceSecPerKm = nil
            snapshot.estimatedFinishSec = nil
        }
    }

    private func updateZone(at time: Date) {
        guard let pace = snapshot.currentPaceSecPerKm, snapshot.movingSec >= 20, snapshot.distanceM >= 50 else { return }
        let limit = config.targetSecPerKm + config.toleranceSec

        if snapshot.zone == .calibrating {
            setZone(pace <= limit ? .onPace : .offPace)
            return
        }

        let desired: PaceZone
        if snapshot.zone == .offPace {
            desired = pace <= limit ? .onPace : .offPace
        } else {
            desired = pace > limit + Self.offPaceMargin ? .offPace : .onPace
        }

        guard desired != snapshot.zone else {
            candidateSince = nil
            return
        }
        if candidateSince == nil { candidateSince = time }
        let hold = desired == .offPace ? Self.offPaceHold : Self.onPaceHold
        if let since = candidateSince, time.timeIntervalSince(since) >= hold {
            candidateSince = nil
            setZone(desired)
        }
    }

    private func setZone(_ zone: PaceZone) {
        snapshot.zone = zone
        onZoneChange?(zone, snapshot)
    }

    /// Great-circle distance in metres.
    static func distance(_ a: LocationFix, _ b: LocationFix) -> Double {
        let r = 6_371_000.0
        let φ1 = a.latitude * .pi / 180, φ2 = b.latitude * .pi / 180
        let dφ = φ2 - φ1
        let dλ = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        return 2 * r * atan2(sqrt(h), sqrt(1 - h))
    }
}
