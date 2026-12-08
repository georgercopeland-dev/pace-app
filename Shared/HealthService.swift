import Combine
import Foundation
import HealthKit

enum HealthError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        switch self {
        case .unavailable: return "Apple Health is not available on this device."
        }
    }
}

/// The HealthKit types the app reads and writes. Every metric is optional:
/// a type the user denies, or that their Watch model can't measure, simply has no samples.
enum HealthTypes {
    static let quantityReads: [HKQuantityTypeIdentifier] = [
        .heartRate,
        .restingHeartRate,
        .heartRateVariabilitySDNN,
        .activeEnergyBurned,
        .basalEnergyBurned,
        .appleExerciseTime,
        .distanceWalkingRunning,
        .stepCount,
        .respiratoryRate,
        .oxygenSaturation,
        .appleSleepingWristTemperature,
        .vo2Max,
        .runningSpeed,
    ]

    static var read: Set<HKObjectType> {
        var set = Set<HKObjectType>(quantityReads.map { HKQuantityType($0) as HKObjectType })
        set.insert(HKCategoryType(.sleepAnalysis))
        set.insert(HKObjectType.workoutType())
        set.insert(HKSeriesType.workoutRoute())
        set.insert(HKCharacteristicType(.dateOfBirth))
        return set
    }

    /// Written by the workout builder when a run is saved (Phase 2).
    static var share: Set<HKSampleType> {
        [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.heartRate),
        ]
    }
}

enum HealthUnits {
    static let bpm = HKUnit.count().unitDivided(by: .minute())
    static let ms = HKUnit.secondUnit(with: .milli)
    static let kcal = HKUnit.kilocalorie()
    static let minutes = HKUnit.minute()
    static let metres = HKUnit.meter()
    static let count = HKUnit.count()
    static let percent = HKUnit.percent()
    static let celsius = HKUnit.degreeCelsius()
}

/// Thin wrapper around HKHealthStore used by both the iPhone and the Watch.
final class HealthService: ObservableObject {
    static let shared = HealthService()

    let store = HKHealthStore()
    @Published private(set) var hasRequestedAccess: Bool

    private static let requestedKey = "healthAccessRequested"

    init() {
        hasRequestedAccess = UserDefaults.standard.bool(forKey: Self.requestedKey)
    }

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Shows Apple's Health permission sheet. HealthKit never reveals whether
    /// read access was granted (for privacy), so the app checks for data instead.
    func requestAccess() async throws {
        guard isAvailable else { throw HealthError.unavailable }
        try await store.requestAuthorization(toShare: HealthTypes.share, read: HealthTypes.read)
        UserDefaults.standard.set(true, forKey: Self.requestedKey)
        await MainActor.run { self.hasRequestedAccess = true }
    }

    /// True when the permission sheet still has unanswered types (for example after an update adds one).
    func needsAccessPrompt() async -> Bool {
        guard isAvailable else { return false }
        let status = try? await store.statusForAuthorizationRequest(toShare: HealthTypes.share, read: HealthTypes.read)
        return status == .shouldRequest
    }

    // MARK: Simple reads used by both apps

    /// Most recent sample of a quantity type, with its date.
    func latest(_ id: HKQuantityTypeIdentifier, unit: HKUnit, since: Date? = nil) async -> (value: Double, date: Date)? {
        let predicate = since.map { HKQuery.predicateForSamples(withStart: $0, end: nil) }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        guard let sample = try? await descriptor.result(for: store).first else { return nil }
        return (sample.quantity.doubleValue(for: unit), sample.endDate)
    }

    /// Cumulative total since midnight today (steps, active energy, distance, exercise minutes).
    func todayTotal(_ id: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double? {
        let start = Calendar.current.startOfDay(for: .now)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
            options: .cumulativeSum
        )
        guard let stats = try? await descriptor.result(for: store) else { return nil }
        return stats?.sumQuantity()?.doubleValue(for: unit)
    }

    /// Age from the Health profile, used for a default maximum heart rate.
    func age() -> Int? {
        guard let dob = try? store.dateOfBirthComponents(), let birth = Calendar.current.date(from: dob) else { return nil }
        return Calendar.current.dateComponents([.year], from: birth, to: .now).year
    }
}
