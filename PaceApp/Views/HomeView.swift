import SwiftData
import SwiftUI

struct HomeView: View {
    @Query(sort: \DailyMetrics.day, order: .reverse) private var days: [DailyMetrics]
    @Query(sort: \RunRecord.start, order: .reverse) private var runs: [RunRecord]

    private var today: DailyMetrics? {
        days.first { Calendar.current.isDateInToday($0.day) }
    }

    private var lastNight: DailyMetrics? {
        days.first { $0.sleepAsleepMin != nil }
    }

    private var hrvNights: Int {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: .now)!
        return days.filter { $0.day >= cutoff && $0.hrvSDNN != nil }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).uppercased())
                        .font(Theme.label(12)).tracking(1.5).foregroundStyle(Theme.secondaryText)

                    HStack(spacing: 12) {
                        Panel {
                            VStack(spacing: 10) {
                                SectionTitle(text: "Recovery")
                                Ring(progress: Double(hrvNights) / Double(Baseline.provisionalNights), color: Theme.amber, lineWidth: 10) {
                                    VStack(spacing: 0) {
                                        Text("\(min(hrvNights, Baseline.provisionalNights))/\(Baseline.provisionalNights)")
                                            .font(Theme.number(22))
                                        Text("NIGHTS").font(Theme.label(9)).foregroundStyle(Theme.secondaryText)
                                    }
                                }
                                .frame(width: 104, height: 104)
                                Text("Calibrating").font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        Panel {
                            VStack(spacing: 10) {
                                SectionTitle(text: "Today")
                                Ring(progress: (today?.exerciseMin ?? 0) / 30, color: Theme.gold, lineWidth: 10) {
                                    VStack(spacing: 0) {
                                        Text(Fmt.number(today?.exerciseMin)).font(Theme.number(22))
                                        Text("EX MIN").font(Theme.label(9)).foregroundStyle(Theme.secondaryText)
                                    }
                                }
                                .frame(width: 104, height: 104)
                                Text("\(Fmt.number(today?.activeKcal)) kcal active").font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }

                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Last night", trailing: lastNight.map { $0.day.formatted(date: .abbreviated, time: .omitted) })
                            HStack {
                                StatTile(title: "Asleep", value: Fmt.hoursMinutes(lastNight?.sleepAsleepMin))
                                StatTile(title: "HRV", value: Fmt.number(lastNight?.hrvSDNN), unit: "ms")
                                StatTile(title: "Resting HR", value: Fmt.number(lastNight?.restingHR), unit: "bpm")
                            }
                        }
                    }

                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Activity today")
                            HStack {
                                StatTile(title: "Steps", value: Fmt.number(today?.steps))
                                StatTile(title: "Distance", value: Fmt.number(today?.walkRunKm, digits: 1), unit: "km")
                                StatTile(title: "Total", value: Fmt.number(today?.totalKcal), unit: "kcal")
                            }
                        }
                    }

                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Recent runs")
                            if runs.isEmpty {
                                EmptyHint(text: "No runs yet. Import your Apple Health export in Settings to bring in past runs.")
                            } else {
                                ForEach(runs.prefix(3)) { run in RunRow(run: run) }
                            }
                        }
                    }

                    if days.isEmpty {
                        Panel {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("No health data yet").font(.headline)
                                Text("Open Settings to import your Apple Health export and set up the daily Shortcut.")
                                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Home")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { SettingsView() } label: { Image(systemName: "gearshape.fill") }
                }
            }
        }
    }
}

struct RunRow: View {
    let run: RunRecord

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(run.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .font(.subheadline.weight(.semibold))
                Text(run.source.label).font(.caption).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Fmt.km(run.distanceM)) km").font(Theme.number(17, weight: .bold))
                Text("\(Fmt.pace(run.avgPaceSecPerKm)) /km · \(Fmt.duration(run.movingSec))")
                    .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.vertical, 4)
    }
}
