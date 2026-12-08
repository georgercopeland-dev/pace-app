import Foundation
import HealthKit
import WorkoutKit

/// Sends run plans to the Apple Watch's built-in Workout app with WorkoutKit.
/// No HealthKit entitlement is needed for this, so it works on a free, sideloaded install.
/// The Watch then records the run (GPS, heart rate, splits) into Apple Health and
/// buzzes when you drift outside your pace range.
enum WatchWorkoutSender {
    /// A custom run: one distance block with a pace range alert (target ± tolerance).
    static func paceAlertRun(targetSecPerKm: Double, toleranceSec: Double, distanceKm: Double) -> WorkoutPlan {
        let slowest = targetSecPerKm + toleranceSec
        let fastest = max(120, targetSecPerKm - toleranceSec)
        // WorkoutKit takes pace alerts as speed: m/s = 1000 / seconds per km.
        let low = Measurement(value: 1000 / slowest, unit: UnitSpeed.metersPerSecond)
        let high = Measurement(value: 1000 / fastest, unit: UnitSpeed.metersPerSecond)
        let alert = SpeedRangeAlert(target: low...high, metric: .current)

        let step = IntervalStep(.work, goal: .distance(distanceKm, .kilometers), alert: alert)
        let block = IntervalBlock(steps: [step], iterations: 1)
        let name = "\(Fmt.number(distanceKm, digits: distanceKm.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 1)) km @ \(Fmt.pace(targetSecPerKm))"
        let workout = CustomWorkout(activity: .running, location: .outdoor, displayName: name,
                                    warmup: nil, blocks: [block], cooldown: nil)
        return WorkoutPlan(.custom(workout))
    }

    /// Apple's Pacer workout: shows on the Watch whether you're ahead of or behind
    /// the finish time for the distance, the closest built-in match to the green/red idea.
    static func pacerRun(targetSecPerKm: Double, distanceKm: Double) -> WorkoutPlan {
        let pacer = PacerWorkout(
            activity: .running,
            location: .outdoor,
            distance: Measurement(value: distanceKm, unit: UnitLength.kilometers),
            time: Measurement(value: targetSecPerKm * distanceKm, unit: UnitDuration.seconds)
        )
        return WorkoutPlan(.pacer(pacer))
    }

    enum SendError: LocalizedError {
        case unsupported, notAllowed

        var errorDescription: String? {
            switch self {
            case .unsupported: return "This iPhone can't schedule Watch workouts. A paired Apple Watch on watchOS 10 or later is needed."
            case .notAllowed: return "Pace isn't allowed to schedule workouts. Allow it in Settings › Pace."
            }
        }
    }

    /// Puts the plan in the Watch's Workout app for today. The Watch shows it at the top of the list.
    static func scheduleForToday(_ plan: WorkoutPlan) async throws {
        guard WorkoutScheduler.isSupported else { throw SendError.unsupported }
        let scheduler = WorkoutScheduler.shared
        var state = await scheduler.authorizationState
        if state != .authorized {
            state = await scheduler.requestAuthorization()
        }
        guard state == .authorized else { throw SendError.notAllowed }

        let soon = Date.now.addingTimeInterval(60)
        let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: soon)
        try await scheduler.schedule(plan, at: when)
    }
}
