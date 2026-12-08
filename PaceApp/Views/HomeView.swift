import SwiftData
import SwiftUI

struct HomeView: View {
    @Query(sort: \DailyMetrics.day, order: .reverse) private var days: [DailyMetrics]
    @Query(sort: \RunRecord.start, order: .reverse) private var runs: [RunRecord]
    @Query private var settingsRows: [UserSettings]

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

                    let recovery = RecoveryEngine.score(for: .now, history: days.map(RecoveryInputs.init),
                                                        sleepNeedMin: settingsRows.first?.sleepNeedMin ?? 480)
                    let strainToday = StrainEngine.days(1, runs: runs, metrics: days, settings: settingsRows.first).last
                    HStack(spacing: 12) {
                        Panel {
                            VStack(spacing: 10) {
                                SectionTitle(text: "Recovery")
                                if let recovery {
                                    Ring(progress: Double(recovery.score) / 100, color: recovery.zone.color, lineWidth: 10) {
                                        VStack(spacing: 0) {
                                            Text("\(recovery.score)%").font(Theme.number(26))
                                            Text(recovery.isProvisional ? "PROVISIONAL" : "RECOVERED")
                                                .font(Theme.label(8)).foregroundStyle(Theme.secondaryText)
                                        }
                                    }
                                    .frame(width: 104, height: 104)
                                    Text(recovery.zone.title).font(.caption).foregroundStyle(recovery.zone.color)
                                } else {
                                    Ring(progress: Double(hrvNights) / Double(Baseline.provisionalNights), color: Theme.amber, lineWidth: 10) {
                                        VStack(spacing: 0) {
                                            Text("\(min(hrvNights, Baseline.provisionalNights))/\(Baseline.provisionalNights)")
                                                .font(Theme.number(22))
                                            Text("NIGHTS").font(Theme.label(9)).foregroundStyle(Theme.secondaryText)
                                        }
                                    }
                                    .frame(width: 104, height: 104)
                                    Text(hrvNights >= Baseline.provisionalNights ? "Waiting for today" : "Calibrating")
                                        .font(.caption).foregroundStyle(Theme.secondaryText)
                                }
                            }
                        }
                        NavigationLink {
                            StrainView()
                        } label: {
                            Panel {
                                VStack(spacing: 10) {
                                    SectionTitle(text: "Strain", trailing: "›")
                                    Ring(progress: (strainToday?.strain ?? 0) / StrainEngine.maxStrain, color: Theme.strainBlue, lineWidth: 10) {
                                        VStack(spacing: 0) {
                                            Text(Fmt.number(strainToday?.strain ?? 0, digits: 1)).font(Theme.number(26))
                                            Text("OF 21").font(Theme.label(9)).foregroundStyle(Theme.secondaryText)
                                        }
                                    }
                                    .frame(width: 104, height: 104)
                                    Text(StrainEngine.target(forRecovery: recovery?.score).map { "Aim \(Int($0.lowerBound))–\(Int($0.upperBound))" } ?? "\(Fmt.number(today?.activeKcal)) kcal active")
                                        .font(.caption).foregroundStyle(Theme.secondaryText)
                                }
                            }
                        }
                        .buttonStyle(.plain)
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
                                StatTile(title: "Exercise", value: Fmt.number(today?.exerciseMin), unit: "min")
                                StatTile(title: "Active", value: Fmt.number(today?.activeKcal), unit: "kcal")
                            }
                        }
                    }

                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Recent runs")
                            if runs.isEmpty {
                                EmptyHint(text: "No runs yet. Import your Apple Health export in Settings to bring in past runs.")
                            } else {
                                ForEach(runs.prefix(3)) { run in
                                    NavigationLink { RunDetailView(run: run) } label: { RunRow(run: run) }
                                        .buttonStyle(.plain)
                                }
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
        .contentShape(Rectangle())
    }
}
