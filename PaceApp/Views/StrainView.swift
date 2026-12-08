import Charts
import SwiftData
import SwiftUI

/// Day strain (0–21) and training load balance.
struct StrainView: View {
    @Query(sort: \RunRecord.start, order: .reverse) private var runs: [RunRecord]
    @Query(sort: \DailyMetrics.day, order: .reverse) private var metrics: [DailyMetrics]
    @Query private var settingsRows: [UserSettings]

    var body: some View {
        let days = StrainEngine.days(42, runs: runs, metrics: metrics, settings: settingsRows.first)
        let today = days.last
        let balance = StrainEngine.balance(days)
        let recovery = RecoveryEngine.score(for: .now, history: metrics.map(RecoveryInputs.init),
                                            sleepNeedMin: settingsRows.first?.sleepNeedMin ?? 480)
        let target = StrainEngine.target(forRecovery: recovery?.score)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Panel {
                    VStack(spacing: 12) {
                        Ring(progress: (today?.strain ?? 0) / StrainEngine.maxStrain, color: Theme.strainBlue, lineWidth: 18) {
                            VStack(spacing: 0) {
                                Text(Fmt.number(today?.strain, digits: 1)).font(Theme.number(60))
                                Text("STRAIN TODAY").font(Theme.label(11)).tracking(1).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .frame(width: 200, height: 200)
                        .padding(.top, 8)
                        if let target {
                            Text("Recovery \(recovery?.score ?? 0)% suggests \(Int(target.lowerBound))–\(Int(target.upperBound)) today")
                                .font(.footnote.weight(.semibold)).foregroundStyle(Theme.paleGold)
                        }
                        Text("Strain runs from 0 to 21 and gets harder to raise the higher it goes. 10 is a solid training day; 18+ is an all-out one.")
                            .font(.footnote).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                        if today?.hasEstimate == true {
                            Text("Includes a run without heart rate, so its strain is estimated from pace.")
                                .font(.caption).foregroundStyle(Theme.amber).multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                Panel {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(text: "Daily strain", trailing: "6 weeks")
                        Chart(days) { d in
                            BarMark(x: .value("Day", d.day, unit: .day), y: .value("Strain", d.strain))
                                .foregroundStyle(Theme.strainBlue.gradient)
                                .cornerRadius(2)
                        }
                        .chartYScale(domain: 0...21)
                        .frame(height: 160)
                    }
                }

                Panel {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(text: "Training load", trailing: balance.label)
                        HStack {
                            StatTile(title: "7-day", value: Fmt.number(balance.acute), unit: "/day")
                            StatTile(title: "28-day", value: Fmt.number(balance.chronic), unit: "/day")
                            StatTile(title: "Ratio", value: Fmt.number(balance.ratio, digits: 2), color: ratioColor(balance.ratio))
                        }
                        Text("Ratio of the last week's load to the last four weeks'. 0.8–1.3 builds fitness; above 1.5 raises injury risk.")
                            .font(.caption).foregroundStyle(Theme.secondaryText)
                        LoadChart(days: days)
                    }
                }
            }
            .padding(16)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Strain")
    }

    private func ratioColor(_ r: Double?) -> Color {
        guard let r else { return Theme.text }
        if r > 1.5 { return Theme.signalRed }
        if r > 1.3 { return Theme.amber }
        if r >= 0.8 { return Theme.neonGreen }
        return Theme.text
    }
}

/// Rolling 7-day and 28-day average load.
struct LoadChart: View {
    let days: [StrainEngine.Day]

    private struct Point: Identifiable {
        let day: Date
        let series: String
        let value: Double
        var id: String { "\(series)\(day.timeIntervalSince1970)" }
    }

    private var points: [Point] {
        var out: [Point] = []
        for i in days.indices where i >= 6 {
            let acute = days[(i - 6)...i].reduce(0) { $0 + $1.load } / 7
            let from = max(0, i - 27)
            let chronic = days[from...i].reduce(0) { $0 + $1.load } / Double(i - from + 1)
            out.append(Point(day: days[i].day, series: "7-day", value: acute))
            out.append(Point(day: days[i].day, series: "28-day", value: chronic))
        }
        return out
    }

    var body: some View {
        Chart(points) { p in
            LineMark(x: .value("Day", p.day, unit: .day), y: .value("Load", p.value))
                .foregroundStyle(by: .value("Series", p.series))
                .interpolationMethod(.monotone)
        }
        .chartForegroundStyleScale(["7-day": Theme.gold, "28-day": Theme.secondaryText])
        .frame(height: 150)
    }
}
