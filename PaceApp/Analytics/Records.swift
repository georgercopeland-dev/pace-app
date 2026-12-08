import Foundation

/// Personal records and race predictions, from your own runs only.
enum Records {
    struct Distance: Identifiable, Hashable {
        let name: String
        let metres: Double
        var id: String { name }
    }

    static let distances: [Distance] = [
        Distance(name: "1K", metres: 1000),
        Distance(name: "5K", metres: 5000),
        Distance(name: "10K", metres: 10000),
        Distance(name: "Half", metres: 21097.5),
        Distance(name: "Marathon", metres: 42195),
    ]

    struct Effort: Identifiable {
        let distance: Distance
        let seconds: Double
        let date: Date
        let runID: UUID
        /// True when timed from a whole run a little longer than the distance, not from km splits.
        let isEstimate: Bool
        var id: String { distance.name }
        var paceSecPerKm: Double { seconds / (distance.metres / 1000) }
    }

    /// Fastest time for `distance` within one run, or nil if the run can't give one.
    static func bestEffort(in run: RunRecord, for distance: Distance) -> Effort? {
        guard run.distanceM >= distance.metres * 0.995 else { return nil }
        let whole = Int(distance.metres / 1000)
        let splits = run.splitsSecPerKm
        if whole >= 1, splits.count >= whole {
            var best = Double.infinity
            for i in 0...(splits.count - whole) {
                best = min(best, splits[i..<(i + whole)].reduce(0, +))
            }
            let scaled = best * distance.metres / Double(whole * 1000)
            return Effort(distance: distance, seconds: scaled, date: run.start, runID: run.healthKitID, isEstimate: whole * 1000 != Int(distance.metres))
        }
        // No splits (most imported runs): use the whole run if it is within 10% of the distance.
        guard run.distanceM <= distance.metres * 1.10, run.movingSec > 0 else { return nil }
        let seconds = run.movingSec * distance.metres / run.distanceM
        return Effort(distance: distance, seconds: seconds, date: run.start, runID: run.healthKitID, isEstimate: true)
    }

    static func best(_ runs: [RunRecord]) -> [Effort] {
        distances.compactMap { d in
            runs.compactMap { bestEffort(in: $0, for: d) }.min { $0.seconds < $1.seconds }
        }
    }

    struct Bests {
        let longestRun: RunRecord?
        let biggestWeekKm: Double
        let fastestAvgPace: RunRecord?
    }

    static func bests(_ runs: [RunRecord], calendar: Calendar) -> Bests {
        var weeks: [Date: Double] = [:]
        for r in runs {
            if let w = calendar.dateInterval(of: .weekOfYear, for: r.start)?.start { weeks[w, default: 0] += r.distanceM / 1000 }
        }
        return Bests(
            longestRun: runs.max { $0.distanceM < $1.distanceM },
            biggestWeekKm: weeks.values.max() ?? 0,
            fastestAvgPace: runs.filter { $0.distanceM >= 3000 }.min { ($0.avgPaceSecPerKm ?? .infinity) < ($1.avgPaceSecPerKm ?? .infinity) })
    }

    /// Riegel's formula: T2 = T1 × (D2 / D1)^1.06. Uses the effort that predicts the fastest time,
    /// preferring efforts from the last 120 days.
    static func predict(_ target: Distance, from runs: [RunRecord]) -> Double? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -120, to: .now) ?? .distantPast
        let recent = runs.filter { $0.start >= cutoff && $0.distanceM >= 3000 }
        let pool = recent.isEmpty ? runs.filter { $0.distanceM >= 3000 } : recent
        let candidates = pool.compactMap { run -> Double? in
            guard run.movingSec > 0 else { return nil }
            return run.movingSec * pow(target.metres / run.distanceM, 1.06)
        }
        return candidates.min()
    }

    /// Records set by this run (used for a badge on the run detail).
    static func recordsSet(by run: RunRecord, among runs: [RunRecord]) -> [Distance] {
        let earlier = runs.filter { $0.start < run.start }
        return distances.filter { d in
            guard let mine = bestEffort(in: run, for: d) else { return false }
            let prior = earlier.compactMap { bestEffort(in: $0, for: d) }.map(\.seconds).min() ?? .infinity
            return mine.seconds < prior
        }
    }
}
