import Foundation

/// Source-neutral health data. Both the live HealthKit sync and the Apple Health
/// export importer produce a HealthSnapshot, and one writer turns it into SwiftData rows.
struct RawSample {
    var start: Date
    var end: Date
    var value: Double
}

enum SleepStage {
    case inBed, awake, asleepUnspecified, core, deep, rem

    var isAsleep: Bool {
        switch self {
        case .asleepUnspecified, .core, .deep, .rem: return true
        case .inBed, .awake: return false
        }
    }
}

struct RawSleep {
    var start: Date
    var end: Date
    var stage: SleepStage
    var fromWatch: Bool
}

struct RawRun {
    var id: UUID
    var start: Date
    var end: Date
    var distanceM: Double
    var movingSec: Double
    var activeKcal: Double?
    var avgHR: Double?
    var maxHR: Double?
    var elevationGainM: Double?
    var source: RunSource
}

struct HealthSnapshot {
    // Per-day totals, keyed by start of day.
    var steps: [Date: Double] = [:]
    var activeKcal: [Date: Double] = [:]
    var basalKcal: [Date: Double] = [:]
    var exerciseMin: [Date: Double] = [:]
    var walkRunM: [Date: Double] = [:]
    var restingHR: [Date: Double] = [:]

    // Overnight samples, assigned to days by the writer.
    var hrv: [RawSample] = []          // ms
    var respiratoryRate: [RawSample] = []  // breaths/min
    var spo2: [RawSample] = []         // percent, 0–100
    var wristTemp: [RawSample] = []    // °C
    var sleep: [RawSleep] = []

    var runs: [RawRun] = []

    /// Every day that has at least one value, so imports only touch days with data.
    func daysWithData(calendar: Calendar) -> Set<Date> {
        var days = Set<Date>()
        for dict in [steps, activeKcal, basalKcal, exerciseMin, walkRunM, restingHR] {
            days.formUnion(dict.keys)
        }
        for list in [hrv, respiratoryRate, spo2] {
            days.formUnion(list.map { calendar.startOfDay(for: $0.start.addingTimeInterval(6 * 3600)) })
        }
        days.formUnion(wristTemp.map { calendar.startOfDay(for: $0.end.addingTimeInterval(6 * 3600)) })
        days.formUnion(sleep.map { calendar.startOfDay(for: $0.end.addingTimeInterval(6 * 3600)) })
        return days
    }
}
