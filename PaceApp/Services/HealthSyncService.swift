import Combine
import Foundation
import HealthKit
import SwiftData

/// Live Apple Health sync. This needs the HealthKit entitlement, which Apple only
/// grants to paid Developer Program teams. On a free, sideloaded install every query
/// fails and the app uses the export import and the morning Shortcut instead.
final class HealthSyncService: ObservableObject {
    @Published private(set) var isSyncing = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var lastError: String?

    private let health: HealthService
    private var store: HKHealthStore { health.store }
    private let calendar = Calendar.current

    init(health: HealthService = .shared) {
        self.health = health
        self.lastSync = UserDefaults.standard.object(forKey: "lastHealthSync") as? Date
    }

    /// Syncs the last `days` days of daily metrics and the last year of runs.
    @MainActor
    func sync(context: ModelContext, days: Int = 60) async {
        guard health.isAvailable, !isSyncing else { return }
        isSyncing = true
        lastError = nil
        defer { isSyncing = false }

        let today = calendar.startOfDay(for: .now)
        guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: today),
              let end = calendar.date(byAdding: .day, value: 1, to: today),
              let overnightStart = calendar.date(byAdding: .hour, value: -30, to: start),
              let yearAgo = calendar.date(byAdding: .year, value: -1, to: today)
        else { return }

        async let steps = dailyStatistic(.stepCount, unit: HealthUnits.count, option: .cumulativeSum, start: start, end: end)
        async let active = dailyStatistic(.activeEnergyBurned, unit: HealthUnits.kcal, option: .cumulativeSum, start: start, end: end)
        async let basal = dailyStatistic(.basalEnergyBurned, unit: HealthUnits.kcal, option: .cumulativeSum, start: start, end: end)
        async let exercise = dailyStatistic(.appleExerciseTime, unit: HealthUnits.minutes, option: .cumulativeSum, start: start, end: end)
        async let distance = dailyStatistic(.distanceWalkingRunning, unit: HealthUnits.metres, option: .cumulativeSum, start: start, end: end)
        async let resting = dailyStatistic(.restingHeartRate, unit: HealthUnits.bpm, option: .discreteAverage, start: start, end: end)
        async let hrv = quantitySamples(.heartRateVariabilitySDNN, unit: HealthUnits.ms, start: overnightStart, end: end)
        async let resp = quantitySamples(.respiratoryRate, unit: HealthUnits.bpm, start: overnightStart, end: end)
        async let oxygen = quantitySamples(.oxygenSaturation, unit: HealthUnits.percent, start: overnightStart, end: end)
        async let temp = quantitySamples(.appleSleepingWristTemperature, unit: HealthUnits.celsius, start: overnightStart, end: end)
        async let sleep = sleepSamples(start: overnightStart, end: end)
        async let runs = runWorkouts(since: yearAgo)

        var snapshot = HealthSnapshot()
        snapshot.steps = await steps
        snapshot.activeKcal = await active
        snapshot.basalKcal = await basal
        snapshot.exerciseMin = await exercise
        snapshot.walkRunM = await distance
        snapshot.restingHR = await resting
        snapshot.hrv = await hrv
        snapshot.respiratoryRate = await resp
        snapshot.spo2 = (await oxygen).map { RawSample(start: $0.start, end: $0.end, value: $0.value * 100) }
        snapshot.wristTemp = await temp
        snapshot.sleep = await sleep
        snapshot.runs = await runs

        var allDays = Set<Date>()
        var day = start
        while day < end {
            allDays.insert(day)
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }

        do {
            try DailyMetricsWriter.apply(snapshot, days: allDays, context: context, calendar: calendar)
            lastSync = .now
            UserDefaults.standard.set(lastSync, forKey: "lastHealthSync")
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Queries

    private func dailyStatistic(_ id: HKQuantityTypeIdentifier, unit: HKUnit, option: HKStatisticsOptions,
                                start: Date, end: Date) async -> [Date: Double] {
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: option,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1)
        )
        guard let collection = try? await descriptor.result(for: store) else { return [:] }
        var out: [Date: Double] = [:]
        for stats in collection.statistics() {
            let quantity = option.contains(.cumulativeSum) ? stats.sumQuantity() : stats.averageQuantity()
            if let quantity {
                out[calendar.startOfDay(for: stats.startDate)] = quantity.doubleValue(for: unit)
            }
        }
        return out
    }

    private func quantitySamples(_ id: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date) async -> [RawSample] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let samples = (try? await descriptor.result(for: store)) ?? []
        return samples.map { RawSample(start: $0.startDate, end: $0.endDate, value: $0.quantity.doubleValue(for: unit)) }
    }

    private func sleepSamples(start: Date, end: Date) async -> [RawSleep] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let samples = (try? await descriptor.result(for: store)) ?? []
        return samples.compactMap { sample in
            guard let stage = Self.stage(sample.value) else { return nil }
            return RawSleep(start: sample.startDate, end: sample.endDate, stage: stage,
                            fromWatch: sample.sourceRevision.productType?.hasPrefix("Watch") == true)
        }
    }

    private static func stage(_ raw: Int) -> SleepStage? {
        switch HKCategoryValueSleepAnalysis(rawValue: raw) {
        case .inBed: return .inBed
        case .awake: return .awake
        case .asleepUnspecified: return .asleepUnspecified
        case .asleepCore: return .core
        case .asleepDeep: return .deep
        case .asleepREM: return .rem
        default: return nil
        }
    }

    private func runWorkouts(since: Date) async -> [RawRun] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .running),
            HKQuery.predicateForSamples(withStart: since, end: nil),
        ])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )
        let workouts = (try? await descriptor.result(for: store)) ?? []
        return workouts.map { workout in
            let hr = workout.statistics(for: HKQuantityType(.heartRate))
            let source: RunSource
            if workout.sourceRevision.productType?.hasPrefix("Watch") == true {
                source = .watch
            } else if workout.sourceRevision.source.bundleIdentifier == Bundle.main.bundleIdentifier {
                source = .phone
            } else {
                source = .other
            }
            return RawRun(
                id: workout.uuid,
                start: workout.startDate,
                end: workout.endDate,
                distanceM: workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?
                    .sumQuantity()?.doubleValue(for: HealthUnits.metres) ?? 0,
                movingSec: workout.duration,
                activeKcal: workout.statistics(for: HKQuantityType(.activeEnergyBurned))?
                    .sumQuantity()?.doubleValue(for: HealthUnits.kcal),
                avgHR: hr?.averageQuantity()?.doubleValue(for: HealthUnits.bpm),
                maxHR: hr?.maximumQuantity()?.doubleValue(for: HealthUnits.bpm),
                elevationGainM: (workout.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?
                    .doubleValue(for: HealthUnits.metres),
                source: source
            )
        }
    }
}
