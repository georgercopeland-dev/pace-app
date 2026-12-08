import Charts
import SwiftData
import SwiftUI

struct ProgressTabView: View {
    @Query(sort: \RunRecord.start, order: .reverse) private var runs: [RunRecord]
    @State private var showAllRuns = false

    /// Weeks start on Monday, as in New Zealand.
    private var calendar: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }

    private func km(since date: Date?) -> Double {
        runs.filter { date == nil || $0.start >= date! }.reduce(0) { $0 + $1.distanceM } / 1000
    }

    private var weekStart: Date? { calendar.dateInterval(of: .weekOfYear, for: .now)?.start }
    private var monthStart: Date? { calendar.dateInterval(of: .month, for: .now)?.start }
    private var yearStart: Date? { calendar.dateInterval(of: .year, for: .now)?.start }

    private var weekly: [(week: Date, km: Double)] {
        guard let thisWeek = weekStart else { return [] }
        return (0..<12).reversed().compactMap { offset in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: thisWeek),
                  let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { return nil }
            let total = runs.filter { $0.start >= start && $0.start < end }.reduce(0) { $0 + $1.distanceM } / 1000
            return (start, total)
        }
    }

    private var monthly: [(month: Date, km: Double)] {
        guard let thisMonth = monthStart else { return [] }
        return (0..<12).reversed().compactMap { offset in
            guard let start = calendar.date(byAdding: .month, value: -offset, to: thisMonth),
                  let end = calendar.date(byAdding: .month, value: 1, to: start) else { return nil }
            return (start, runs.filter { $0.start >= start && $0.start < end }.reduce(0) { $0 + $1.distanceM } / 1000)
        }
    }

    /// Runs over 2 km in the last 180 days, oldest first.
    private var trendRuns: [RunRecord] {
        let cutoff = calendar.date(byAdding: .day, value: -180, to: .now) ?? .distantPast
        return runs.filter { $0.start >= cutoff && $0.distanceM >= 2000 }.reversed()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Distance")
                            HStack {
                                StatTile(title: "Week", value: Fmt.number(km(since: weekStart), digits: 1), unit: "km", color: Theme.gold)
                                StatTile(title: "Month", value: Fmt.number(km(since: monthStart), digits: 1), unit: "km")
                                StatTile(title: "Year", value: Fmt.number(km(since: yearStart), digits: 0), unit: "km")
                            }
                        }
                    }

                    GoalsPanel(runs: runs, calendar: calendar)
                    RecordsPanel(runs: runs, calendar: calendar)

                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Weekly kilometres", trailing: "12 weeks")
                            Chart(weekly, id: \.week) { item in
                                BarMark(x: .value("Week", item.week, unit: .weekOfYear), y: .value("km", item.km))
                                    .foregroundStyle(Theme.gold.gradient)
                                    .cornerRadius(4)
                            }
                            .frame(height: 180)
                        }
                    }

                    PaceTrendPanel(runs: trendRuns)

                    if trendRuns.contains(where: { $0.avgHR != nil }) {
                        Panel {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionTitle(text: "Average heart rate", trailing: "per run")
                                Chart(trendRuns.filter { $0.avgHR != nil }) { run in
                                    PointMark(x: .value("Date", run.start, unit: .day), y: .value("bpm", run.avgHR ?? 0))
                                        .foregroundStyle(Theme.signalRed)
                                        .symbolSize(28)
                                }
                                .chartYScale(domain: .automatic(includesZero: false))
                                .frame(height: 150)
                                Text("For the same pace, a falling heart rate means your aerobic fitness is improving.")
                                    .font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }

                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Monthly kilometres", trailing: "12 months")
                            Chart(monthly, id: \.month) { item in
                                BarMark(x: .value("Month", item.month, unit: .month), y: .value("km", item.km))
                                    .foregroundStyle(Theme.dimGold.gradient)
                                    .cornerRadius(3)
                            }
                            .chartXAxis { AxisMarks(values: .stride(by: .month, count: 2)) { _ in AxisValueLabel(format: .dateTime.month(.narrow)) } }
                            .frame(height: 140)
                        }
                    }

                    Panel {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionTitle(text: "Runs", trailing: "\(runs.count) total")
                            if runs.isEmpty {
                                EmptyHint(text: "Runs from Apple Health appear here after you import your export. Runs you record in Pace appear straight away.")
                            } else {
                                ForEach(runs.prefix(showAllRuns ? 500 : 15)) { run in
                                    NavigationLink { RunDetailView(run: run) } label: { RunRow(run: run) }
                                        .buttonStyle(.plain)
                                    Divider().overlay(Theme.panelBorder)
                                }
                                if runs.count > 15 && !showAllRuns {
                                    Button("Show all \(runs.count) runs") { showAllRuns = true }
                                        .font(.subheadline.weight(.semibold))
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Progress")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { RoutesView() } label: { Label("Routes", systemImage: "map.fill") }
                }
            }
        }
    }
}

