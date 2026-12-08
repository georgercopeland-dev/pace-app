import Foundation
import SwiftData

/// Summary of one running workout. The full workout, heart rate samples and GPS route
/// stay in Apple Health; this row holds what the app's charts and records need.
@Model
final class RunRecord {
    @Attribute(.unique) var healthKitID: UUID
    var start: Date
    var end: Date
    var distanceM: Double
    var movingSec: Double
    var activeKcal: Double?
    var avgHR: Double?
    var maxHR: Double?
    var elevationGainM: Double?
    var splitsSecPerKm: [Double]
    var zoneSec: [Double]
    var strain: Double?
    var sourceRaw: String
    /// File name in Documents/Routes for runs recorded on this iPhone.
    var gpxFileName: String?

    init(healthKitID: UUID, start: Date, end: Date, distanceM: Double, movingSec: Double, source: RunSource) {
        self.healthKitID = healthKitID
        self.start = start
        self.end = end
        self.distanceM = distanceM
        self.movingSec = movingSec
        self.splitsSecPerKm = []
        self.zoneSec = []
        self.sourceRaw = source.rawValue
    }

    var source: RunSource { RunSource(rawValue: sourceRaw) ?? .other }

    var avgPaceSecPerKm: Double? {
        distanceM > 50 ? movingSec / (distanceM / 1000) : nil
    }
}

enum RunSource: String, Codable {
    case watch, phone, other

    var label: String {
        switch self {
        case .watch: return "Apple Watch"
        case .phone: return "iPhone"
        case .other: return "Other app"
        }
    }
}
