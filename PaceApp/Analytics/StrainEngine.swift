import Foundation

/// Training load and strain.
///
/// Run load uses Banister's TRIMP: minutes × HRr × 0.64 × e^(1.92 × HRr), where
/// HRr = (average HR − resting HR) / (max HR − resting HR). Runs without heart rate
/// (phone runs on the free route) use an estimated HRr from how fast you ran compared
/// with your own typical pace, and are marked as estimates.
/// Exercise minutes outside runs count as light activity (HRr 0.5).
/// Day strain = 21 × (1 − e^(−load / 250)), so strain is on a 0–21 scale that gets
/// harder to raise the higher it is.
enum StrainEngine {
    static let maxStrain = 21.0

    struct RunLoad {
        let trimp: Double
        let isEstimate: Bool
    }

    static func trimp(minutes: Double, hrReserve: Double) -> Double {
        let r = max(0, min(1, hrReserve))
        return minutes * r * 0.64 * exp(1.92 * r)
    }

    static func strain(load: Double) -> Double {
        maxStrain * (1 - exp(-max(0, load) / 250))
    }

    static func load(of run: RunRecord, restingHR: Double, maxHR: Double, typicalPace: Double?) -> RunLoad {
        let minutes = run.movingSec / 60
        if let avg = run.avgHR, maxHR > restingHR + 20 {
            let r = (avg - restingHR) / (maxHR - restingHR)
            return RunLoad(trimp: trimp(minutes: minutes, hrReserve: r), isEstimate: false)
        }
        // No heart rate: easy running sits near HRr 0.65; faster than your typical pace pushes it up.
        var r = 0.65
        if let pace = run.avgPaceSecPerKm, let typical = typicalPace, typical > 0 {
            r += (typical - pace) / typical * 1.2
        }
        return RunLoad(trimp: trimp(minutes: minutes, hrReserve: min(0.92, max(0.5, r))), isEstimate: true)
    }

    struct Day: Identifiable {
        let day: Date
        let runLoad: Double
        let otherLoad: Double
        let hasEstimate: Bool
        var load: Double { runLoad + otherLoad }
        var strain: Double { StrainEngine.strain(load: load) }
        var id: Date { day }
    }

    /// Median pace of runs over 2 km, used to estimate effort for runs without heart rate.
    static func typicalPace(_ runs: [RunRecord]) -> Double? {
        let paces = runs.filter { $0.distanceM >= 2000 }.compactMap(\.avgPaceSecPerKm).sorted()
        guard !paces.isEmpty else { return nil }
        return paces[paces.count / 2]
    }

    /// One entry per day for the last `days` days (oldest first).
    static func days(_ days: Int, runs: [RunRecord], metrics: [DailyMetrics], settings: UserSettings?,
                     calendar: Calendar = .current) -> [Day] {
        let maxHR = settings?.maxHR ?? 190
        let typical = typicalPace(runs)
        let rhrValues = metrics.compactMap(\.restingHR)
        let fallbackRHR = rhrValues.isEmpty ? 60 : rhrValues.reduce(0, +) / Double(rhrValues.count)
        var metricsByDay: [Date: DailyMetrics] = [:]
        for m in metrics { metricsByDay[calendar.startOfDay(for: m.day)] = m }
        var runsByDay: [Date: [RunRecord]] = [:]
        for r in runs { runsByDay[calendar.startOfDay(for: r.start), default: []].append(r) }

        let today = calendar.startOfDay(for: .now)
        return (0..<days).reversed().compactMap { offset in
            guard let d = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let m = metricsByDay[d]
            let rhr = m?.restingHR ?? fallbackRHR
            let dayRuns = runsByDay[d] ?? []
            let loads = dayRuns.map { load(of: $0, restingHR: rhr, maxHR: maxHR, typicalPace: typical) }
            let runMinutes = dayRuns.reduce(0) { $0 + $1.movingSec / 60 }
            let otherMinutes = max(0, (m?.exerciseMin ?? 0) - runMinutes)
            return Day(day: d,
                       runLoad: loads.reduce(0) { $0 + $1.trimp },
                       otherLoad: trimp(minutes: otherMinutes, hrReserve: 0.5),
                       hasEstimate: loads.contains { $0.isEstimate })
        }
    }

    /// Acute (7-day) vs chronic (28-day) average daily load. Ratio 0.8–1.3 is the usual sweet spot.
    struct LoadBalance {
        let acute: Double
        let chronic: Double
        var ratio: Double? { chronic > 5 ? acute / chronic : nil }

        var label: String {
            guard let r = ratio else { return "Building history" }
            switch r {
            case ..<0.8: return "Detraining"
            case 0.8...1.3: return "Productive"
            case 1.3...1.5: return "High"
            default: return "Overreaching"
            }
        }
    }

    static func balance(_ days: [Day]) -> LoadBalance {
        let last7 = days.suffix(7), last28 = days.suffix(28)
        return LoadBalance(acute: last7.reduce(0) { $0 + $1.load } / Double(max(1, last7.count)),
                           chronic: last28.reduce(0) { $0 + $1.load } / Double(max(1, last28.count)))
    }

    /// Suggested strain for today from recovery: green allows more, red asks for less.
    static func target(forRecovery score: Int?) -> ClosedRange<Double>? {
        guard let s = score else { return nil }
        switch s {
        case 67...: return 14...18
        case 34...66: return 10...14
        default: return 4...9
        }
    }
}
