import Foundation
import SwiftData

/// One row per calendar day. Overnight metrics belong to the morning you woke up
/// (sleep that ends between 18:00 the previous day and 18:00 this day).
/// Every metric is optional: missing means unavailable, never zero.
@Model
final class DailyMetrics {
    @Attribute(.unique) var day: Date

    // Overnight recovery inputs
    var hrvSDNN: Double?          // ms, mean of samples in the sleep window
    var restingHR: Double?        // bpm, Apple's daily resting heart rate
    var respiratoryRate: Double?  // breaths/min, sleep window
    var wristTempC: Double?       // °C, Apple's sleeping wrist temperature (Series 8 / Ultra and later)
    var spo2: Double?             // %, sleep window

    // Sleep (minutes)
    var sleepAsleepMin: Double?
    var sleepInBedMin: Double?
    var sleepCoreMin: Double?
    var sleepDeepMin: Double?
    var sleepREMMin: Double?
    var sleepAwakeMin: Double?
    var sleepStart: Date?
    var sleepEnd: Date?

    // Daily activity
    var steps: Double?
    var activeKcal: Double?
    var basalKcal: Double?
    var exerciseMin: Double?
    var walkRunKm: Double?

    var updatedAt: Date

    init(day: Date) {
        self.day = day
        self.updatedAt = .now
    }

    var totalKcal: Double? {
        switch (activeKcal, basalKcal) {
        case let (a?, b?): return a + b
        case let (a?, nil): return a
        default: return nil
        }
    }

    var hasSleepStages: Bool {
        (sleepCoreMin ?? 0) + (sleepDeepMin ?? 0) + (sleepREMMin ?? 0) > 0
    }
}
