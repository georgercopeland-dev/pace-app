import Foundation

/// Display helpers. All units are metric (km, min/km, kcal, °C).
enum Fmt {
    /// Seconds per km -> "5:30".
    static func pace(_ secondsPerKm: Double?) -> String {
        guard let s = secondsPerKm, s.isFinite, s > 0, s < 60 * 60 else { return "--:--" }
        let total = Int(s.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Seconds -> "1:02:03" or "12:34".
    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let t = Int(seconds.rounded())
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Metres -> "5.02".
    static func km(_ metres: Double, digits: Int = 2) -> String {
        String(format: "%.\(digits)f", metres / 1000)
    }

    /// Minutes -> "7h 32m".
    static func hoursMinutes(_ minutes: Double?) -> String {
        guard let m = minutes, m.isFinite, m > 0 else { return "--" }
        let t = Int(m.rounded())
        return t >= 60 ? "\(t / 60)h \(String(format: "%02d", t % 60))m" : "\(t)m"
    }

    static func number(_ value: Double?, digits: Int = 0) -> String {
        guard let v = value, v.isFinite else { return "--" }
        return String(format: "%.\(digits)f", v)
    }

    static func signed(_ value: Double, digits: Int = 0) -> String {
        let s = String(format: "%.\(digits)f", abs(value))
        return value >= 0 ? "+\(s)" : "−\(s)"
    }
}

extension Calendar {
    /// Start of the calendar day in the device's time zone (New Zealand for George).
    func day(_ date: Date) -> Date { startOfDay(for: date) }
}
