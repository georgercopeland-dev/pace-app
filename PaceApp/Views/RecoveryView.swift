import Charts
import SwiftData
import SwiftUI

/// Phase 1: shows the personal baselines being learned. The daily score arrives in Phase 3,
/// and is labelled provisional until there are 14 nights of HRV and resting heart rate.
struct RecoveryView: View {
    @Query(sort: \DailyMetrics.day, order: .reverse) private var days: [DailyMetrics]

    private var history: [DailyMetrics] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Calendar.current.startOfDay(for: .now))!
        return days.filter { $0.day >= cutoff }
    }

    private var hrvNights: Int { history.filter { $0.hrvSDNN != nil }.count }
    private var rhrNights: Int { history.filter { $0.restingHR != nil }.count }
    private var calibrationNights: Int { min(hrvNights, rhrNights) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Panel {
                        VStack(spacing: 14) {
                            Ring(progress: Double(calibrationNights) / Double(Baseline.provisionalNights), color: Theme.amber, lineWidth: 18) {
                                VStack(spacing: 2) {
                                    Text("\(min(calibrationNights, Baseline.provisionalNights))")
                                        .font(Theme.number(56))
                                    Text("OF \(Baseline.provisionalNights) NIGHTS")
                                        .font(Theme.label(11)).tracking(1).foregroundStyle(Theme.secondaryText)
                                }
                            }
                            .frame(width: 200, height: 200)
                            .padding(.top, 8)

                            Text(calibrationNights >= Baseline.provisionalNights ? "BASELINE READY" : "LEARNING YOUR BASELINE")
                                .font(Theme.label(15)).tracking(1.5).foregroundStyle(Theme.amber)
                            Text("Your score will compare each night with your own last 30 days, never with population averages. It needs 14 nights with both HRV and resting heart rate, and becomes fully calibrated at 28.")
                                .font(.footnote).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                            ComingInPhase(phase: 3, text: "Daily recovery score and explanations")
                        }
                        .frame(maxWidth: .infinity)
                    }

                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Your baselines", trailing: "last 30 days")
                            BaselineRow(name: "HRV", unit: "ms", digits: 0, values: history.map(\.hrvSDNN), latest: days.first(where: { $0.hrvSDNN != nil })?.hrvSDNN)
                            BaselineRow(name: "Resting HR", unit: "bpm", digits: 0, values: history.map(\.restingHR), latest: days.first(where: { $0.restingHR != nil })?.restingHR)
                            BaselineRow(name: "Respiratory rate", unit: "/min", digits: 1, values: history.map(\.respiratoryRate), latest: days.first(where: { $0.respiratoryRate != nil })?.respiratoryRate)
                            BaselineRow(name: "Wrist temperature", unit: "°C", digits: 2, values: history.map(\.wristTempC), latest: days.first(where: { $0.wristTempC != nil })?.wristTempC)
                            BaselineRow(name: "Blood oxygen", unit: "%", digits: 1, values: history.map(\.spo2), latest: days.first(where: { $0.spo2 != nil })?.spo2)
                        }
                    }

                    TrendChart(title: "HRV", unit: "ms", points: history.compactMap { d in d.hrvSDNN.map { (d.day, $0) } }, color: Theme.gold)
                    TrendChart(title: "Resting heart rate", unit: "bpm", points: history.compactMap { d in d.restingHR.map { (d.day, $0) } }, color: Theme.signalRed)
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Recovery")
        }
    }
}

struct BaselineRow: View {
    let name: String
    let unit: String
    let digits: Int
    let values: [Double?]
    let latest: Double?

    var body: some View {
        let baseline = Baseline(values)
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.subheadline.weight(.semibold))
                if let b = baseline {
                    Text("Normal \(Fmt.number(b.normalRange.lowerBound, digits: digits))–\(Fmt.number(b.normalRange.upperBound, digits: digits)) \(unit) · \(b.count) nights")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                } else {
                    Text(values.allSatisfy { $0 == nil } ? "Not recorded" : "Collecting")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
            }
            Spacer()
            Text(latest.map { Fmt.number($0, digits: digits) } ?? "--")
                .font(Theme.number(20, weight: .bold))
            Text(unit).font(.caption).foregroundStyle(Theme.secondaryText)
        }
        .padding(.vertical, 2)
    }
}

/// Daily values with the personal mean as a dashed line and ±1 SD as a band.
struct TrendChart: View {
    let title: String
    let unit: String
    let points: [(Date, Double)]
    let color: Color

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(text: title, trailing: unit)
                if points.count < 2 {
                    EmptyHint(text: "Not enough nights recorded yet.")
                } else {
                    let baseline = Baseline(points.map { Optional($0.1) })
                    Chart {
                        if let b = baseline, let first = points.map(\.0).min(), let last = points.map(\.0).max() {
                            RectangleMark(xStart: .value("From", first, unit: .day),
                                          xEnd: .value("To", last, unit: .day),
                                          yStart: .value("Low", b.normalRange.lowerBound),
                                          yEnd: .value("High", b.normalRange.upperBound))
                                .foregroundStyle(color.opacity(0.08))
                            RuleMark(y: .value("Mean", b.mean))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                .foregroundStyle(Theme.secondaryText)
                        }
                        ForEach(points, id: \.0) { point in
                            LineMark(x: .value("Day", point.0, unit: .day), y: .value(title, point.1))
                                .foregroundStyle(color)
                                .interpolationMethod(.monotone)
                            PointMark(x: .value("Day", point.0, unit: .day), y: .value(title, point.1))
                                .foregroundStyle(color)
                                .symbolSize(18)
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 160)
                }
            }
        }
    }
}
