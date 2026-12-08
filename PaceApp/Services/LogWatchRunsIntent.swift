import AppIntents
import Foundation
import SwiftData

/// Shortcuts action "Log Watch Runs": brings yesterday's and today's Apple Watch runs into Pace
/// without the Health export. Shortcuts can't list workouts, but the Watch only records
/// "Running Speed" samples during runs, so their times mark each run. Pace groups them into
/// runs (a gap of more than 3 minutes starts a new run) and adds distance and heart rate
/// from the same time window. Experimental: the next full export import corrects any run.
struct LogWatchRunsIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Watch Runs"
    static var description = IntentDescription("Finds runs in Apple Watch running-speed samples and saves them to Pace.")
    static var openAppWhenRun = false

    @Parameter(title: "Running speed start dates") var speedDates: [Date]
    @Parameter(title: "Running speed values") var speeds: [Double]
    @Parameter(title: "Distance start dates") var distanceDates: [Date]?
    @Parameter(title: "Distance values (km)") var distances: [Double]?
    @Parameter(title: "Heart rate dates") var heartRateDates: [Date]?
    @Parameter(title: "Heart rate values (bpm)") var heartRates: [Double]?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let runs = Self.detectRuns(
            speedDates: speedDates, speeds: speeds,
            distanceDates: distanceDates ?? [], distances: distances ?? [],
            heartRateDates: heartRateDates ?? [], heartRates: heartRates ?? []
        )
        var snapshot = HealthSnapshot()
        snapshot.runs = runs
        try DailyMetricsWriter.apply(snapshot, days: [], context: Persistence.container.mainContext)

        let text: String
        if runs.isEmpty {
            text = "No runs found."
        } else {
            let list = runs.map { "\(Fmt.km($0.distanceM)) km" }.joined(separator: ", ")
            text = "Saved \(runs.count) run\(runs.count == 1 ? "" : "s") to Pace: \(list)."
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }

    /// Pure function so it can be tested.
    static func detectRuns(speedDates: [Date], speeds: [Double],
                           distanceDates: [Date], distances: [Double],
                           heartRateDates: [Date], heartRates: [Double]) -> [RawRun] {
        let samples = zip(speedDates, speeds).sorted { $0.0 < $1.0 }
        guard !samples.isEmpty else { return [] }

        // Shortcuts may hand speeds over in km/h or m/s. Running is 2–7 m/s, i.e. 7–25 km/h.
        let sortedValues = samples.map(\.1).sorted()
        let median = sortedValues[sortedValues.count / 2]
        let toMetresPerSecond = median > 7.5 ? 1 / 3.6 : 1.0

        // Split into runs at gaps longer than 3 minutes.
        var groups: [[(Date, Double)]] = [[samples[0]]]
        for sample in samples.dropFirst() {
            if sample.0.timeIntervalSince(groups[groups.count - 1].last!.0) > 180 {
                groups.append([sample])
            } else {
                groups[groups.count - 1].append(sample)
            }
        }

        let distanceSamples = zip(distanceDates, distances).map { $0 }
        let hrSamples = zip(heartRateDates, heartRates).map { $0 }

        return groups.compactMap { group -> RawRun? in
            guard let start = group.first?.0, let end = group.last?.0,
                  end.timeIntervalSince(start) >= 180 else { return nil }

            // Distance: Watch distance samples in the run window, else integrate speed.
            let windowDistance = distanceSamples
                .filter { $0.0 >= start.addingTimeInterval(-30) && $0.0 <= end.addingTimeInterval(60) }
                .reduce(0) { $0 + $1.1 }
            var metres: Double
            if windowDistance > 0 {
                metres = windowDistance < 100 ? windowDistance * 1000 : windowDistance  // km or m
            } else {
                metres = 0
                for (a, b) in zip(group, group.dropFirst()) {
                    let dt = min(15, b.0.timeIntervalSince(a.0))
                    metres += a.1 * toMetresPerSecond * dt
                }
            }

            let hr = hrSamples.filter { $0.0 >= start && $0.0 <= end }.map(\.1)
            return RawRun(
                id: ExportDate.stableID(start: start, end: end),
                start: start,
                end: end,
                distanceM: metres,
                movingSec: end.timeIntervalSince(start),
                activeKcal: nil,
                avgHR: hr.isEmpty ? nil : hr.reduce(0, +) / Double(hr.count),
                maxHR: hr.max(),
                elevationGainM: nil,
                source: .watch
            )
        }
    }
}
