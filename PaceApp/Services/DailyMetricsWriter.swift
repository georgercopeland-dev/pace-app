import Foundation
import SwiftData

/// Turns a HealthSnapshot into DailyMetrics and RunRecord rows.
/// A value is only written when the snapshot has one, so a partial source
/// (for example a morning Shortcut) never erases data that came from an export.
enum DailyMetricsWriter {
    @MainActor
    static func apply(_ snapshot: HealthSnapshot, days: Set<Date>, context: ModelContext, calendar: Calendar = .current) throws {
        guard !days.isEmpty || !snapshot.runs.isEmpty else { return }

        let nights = SleepAggregator.nights(from: snapshot.sleep, calendar: calendar)

        if let earliest = days.min() {
            let existing = (try? context.fetch(FetchDescriptor<DailyMetrics>(predicate: #Predicate { $0.day >= earliest }))) ?? []
            var rows = Dictionary(existing.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })

            for day in days.sorted() {
                let row: DailyMetrics
                if let found = rows[day] {
                    row = found
                } else {
                    row = DailyMetrics(day: day)
                    context.insert(row)
                    rows[day] = row
                }

                set(&row.steps, snapshot.steps[day])
                set(&row.activeKcal, snapshot.activeKcal[day])
                set(&row.basalKcal, snapshot.basalKcal[day])
                set(&row.exerciseMin, snapshot.exerciseMin[day])
                set(&row.walkRunKm, snapshot.walkRunM[day].map { $0 / 1000 })
                set(&row.restingHR, snapshot.restingHR[day])

                let night = nights[day]
                if let night {
                    row.sleepAsleepMin = night.asleepMin
                    row.sleepInBedMin = night.inBedMin
                    row.sleepCoreMin = night.coreMin
                    row.sleepDeepMin = night.deepMin
                    row.sleepREMMin = night.remMin
                    row.sleepAwakeMin = night.awakeMin
                    row.sleepStart = night.start
                    row.sleepEnd = night.end
                }

                // Overnight window: the main sleep if recorded, otherwise 20:00 the evening before to 10:00.
                let windowStart = night?.start ?? calendar.date(byAdding: .hour, value: -4, to: day)!
                let windowEnd = night?.end ?? calendar.date(byAdding: .hour, value: 10, to: day)!
                set(&row.hrvSDNN, mean(snapshot.hrv, from: windowStart, to: windowEnd))
                set(&row.respiratoryRate, mean(snapshot.respiratoryRate, from: windowStart, to: windowEnd))
                set(&row.spo2, mean(snapshot.spo2, from: windowStart, to: windowEnd))

                // Apple writes one wrist temperature sample per night; take the one ending on this wake day.
                let dayStart = calendar.date(byAdding: .hour, value: -6, to: day)!
                let dayEnd = calendar.date(byAdding: .hour, value: 18, to: day)!
                set(&row.wristTempC, mean(snapshot.wristTemp, from: dayStart, to: dayEnd, useEnd: true))

                row.updatedAt = .now
            }
        }

        try upsertRuns(snapshot.runs, context: context)
        try context.save()
    }

    @MainActor
    private static func upsertRuns(_ runs: [RawRun], context: ModelContext) throws {
        guard !runs.isEmpty else { return }
        let existing = try context.fetch(FetchDescriptor<RunRecord>())
        var byID = Dictionary(existing.map { ($0.healthKitID, $0) }, uniquingKeysWith: { first, _ in first })
        var all = existing

        for raw in runs {
            // Match by ID, or by start time so an export and a live sync don't create twins.
            let match = byID[raw.id] ?? all.first { abs($0.start.timeIntervalSince(raw.start)) < 60 }
            let run: RunRecord
            if let match {
                run = match
            } else {
                run = RunRecord(healthKitID: raw.id, start: raw.start, end: raw.end,
                                distanceM: raw.distanceM, movingSec: raw.movingSec, source: raw.source)
                context.insert(run)
                byID[raw.id] = run
                all.append(run)
            }
            run.end = raw.end
            run.distanceM = raw.distanceM
            run.movingSec = raw.movingSec
            if let v = raw.activeKcal { run.activeKcal = v }
            if let v = raw.avgHR { run.avgHR = v }
            if let v = raw.maxHR { run.maxHR = v }
            if let v = raw.elevationGainM { run.elevationGainM = v }
        }
    }

    private static func set(_ field: inout Double?, _ value: Double?) {
        if let value, value.isFinite { field = value }
    }

    private static func mean(_ samples: [RawSample], from: Date, to: Date, useEnd: Bool = false) -> Double? {
        let values = samples.filter {
            let t = useEnd ? $0.end : $0.start
            return t >= from && t <= to
        }.map(\.value)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
}
