import Foundation
import SwiftData

enum GoalKind: String, CaseIterable, Identifiable, Codable {
    case weeklyKm, monthlyKm, yearlyKm, runsPerWeek, raceTime

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weeklyKm: return "Weekly distance"
        case .monthlyKm: return "Monthly distance"
        case .yearlyKm: return "Yearly distance"
        case .runsPerWeek: return "Runs per week"
        case .raceTime: return "Race time"
        }
    }
}

/// A goal you set. Progress is always worked out from your runs, never stored.
@Model
final class Goal {
    var id: UUID = UUID()
    var kindRaw: String = GoalKind.weeklyKm.rawValue
    /// km for distance goals, runs for runs per week, seconds for race time.
    var target: Double = 20
    /// Race goals only: which distance, matching Records.distances names ("5K", "10K"...).
    var raceDistanceName: String?
    var deadline: Date?
    var createdAt: Date = Date.now
    var isArchived: Bool = false

    init(kind: GoalKind, target: Double, raceDistanceName: String? = nil, deadline: Date? = nil) {
        self.kindRaw = kind.rawValue
        self.target = target
        self.raceDistanceName = raceDistanceName
        self.deadline = deadline
    }

    var kind: GoalKind { GoalKind(rawValue: kindRaw) ?? .weeklyKm }
}

struct GoalProgress {
    let current: Double
    let target: Double
    let currentText: String
    let targetText: String
    let detail: String
    /// 0...1, where 1 means met.
    var fraction: Double { target > 0 ? min(1, current / target) : 0 }
    var isMet: Bool { fraction >= 1 }
}

extension Goal {
    func progress(runs: [RunRecord], calendar: Calendar) -> GoalProgress {
        func km(in component: Calendar.Component) -> Double {
            guard let start = calendar.dateInterval(of: component, for: .now)?.start else { return 0 }
            return runs.filter { $0.start >= start }.reduce(0) { $0 + $1.distanceM } / 1000
        }
        switch kind {
        case .weeklyKm, .monthlyKm, .yearlyKm:
            let component: Calendar.Component = kind == .weeklyKm ? .weekOfYear : (kind == .monthlyKm ? .month : .year)
            let done = km(in: component)
            let left = max(0, target - done)
            return GoalProgress(current: done, target: target,
                                currentText: Fmt.number(done, digits: 1), targetText: "\(Fmt.number(target, digits: 0)) km",
                                detail: left > 0 ? "\(Fmt.number(left, digits: 1)) km to go" : "Done. Nice work.")
        case .runsPerWeek:
            let start = calendar.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
            let count = Double(runs.filter { $0.start >= start }.count)
            return GoalProgress(current: count, target: target,
                                currentText: Fmt.number(count), targetText: "\(Fmt.number(target)) runs",
                                detail: count >= target ? "Done this week." : "\(Int(target - count)) more this week")
        case .raceTime:
            let distance = Records.distances.first { $0.name == raceDistanceName } ?? Records.distances[1]
            let predicted = Records.predict(distance, from: runs)
            let best = Records.best(runs).first { $0.distance == distance }?.seconds
            // Progress: how close your predicted time is to the goal (a 15% gap reads as zero).
            let fraction: Double = predicted.map { p in max(0, min(1, 1 - (p - target) / (target * 0.15))) } ?? 0
            var detail = "Predicted \(predicted.map(Fmt.duration) ?? "--")"
            if let best { detail += " · best \(Fmt.duration(best))" }
            return GoalProgress(current: fraction, target: 1,
                                currentText: predicted.map(Fmt.duration) ?? "--", targetText: "\(distance.name) in \(Fmt.duration(target))",
                                detail: detail)
        }
    }
}