private struct RecordsPanel: View {
    let runs: [RunRecord]
    let calendar: Calendar

    var body: some View {
        let efforts = Records.best(runs)
        let bests = Records.bests(runs, calendar: calendar)
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(text: "Personal records")
                if efforts.isEmpty {
                    EmptyHint(text: "Records appear after your first run of 1 km or more.")
                } else {
                    ForEach(efforts) { effort in
                        HStack {
                            Image(systemName: "trophy.fill").foregroundStyle(Theme.gold).frame(width: 22)
                            Text(effort.distance.name).font(.subheadline.weight(.semibold))
                            if effort.isEstimate {
                                Text("est.").font(.caption2).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(Fmt.duration(effort.seconds)).font(Theme.number(17, weight: .bold))
                                Text("\(Fmt.pace(effort.paceSecPerKm)) /km · \(effort.date.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)))")
                                    .font(.caption2).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                    Divider().overlay(Theme.panelBorder)
                    HStack {
                        StatTile(title: "Longest", value: bests.longestRun.map { Fmt.km($0.distanceM, digits: 1) } ?? "--", unit: "km")
                        StatTile(title: "Best week", value: Fmt.number(bests.biggestWeekKm, digits: 1), unit: "km")
                        StatTile(title: "Fastest 3K+", value: Fmt.pace(bests.fastestAvgPace?.avgPaceSecPerKm), unit: "/km")
                    }
                    let predictions = Records.distances.dropFirst().compactMap { d in Records.predict(d, from: runs).map { (d, $0) } }
                    if !predictions.isEmpty {
                        Divider().overlay(Theme.panelBorder)
                        SectionTitle(text: "Predicted race times")
                        HStack {
                            ForEach(predictions, id: \.0) { d, seconds in
                                StatTile(title: d.name, value: Fmt.duration(seconds))
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Average pace per run with a rolling trend; faster is higher on the chart.
private struct PaceTrendPanel: View {
    let runs: [RunRecord]

    private var rolling: [(Date, Double)] {
        let paces = runs.compactMap { r in r.avgPaceSecPerKm.map { (r.start, $0) } }
        return paces.indices.map { i in
            let window = paces[max(0, i - 4)...i]
            return (paces[i].0, window.reduce(0) { $0 + $1.1 } / Double(window.count))
        }
    }

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(text: "Pace trend", trailing: "6 months")
                if runs.count < 2 {
                    EmptyHint(text: "Needs at least two runs over 2 km.")
                } else {
                    Chart {
                        ForEach(runs) { run in
                            if let pace = run.avgPaceSecPerKm {
                                PointMark(x: .value("Date", run.start, unit: .day), y: .value("min/km", -pace / 60))
                                    .foregroundStyle(Theme.dimGold)
                                    .symbolSize(22)
                            }
                        }
                        ForEach(rolling, id: \.0) { point in
                            LineMark(x: .value("Date", point.0, unit: .day), y: .value("Trend", -point.1 / 60))
                                .foregroundStyle(Theme.gold)
                                .interpolationMethod(.monotone)
                                .lineStyle(StrokeStyle(lineWidth: 2.5))
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartYAxis {
                        AxisMarks { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let v = value.as(Double.self) { Text(Fmt.pace(-v * 60)) }
                            }
                        }
                    }
                    .frame(height: 170)
                    Text("Each dot is a run; the line is your 5-run average. Higher is faster.")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }
}
