import ActivityKit
import Foundation

/// The live run shown on the Lock Screen, in the Dynamic Island and, through
/// iOS 18 / watchOS 11 mirroring, in the Apple Watch Smart Stack.
struct PaceActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var zoneRaw: String
        var paceSecPerKm: Double?
        var bankedSec: Double
        var distanceM: Double
        var movingSec: Double
        var isPaused: Bool

        var zone: PaceZone { PaceZone(rawValue: zoneRaw) ?? .calibrating }
    }

    var targetSecPerKm: Double
    var toleranceSec: Double
    var goalKm: Double?
}
