import Foundation

/// One night of sleep, keyed to the day you woke up.
struct SleepNight {
    var start: Date
    var end: Date
    var asleepMin: Double
    var inBedMin: Double
    var coreMin: Double?
    var deepMin: Double?
    var remMin: Double?
    var awakeMin: Double?
}

enum SleepAggregator {
    /// Groups sleep samples into nights. A sample belongs to day D when it ends
    /// between 18:00 on D-1 and 18:00 on D. Watch samples are preferred because
    /// they carry stages; other sources are merged so overlaps are not double counted.
    static func nights(from samples: [RawSleep], calendar: Calendar) -> [Date: SleepNight] {
        let grouped = Dictionary(grouping: samples) { sample in
            calendar.startOfDay(for: sample.end.addingTimeInterval(6 * 3600))
        }

        var out: [Date: SleepNight] = [:]
        for (day, daySamples) in grouped {
            let watch = daySamples.filter(\.fromWatch)
            let chosen = watch.contains(where: { $0.stage.isAsleep }) ? watch : daySamples

            let asleep = chosen.filter { $0.stage.isAsleep }
            guard let first = asleep.map(\.start).min(), let last = asleep.map(\.end).max() else { continue }

            let asleepMin = unionMinutes(asleep)
            let inBedMin = max(unionMinutes(chosen), asleepMin)

            func minutes(_ stage: SleepStage) -> Double {
                chosen.filter { $0.stage == stage }
                    .reduce(0) { $0 + $1.end.timeIntervalSince($1.start) / 60 }
            }
            let core = minutes(.core), deep = minutes(.deep), rem = minutes(.rem)
            let hasStages = core + deep + rem > 0
            let awake = minutes(.awake)

            out[day] = SleepNight(
                start: first,
                end: last,
                asleepMin: asleepMin,
                inBedMin: inBedMin,
                coreMin: hasStages ? core : nil,
                deepMin: hasStages ? deep : nil,
                remMin: hasStages ? rem : nil,
                awakeMin: (hasStages || awake > 0) ? awake : nil
            )
        }
        return out
    }

    /// Total minutes covered by the samples, with overlaps counted once.
    static func unionMinutes(_ samples: [RawSleep]) -> Double {
        let intervals = samples.map { (start: $0.start, end: $0.end) }.sorted { $0.start < $1.start }
        var total: TimeInterval = 0
        var current: (start: Date, end: Date)?
        for interval in intervals {
            if let c = current, interval.start <= c.end {
                current = (c.start, max(c.end, interval.end))
            } else {
                if let c = current { total += c.end.timeIntervalSince(c.start) }
                current = interval
            }
        }
        if let c = current { total += c.end.timeIntervalSince(c.start) }
        return total / 60
    }
}
