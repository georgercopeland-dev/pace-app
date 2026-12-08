import Foundation

/// One night's recovery inputs, copied out of DailyMetrics so the maths is plain Swift.
struct RecoveryInputs {
    let day: Date
    let hrv: Double?
    let restingHR: Double?
    let respiratoryRate: Double?
    let asleepMin: Double?
    let wristTempC: Double?
    let spo2: Double?

    init(_ m: DailyMetrics) {
        day = m.day
        hrv = m.hrvSDNN
        restingHR = m.restingHR
        respiratoryRate = m.respiratoryRate
        asleepMin = m.sleepAsleepMin
        wristTempC = m.wristTempC
        spo2 = m.spo2
    }
}

enum RecoveryZone: String {
    case green, yellow, red

    init(score: Int) {
        switch score {
        case 67...: self = .green
        case 34...66: self = .yellow
        default: self = .red
        }
    }

    var title: String {
        switch self {
        case .green: return "Ready to push"
        case .yellow: return "Moderate"
        case .red: return "Take it easy"
        }
    }

    var advice: String {
        switch self {
        case .green: return "Your body is recovered. A good day for intervals, tempo or a long run."
        case .yellow: return "Partly recovered. Steady running is fine; keep hard efforts short."
        case .red: return "Your body is under strain. Rest, walk or an easy recovery jog."
        }
    }
}

struct RecoveryComponent: Identifiable {
    let name: String
    let weight: Double
    let value: Double
    let unit: String
    let digits: Int
    /// Standard score where positive is always "better for recovery".
    let z: Double
    /// 0–100 sub-score.
    let subScore: Double
    let explanation: String
    var id: String { name }
}

struct RecoveryFlag: Identifiable {
    let title: String
    let detail: String
    var id: String { title }
}

struct RecoveryResult {
    let day: Date
    let score: Int
    let zone: RecoveryZone
    let components: [RecoveryComponent]
    let flags: [RecoveryFlag]
    /// Nights in the baseline window with both HRV and resting heart rate.
    let baselineNights: Int
    var isProvisional: Bool { baselineNights < Baseline.calibratedNights }
}

/// Personal-baseline recovery score.
///
/// For each metric: z = (today − your 30-day mean) / your 30-day SD (HRV on a log scale),
/// flipped so higher is better. Sub-score = 100 / (1 + e^−(1.5z + 0.4)), so a normal night
/// scores about 60. Weights: HRV 40%, resting HR 25%, sleep 25%, respiratory rate 10%,
/// renormalised over the metrics that exist that night. Wrist temperature and blood oxygen
/// never change the score; they raise flags. HRV and resting HR are both required.
/// A wellness estimate, not a medical measurement.
enum RecoveryEngine {
    static let windowDays = 30

    static func subScore(_ z: Double) -> Double {
        100 / (1 + exp(-(1.5 * z + 0.4)))
    }

