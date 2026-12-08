import Charts
import SwiftData
import SwiftUI

struct ProgressTabView: View {
    @Query(sort: \RunRecord.start, order: .reverse) private var runs: [RunRecord]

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

                    Panel {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionTitle(text: "Runs", trailing: "\(runs.count) imported")
                            if runs.isEmpty {
                                EmptyHint(text: "Runs from Apple Health appear here after you import your export.")
                            } else {
                                ForEach(runs.prefix(30)) { run in
                                    RunRow(run: run)
                                    Divider().overlay(Theme.panelBorder)
                                }
                            }
                        }
                    }

                    ComingInPhase(phase: 4, text: "Personal records, pace and heart-rate trends, goals")
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Progress")
        }
    }
}
