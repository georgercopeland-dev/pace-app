import AppIntents
import Foundation
import SwiftData

/// A Shortcuts action, "Log Morning Metrics", that a personal automation runs each morning.
/// The shortcut reads last night's values from Apple Health with Apple's own
/// "Find Health Samples" action and passes them in here, so the app gets fresh data
/// every day without the HealthKit entitlement. Any value can be left empty.
struct LogMorningMetricsIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Morning Metrics"
    static var description = IntentDescription("Saves last night's recovery and sleep data into Pace. Leave any value empty if it wasn't recorded.")
    static var openAppWhenRun = false

    @Parameter(title: "HRV (ms)") var hrv: Double?
    @Parameter(title: "Resting heart rate (bpm)") var restingHR: Double?
    @Parameter(title: "Respiratory rate (breaths/min)") var respiratoryRate: Double?
    @Parameter(title: "Blood oxygen (%)") var bloodOxygen: Double?
    @Parameter(title: "Wrist temperature (°C)") var wristTemperature: Double?
    @Parameter(title: "Time asleep (hours)") var asleepHours: Double?
    @Parameter(title: "Time in bed (hours)") var inBedHours: Double?
    @Parameter(title: "Core sleep (hours)") var coreHours: Double?
    @Parameter(title: "Deep sleep (hours)") var deepHours: Double?
    @Parameter(title: "REM sleep (hours)") var remHours: Double?
    @Parameter(title: "Awake (hours)") var awakeHours: Double?
    @Parameter(title: "Yesterday's steps") var yesterdaySteps: Double?
    @Parameter(title: "Yesterday's active energy (kcal)") var yesterdayActiveKcal: Double?
    @Parameter(title: "Yesterday's exercise minutes") var yesterdayExerciseMin: Double?

    static var parameterSummary: some ParameterSummary {
        Summary("Log morning metrics: HRV \(\.$hrv), resting HR \(\.$restingHR), asleep \(\.$asleepHours) h") {
            \.$respiratoryRate
            \.$bloodOxygen
            \.$wristTemperature
            \.$inBedHours
            \.$coreHours
            \.$deepHours
            \.$remHours
            \.$awakeHours
            \.$yesterdaySteps
            \.$yesterdayActiveKcal
            \.$yesterdayExerciseMin
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let context = Persistence.container.mainContext

        let row = Self.row(for: today, in: context)
        if let v = hrv { row.hrvSDNN = v }
        if let v = restingHR { row.restingHR = v }
        if let v = respiratoryRate { row.respiratoryRate = v }
        // Shortcuts may pass blood oxygen as 0.97 or 97.
        if let v = bloodOxygen { row.spo2 = v <= 1 ? v * 100 : v }
        if let v = wristTemperature { row.wristTempC = v }
        if let v = asleepHours { row.sleepAsleepMin = v * 60 }
        if let v = inBedHours { row.sleepInBedMin = v * 60 }
        if let v = coreHours { row.sleepCoreMin = v * 60 }
        if let v = deepHours { row.sleepDeepMin = v * 60 }
        if let v = remHours { row.sleepREMMin = v * 60 }
        if let v = awakeHours { row.sleepAwakeMin = v * 60 }
        // If only stages were given, derive time asleep from them.
        if asleepHours == nil, row.sleepAsleepMin == nil, row.hasSleepStages {
            row.sleepAsleepMin = (row.sleepCoreMin ?? 0) + (row.sleepDeepMin ?? 0) + (row.sleepREMMin ?? 0)
        }
        row.updatedAt = .now

        if yesterdaySteps != nil || yesterdayActiveKcal != nil || yesterdayExerciseMin != nil {
            let prev = Self.row(for: yesterday, in: context)
            if let v = yesterdaySteps { prev.steps = v }
            if let v = yesterdayActiveKcal { prev.activeKcal = v }
            if let v = yesterdayExerciseMin { prev.exerciseMin = v }
            prev.updatedAt = .now
        }

        try context.save()

        var parts: [String] = []
        if let v = row.hrvSDNN { parts.append("HRV \(Int(v.rounded())) ms") }
        if let v = row.restingHR { parts.append("RHR \(Int(v.rounded()))") }
        if let v = row.sleepAsleepMin { parts.append("sleep \(Fmt.hoursMinutes(v))") }
        let summary = parts.isEmpty ? "no values" : parts.joined(separator: ", ")
        var message = "Saved to Pace: \(summary)."
        let history = (try? context.fetch(FetchDescriptor<DailyMetrics>())) ?? []
        let need = UserSettings.current(in: context).sleepNeedMin
        if let recovery = RecoveryEngine.score(for: today, history: history.map(RecoveryInputs.init), sleepNeedMin: need) {
            message += " Recovery \(recovery.score)%: \(recovery.zone.title.lowercased())."
        }
        return .result(dialog: IntentDialog(stringLiteral: message))
    }

    @MainActor
    private static func row(for day: Date, in context: ModelContext) -> DailyMetrics {
        let descriptor = FetchDescriptor<DailyMetrics>(predicate: #Predicate { $0.day == day })
        if let existing = try? context.fetch(descriptor).first { return existing }
        let row = DailyMetrics(day: day)
        context.insert(row)
        return row
    }
}

struct PaceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogMorningMetricsIntent(),
            phrases: ["Log morning metrics in \(.applicationName)"],
            shortTitle: "Log Morning Metrics",
            systemImageName: "heart.text.square"
        )
        AppShortcut(
            intent: LogWatchRunsIntent(),
            phrases: ["Log Watch runs in \(.applicationName)"],
            shortTitle: "Log Watch Runs",
            systemImageName: "figure.run"
        )
    }
}
