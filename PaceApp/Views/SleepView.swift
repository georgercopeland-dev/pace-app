import Charts
import SwiftData
import SwiftUI

struct SleepView: View {
    @Query(sort: \DailyMetrics.day, order: .reverse) private var days: [DailyMetrics]
    @Query private var settingsRows: [UserSettings]
    @State private var range = 14

    private var needMin: Double { settingsRows.first?.sleepNeedMin ?? 480 }
    private var nights: [DailyMetrics] { days.filter { $0.sleepAsleepMin != nil } }
    private var lastNight: DailyMetrics? { nights.first }
    private var recent: [DailyMetrics] { Array(nights.prefix(range)) }

    /// Minutes short of your sleep need over the last 7 nights.
    private var sleepDebtMin: Double {
        nights.prefix(7).reduce(0) { $0 + max(0, needMin - ($1.sleepAsleepMin ?? 0)) }
    }

    /// Spread (standard deviation) of bedtimes over the last 14 nights, in minutes.
    private var bedtimeSpreadMin: Double? {
        let cal = Calendar.current
        let starts: [Double?] = nights.prefix(14).map { night in
            guard let start = night.sleepStart else { return nil }
            let c = cal.dateComponents([.hour, .minute], from: start)
            var minutes = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
            if minutes < 12 * 60 { minutes += 24 * 60 } // after midnight counts as late, not early
            return minutes
        }
        return Baseline(starts)?.standardDeviation
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    lastNightPanel
                    Panel {
                        HStack {
                            StatTile(title: "7-night debt", value: Fmt.hoursMinutes(sleepDebtMin), color: sleepDebtMin > 120 ? Theme.signalRed : Theme.text)
                            StatTile(title: "Bedtime spread", value: bedtimeSpreadMin.map { "±\(Int($0.rounded()))" } ?? "--", unit: "min")
                            StatTile(title: "Need", value: Fmt.hoursMinutes(needMin))
                        }
                    }
                    trendPanel
                    LearnedNeedPanel(days: days, settings: settingsRows.first)
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Sleep")
        }
    }

    private var lastNightPanel: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(text: "Last night", trailing: lastNight?.day.formatted(date: .abbreviated, time: .omitted))
                if let night = lastNight, let asleep = night.sleepAsleepMin {
                    let performance = min(1, asleep / needMin)
                    HStack(alignment: .center, spacing: 20) {
                        Ring(progress: performance, color: Theme.gold, lineWidth: 12) {
                            VStack(spacing: 0) {
                                Text("\(Int((performance * 100).rounded()))%").font(Theme.number(26))
                                Text("OF NEED").font(Theme.label(9)).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .frame(width: 110, height: 110)
                        VStack(alignment: .leading, spacing: 8) {
                            StatTile(title: "Asleep", value: Fmt.hoursMinutes(asleep))
                            StatTile(title: "In bed", value: Fmt.hoursMinutes(night.sleepInBedMin))
                            if let start = night.sleepStart, let end = night.sleepEnd {
                                Text("\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))")
                                    .font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                    if night.hasSleepStages {
                        StageBar(night: night)
                    } else {
                        EmptyHint(text: "No sleep stages for this night. Stages need an Apple Watch on watchOS 9 or later.")
                    }
                } else {
                    EmptyHint(text: "No sleep recorded yet. Wear your Watch to bed with Sleep Focus on, then import or run the daily Shortcut.")
                }
            }
        }
    }

    private var trendPanel: some View {
        Panel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(text: "Time asleep")
                    Picker("Range", selection: $range) {
                        Text("14 D").tag(14)
                        Text("30 D").tag(30)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }
                if recent.isEmpty {
                    EmptyHint(text: "No nights yet.")
                } else {
                    Chart {
                        RuleMark(y: .value("Need", needMin / 60))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .foregroundStyle(Theme.secondaryText)
                        ForEach(recent) { night in
                            BarMark(x: .value("Night", night.day, unit: .day),
                                    y: .value("Hours", (night.sleepAsleepMin ?? 0) / 60))
                                .foregroundStyle((night.sleepAsleepMin ?? 0) >= needMin * 0.9 ? Theme.gold : Theme.dimGold)
                                .cornerRadius(4)
                        }
                    }
                    .chartYAxisLabel("hours")
                    .frame(height: 180)
                }
            }
        }
    }
}

/// Horizontal stacked bar of last night's stages.
struct StageBar: View {
    let night: DailyMetrics

    private var stages: [(name: String, minutes: Double, color: Color)] {
        [
            ("Deep", night.sleepDeepMin ?? 0, Color(hex: 0x3D5AFE)),
            ("Core", night.sleepCoreMin ?? 0, Theme.strainBlue),
            ("REM", night.sleepREMMin ?? 0, Color(hex: 0x9C6BFF)),
            ("Awake", night.sleepAwakeMin ?? 0, Theme.amber),
        ]
    }

    var body: some View {
        let total = max(1, stages.reduce(0) { $0 + $1.minutes })
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(stages, id: \.name) { stage in
                        Rectangle().fill(stage.color)
                            .frame(width: max(0, geo.size.width * stage.minutes / total - 2))
                    }
                }
            }
            .frame(height: 14)
            .clipShape(Capsule())
            HStack {
                ForEach(stages, id: \.name) { stage in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Circle().fill(stage.color).frame(width: 7, height: 7)
                            Text(stage.name.uppercased()).font(Theme.label(10)).foregroundStyle(Theme.secondaryText)
                        }
                        Text(Fmt.hoursMinutes(stage.minutes)).font(Theme.number(14, weight: .bold))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// Sleep need learned from you: the average sleep before your best-recovered mornings.
private struct LearnedNeedPanel: View {
    let days: [DailyMetrics]
    let settings: UserSettings?

    private var learned: (minutes: Double, nights: Int)? {
        let need = settings?.sleepNeedMin ?? 480
        let scored = RecoveryEngine.history(days: 60, metrics: days, sleepNeedMin: need)
        guard scored.count >= 10 else { return nil }
        let asleepByDay = Dictionary(days.compactMap { d in d.sleepAsleepMin.map { (Calendar.current.startOfDay(for: d.day), $0) } },
                                     uniquingKeysWith: { a, _ in a })
        let top = scored.sorted { $0.score > $1.score }.prefix(max(3, scored.count / 3))
        let sleeps = top.compactMap { asleepByDay[$0.day] }
        guard sleeps.count >= 3 else { return nil }
        let mean = sleeps.reduce(0, +) / Double(sleeps.count)
        return (min(600, max(360, (mean / 5).rounded() * 5)), sleeps.count)
    }

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(text: "Your sleep need")
                if let learned {
                    HStack(alignment: .firstTextBaseline) {
                        Text(Fmt.hoursMinutes(learned.minutes)).font(Theme.number(28)).foregroundStyle(Theme.gold)
                        Spacer()
                        if let settings, abs(settings.sleepNeedMin - learned.minutes) >= 5 {
                            Button("Use this") { settings.sleepNeedMin = learned.minutes }
                                .buttonStyle(.borderedProminent)
                                .foregroundStyle(.black)
                        } else {
                            Text("In use").font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                    }
                    Text("The average sleep before your \(learned.nights) best-recovered mornings. Your current setting is \(Fmt.hoursMinutes(settings?.sleepNeedMin)).")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                } else {
                    Text("After 10 days with a recovery score, Pace works out how much sleep you need from the nights before your best mornings. Until then it uses \(Fmt.hoursMinutes(settings?.sleepNeedMin ?? 480)), which you can change in Settings.")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }
}
