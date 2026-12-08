import Foundation

/// Personal baseline statistics for one metric, from the user's own history only.
struct Baseline: Equatable {
    let count: Int
    let mean: Double
    let standardDeviation: Double

    /// Number of nights needed before the baseline is used for a provisional score.
    static let provisionalNights = 14
    /// Number of nights after which the baseline is treated as calibrated.
    static let calibratedNights = 28

    var isProvisional: Bool { count < Self.calibratedNights }
    var isUsable: Bool { count >= Self.provisionalNights && standardDeviation > 0 }

    /// Builds a baseline from values, ignoring missing ones. Returns nil with fewer than 2 values.
    init?(_ values: [Double?]) {
        let v = values.compactMap { $0 }.filter { $0.isFinite }
        guard v.count >= 2 else { return nil }
        let mean = v.reduce(0, +) / Double(v.count)
        let variance = v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(v.count - 1)
        self.count = v.count
        self.mean = mean
        self.standardDeviation = variance.squareRoot()
    }

    /// Standard score of a value against this baseline.
    func z(_ value: Double) -> Double {
        guard standardDeviation > 0 else { return 0 }
        return (value - mean) / standardDeviation
    }

    /// Normal range shown in the UI: mean ± 1 standard deviation.
    var normalRange: ClosedRange<Double> {
        (mean - standardDeviation)...(mean + standardDeviation)
    }
}