    /// Score for `day`, using only nights before it as the baseline.
    /// `history` may be in any order and may include days after `day`.
    static func score(for day: Date, history: [RecoveryInputs], sleepNeedMin: Double,
                      calendar: Calendar = .current) -> RecoveryResult? {
        let dayStart = calendar.startOfDay(for: day)
        guard let today = history.first(where: { calendar.isDate($0.day, inSameDayAs: dayStart) }),
              let hrv = today.hrv, hrv > 0, let rhr = today.restingHR,
              let windowStart = calendar.date(byAdding: .day, value: -windowDays, to: dayStart) else { return nil }

        let window = history.filter { $0.day >= windowStart && $0.day < dayStart }
        let paired = window.filter { $0.hrv != nil && $0.restingHR != nil }.count
        guard paired >= Baseline.provisionalNights,
              let hrvBase = Baseline(window.map { $0.hrv.flatMap { $0 > 0 ? log($0) : nil } }), hrvBase.isUsable,
              let rhrBase = Baseline(window.map(\.restingHR)), rhrBase.isUsable else { return nil }

        var parts: [RecoveryComponent] = []

        // HRV (log scale; higher is better)
        let hrvZ = hrvBase.z(log(hrv))
        let hrvNormal = exp(hrvBase.mean)
        parts.append(RecoveryComponent(
            name: "HRV", weight: 0.40, value: hrv, unit: "ms", digits: 0, z: hrvZ, subScore: subScore(hrvZ),
            explanation: relative(hrv, to: hrvNormal, higherIsBetter: true, unit: "ms", digits: 0)))

        // Resting heart rate (lower is better)
        let rhrZ = -rhrBase.z(rhr)
        parts.append(RecoveryComponent(
            name: "Resting HR", weight: 0.25, value: rhr, unit: "bpm", digits: 0, z: rhrZ, subScore: subScore(rhrZ),
            explanation: relative(rhr, to: rhrBase.mean, higherIsBetter: false, unit: "bpm", digits: 0)))

        // Sleep against your need; spread from your own nights, at least 30 minutes.
        if let asleep = today.asleepMin, asleep > 0 {
            let spread = max(30, Baseline(window.map(\.asleepMin))?.standardDeviation ?? 45)
            let z = max(-3, min(2, (asleep - sleepNeedMin) / spread))
            let pct = Int((asleep / sleepNeedMin * 100).rounded())
            parts.append(RecoveryComponent(
                name: "Sleep", weight: 0.25, value: asleep / 60, unit: "h", digits: 1, z: z, subScore: subScore(z),
                explanation: "\(Fmt.hoursMinutes(asleep)) asleep, \(pct)% of your \(Fmt.hoursMinutes(sleepNeedMin)) need"))
        }

        // Respiratory rate (a rise above normal is a warning sign)
        if let rr = today.respiratoryRate, let rrBase = Baseline(window.map(\.respiratoryRate)), rrBase.isUsable {
            let z = -max(0, rrBase.z(rr)) // only penalise rises; a low rate is not "extra" recovery
            parts.append(RecoveryComponent(
                name: "Respiratory rate", weight: 0.10, value: rr, unit: "/min", digits: 1, z: z, subScore: subScore(z),
                explanation: relative(rr, to: rrBase.mean, higherIsBetter: false, unit: "/min", digits: 1)))
        }

        let totalWeight = parts.reduce(0) { $0 + $1.weight }
        let raw = parts.reduce(0) { $0 + $1.subScore * $1.weight } / totalWeight
        let score = Int(max(1, min(99, raw.rounded())))

        return RecoveryResult(day: dayStart, score: score, zone: RecoveryZone(score: score),
                              components: parts, flags: flags(today: today, window: window), baselineNights: paired)
    }

    /// Scores for every day in the last `days` days that has enough data.
    static func history(days: Int, metrics: [DailyMetrics], sleepNeedMin: Double,
                        calendar: Calendar = .current) -> [RecoveryResult] {
        let inputs = metrics.map(RecoveryInputs.init)
        let today = calendar.startOfDay(for: .now)
        return (0..<days).reversed().compactMap { offset in
            guard let d = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return score(for: d, history: inputs, sleepNeedMin: sleepNeedMin, calendar: calendar)
        }
    }

    private static func flags(today: RecoveryInputs, window: [RecoveryInputs]) -> [RecoveryFlag] {
        var out: [RecoveryFlag] = []
        if let t = today.wristTempC, let base = Baseline(window.map(\.wristTempC)), base.count >= 7 {
            let diff = t - base.mean
            if diff >= 0.5 {
                out.append(RecoveryFlag(title: "Wrist temperature up",
                                        detail: "\(Fmt.signed(diff, digits: 1)) °C above your normal. This can come before illness, or follow alcohol or a hot room."))
            }
        }
        if let s = today.spo2 {
            let low = s < 94 || (Baseline(window.map(\.spo2)).map { $0.isUsable && $0.z(s) < -2 } ?? false)
            if low {
                out.append(RecoveryFlag(title: "Blood oxygen low",
                                        detail: "\(Fmt.number(s, digits: 0))% overnight, lower than usual for you. Watch readings vary; check again tomorrow."))
            }
        }
        if let rr = today.respiratoryRate, let base = Baseline(window.map(\.respiratoryRate)), base.isUsable, base.z(rr) > 2 {
            out.append(RecoveryFlag(title: "Breathing rate up",
                                    detail: "\(Fmt.number(rr, digits: 1)) breaths/min, well above your normal \(Fmt.number(base.mean, digits: 1))."))
        }
        return out
    }

    private static func relative(_ value: Double, to normal: Double, higherIsBetter: Bool, unit: String, digits: Int) -> String {
        guard normal > 0 else { return "\(Fmt.number(value, digits: digits)) \(unit)" }
        let pct = (value - normal) / normal * 100
        let v = "\(Fmt.number(value, digits: digits)) \(unit)"
        if abs(pct) < 3 { return "\(v), right at your normal" }
        let direction = pct > 0 ? "above" : "below"
        return "\(v), \(Int(abs(pct).rounded()))% \(direction) your normal \(Fmt.number(normal, digits: digits))"
    }
}
