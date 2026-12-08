import Foundation

/// The pace preferences the iPhone sends to the Watch through WatchConnectivity.
struct PaceSettingsPayload: Codable, Equatable {
    var targetPaceSecPerKm: Double = 330   // 5:30 /km
    var paceToleranceSec: Double = 10      // ± seconds per km that still counts as on pace
    var distanceGoalKm: Double = 5
    var hapticAlerts: Bool = true
    var audioCues: Bool = true
    var autoPause: Bool = true

    static let contextKey = "paceSettings"

    func encoded() -> Data? { try? JSONEncoder().encode(self) }

    static func decode(_ data: Data?) -> PaceSettingsPayload? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(PaceSettingsPayload.self, from: data)
    }
}
