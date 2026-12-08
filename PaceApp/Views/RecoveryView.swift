import Charts
import SwiftData
import SwiftUI

/// Daily recovery score against your own 30-day baselines, with the reasons behind it.
struct RecoveryView: View {
    @Query(sort: \DailyMetrics.day, order: .reverse) private var days: [DailyMetrics]
    @Query private var settingsRows: [UserSettings]

    private var needMin: Double { settingsRows.first?.sleepNeedMin ?? 480 }

    private var history: [DailyMetrics] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Calendar.current.startOfDay(for: .now))!
        return days.filter { $0.day >= cutoff }
    }

    private var scores: [RecoveryResult] {
        RecoveryEngine.history(days: 30, metrics: days, sleepNeedMin: needMin)
    }

    private var calibrationNights: Int { history.filter { $0.hrvSDNN != nil && $0.restingHR != nil }.count }

    var body: some View {
        let scores = self.scores
        let latest = scores.last
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let latest {
                        ScorePanel(result: latest)
                        if !latest.flags.isEmpty { FlagsPanel(flags: latest.flags) }
                        ComponentsPanel(result: latest)
                    } else {
                        CalibrationPanel(nights: calibrationNights, hasToday: days.first.map { Calendar.current.isDateInToday($0.day) } ?? false)
                    }

                    if scores.count >= 2 {
                        Panel {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionTitle(text: "Recovery", trailing: "\(scores.count) days")
                                Chart(scores, id: \.day) { r in
                                    BarMark(x: .value("Day", r.day, unit: .day), y: .value("Score", r.score))
                                        .foregroundStyle(r.zone.color)
                                        .cornerRadius(3)
                                }
                                .chartYScale(domain: 0...100)
                                .chartYAxis { AxisMarks(values: [0, 33, 67, 100]) }
                                .frame(height: 150)
                            }
                        }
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

                    Text("Recovery is a wellness estimate from your own data, not a medical measurement.")
                        .font(.caption2).foregroundStyle(Theme.secondaryText)
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Recovery")
        }
    }
}

extension RecoveryZone {
    var color: Color {
        switch self {
        case .green: return Theme.neonGreen
        case .yellow: return Theme.amber
        case .red: return Theme.signalRed
        }
    }
}

private struct ScorePanel: View {
    let result: RecoveryResult

    var body: some View {
        Panel {
            VStack(spacing: 12) {
                Ring(progress: Double(result.score) / 100, color: result.zone.color, lineWidth: 18) {
                    VStack(spacing: 0) {
                        Text("\(result.score)").font(Theme.number(64))
                        Text("% RECOVERED").font(Theme.label(11)).tracking(1).foregroundStyle(Theme.secondaryText)
                    }
                }
                .frame(width: 200, height: 200)
                .padding(.top, 8)
                Text(result.zone.title.uppercased())
                    .font(Theme.label(15)).tracking(1.5).foregroundStyle(result.zone.color)
                Text(result.zone.advice)
                    .font(.footnote).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                if let target = StrainEngine.target(forRecovery: result.score) {
                    Text("Suggested strain today: \(Int(target.lowerBound))–\(Int(target.upperBound))")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.strainBlue)
                }
                if !Calendar.current.isDateInToday(result.day) {
                    Text("Latest score is from \(result.day.formatted(.dateTime.weekday(.wide))). Run the morning Shortcut for today's.")
                        .font(.caption).foregroundStyle(Theme.amber).multilineTextAlignment(.center)
                }
                if result.isProvisional {
                    Text("PROVISIONAL · \(result.baselineNights) of \(Baseline.calibratedNights) nights")
                        .font(Theme.label(10)).tracking(1)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Theme.panelBorder, in: Capsule())
                        .foregroundStyle(Theme.paleGold)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct ComponentsPanel: View {
    let result: RecoveryResult

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(text: "What drove it")
                ForEach(result.components) { c in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(c.name).font(.subheadline.weight(.semibold))
                            Text("\(Int((c.weight * 100).rounded()))%").font(.caption).foregroundStyle(Theme.secondaryText)
                            Spacer()
                            Text("\(Int(c.subScore.rounded()))").font(Theme.number(17, weight: .bold))
                                .foregroundStyle(RecoveryZone(score: Int(c.subScore.rounded())).color)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.panelBorder)
                                Capsule().fill(RecoveryZone(score: Int(c.subScore.rounded())).color)
                                    .frame(width: max(6, geo.size.width * c.subScore / 100))
                            }
                        }
                        .frame(height: 6)
                        Text(c.explanation).font(.caption).foregroundStyle(Theme.secondaryText)
                    }
                }
            }
        }
    }
}

private struct FlagsPanel: View {
    let flags: [RecoveryFlag]

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(flags) { flag in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.amber)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(flag.title).font(.subheadline.weight(.semibold))
                            Text(flag.detail).font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
            }
        }
    }
}

private struct CalibrationPanel: View {
    let nights: Int
    let hasToday: Bool

    var body: some View {
        Panel {
            VStack(spacing: 14) {
                Ring(progress: Double(nights) / Double(Baseline.provisionalNights), color: Theme.amber, lineWidth: 18) {
                    VStack(spacing: 2) {
                        Text("\(min(nights, Baseline.provisionalNights))").font(Theme.number(56))
                        Text("OF \(Baseline.provisionalNights) NIGHTS")
                            .font(Theme.label(11)).tracking(1).foregroundStyle(Theme.secondaryText)
                    }
                }
                .frame(width: 200, height: 200)
                .padding(.top, 8)
                Text(nights >= Baseline.provisionalNights ? "WAITING FOR TODAY'S DATA" : "LEARNING YOUR BASELINE")
                    .font(Theme.label(15)).tracking(1.5).foregroundStyle(Theme.amber)
                Text(nights >= Baseline.provisionalNights
                     ? "Your baseline is ready. A score appears once this morning's HRV and resting heart rate arrive (run the morning Shortcut or import again)."
                     : "Your score compares each night with your own last 30 days, never with population averages. It needs 14 nights with both HRV and resting heart rate, and is fully calibrated at 28.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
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
