import Foundation
import SwiftData

/// Single settings row, stored locally.
@Model
final class UserSettings {
    var targetPaceSecPerKm: Double = 330
    var paceToleranceSec: Double = 10
    var distanceGoalKm: Double = 5
    var audioCues: Bool = true
    var hapticAlerts: Bool = true
    var autoPause: Bool = true
    var sleepNeedMin: Double = 480
    var maxHR: Double = 190
    var useOSMTiles: Bool = false

    init() {}

    var pacePayload: PaceSettingsPayload {
        PaceSettingsPayload(
            targetPaceSecPerKm: targetPaceSecPerKm,
            paceToleranceSec: paceToleranceSec,
            distanceGoalKm: distanceGoalKm,
            hapticAlerts: hapticAlerts,
            audioCues: audioCues,
            autoPause: autoPause
        )
    }

    /// Returns the settings row, creating it on first launch.
    @MainActor
    static func current(in context: ModelContext) -> UserSettings {
        if let existing = try? context.fetch(FetchDescriptor<UserSettings>()).first {
            return existing
        }
        let settings = UserSettings()
        context.insert(settings)
        try? context.save()
        return settings
    }
}
