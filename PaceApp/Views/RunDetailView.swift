import Charts
import SwiftData
import SwiftUI

struct RunDetailView: View {
    let run: RunRecord
    @Query(sort: \RunRecord.start) private var allRuns: [RunRecord]
    @Query private var settingsRows: [UserSettings]
    @Query private var days: [DailyMetrics]
    @State private var route: ParsedRoute?

    private var settings: UserSettings? { settingsRows.first }
    private var target: Double? { settings?.targetPaceSecPerKm }
    private var tolerance: Double { settings?.paceToleranceSec ?? 10 }

    private var load: StrainEngine.RunLoad {
        let rhr = days.first { Calendar.current.isDate($0.day, inSameDayAs: run.start) }?.restingHR
            ?? Baseline(days.map(\.restingHR))?.mean ?? 60
        return StrainEngine.load(of: run, restingHR: rhr, maxHR: settings?.maxHR ?? 190,
                                 typicalPace: StrainEngine.typicalPace(allRuns))
    }

    private var records: [Records.Distance] { Records.recordsSet(by: run, among: allRuns) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let route {
                    RouteMapView(route: route, targetPace: target, tolerance: tolerance)
                    if route.durationSec != nil { PaceLegend() }
                }

                Panel {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(Fmt.km(run.distanceM)).font(Theme.number(54)).foregroundStyle(Theme.gold)
                            Text("km").font(Theme.label(16)).foregroundStyle(Theme.secondaryText)
                        }
                        HStack {
                            StatTile(title: "Pace", value: Fmt.pace(run.avgPaceSecPerKm), unit: "/km")
                            StatTile(title: "Time", value: Fmt.duration(run.movingSec))
                            StatTile(title: "Strain", value: Fmt.number(StrainEngine.strain(load: load.trimp), digits: 1),
                                     unit: load.isEstimate ? "est." : nil, color: Theme.strainBlue)
                        }
                        HStack {
                            StatTile(title: "Avg HR", value: Fmt.number(run.avgHR), unit: "bpm")
                            StatTile(title: "Max HR", value: Fmt.number(run.maxHR), unit: "bpm")
                            StatTile(title: "Climb", value: Fmt.number(run.elevationGainM), unit: "m")
                        }
                        if !records.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "trophy.fill").foregroundStyle(Theme.gold)
                                Text("Personal record: \(records.map(\.name).joined(separator: ", "))")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.paleGold)
                            }
                        }
                        Text("\(run.start.formatted(date: .complete, time: .shortened)) · \(run.source.label)")
                            .font(.caption).foregroundStyle(Theme.secondaryText)
                    }
                }

                if !run.splitsSecPerKm.isEmpty {
                    Panel {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Splits", trailing: target.map { "target \(Fmt.pace($0))" })
                            Chart {
                                if let target {
                                    RuleMark(y: .value("Target", target / 60))
                                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                        .foregroundStyle(Theme.gold)
                                }
                                ForEach(Array(run.splitsSecPerKm.enumerated()), id: \.offset) { index, split in
                                    BarMark(x: .value("km", "\(index + 1)"), y: .value("min/km", split / 60))
                                        .foregroundStyle(splitColor(split))
                                        .cornerRadius(4)
                                }
                            }
                            .chartYScale(domain: .automatic(includesZero: false))
                            .chartYAxisLabel("min/km")
                            .frame(height: 170)
                            ForEach(Array(run.splitsSecPerKm.enumerated()), id: \.offset) { index, split in
                                HStack {
                                    Text("km \(index + 1)").font(.subheadline)
                                    Spacer()
                                    Text(Fmt.pace(split)).font(Theme.number(16, weight: .bold)).foregroundStyle(splitColor(split))
                                }
                            }
                        }
                    }
                }

                if let name = run.gpxFileName {
                    ShareLink(item: RouteStore.url(for: name)) {
                        Label("Share GPX", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.dimGold))
                            .foregroundStyle(Theme.gold).font(.headline)
                    }
                } else if run.source != .phone {
                    EmptyHint(text: "The route for this run stays in Apple Health. On the free route, only runs recorded in Pace have a map.")
                }
            }
            .padding(16)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(run.start.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard let name = run.gpxFileName else { return }
            let url = RouteStore.url(for: name)
            route = await Task.detached { GPXParser.parse(url: url) }.value
        }
    }

    private func splitColor(_ split: Double) -> Color {
        guard let target else { return Theme.gold }
        return split <= target + tolerance ? Theme.neonGreen : Theme.signalRed
    }
}
