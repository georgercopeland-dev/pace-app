import SwiftData
import SwiftUI

/// Goal cards for the Progress tab.
struct GoalsPanel: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Goal> { !$0.isArchived }, sort: \Goal.createdAt) private var goals: [Goal]
    let runs: [RunRecord]
    let calendar: Calendar
    @State private var adding = false

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SectionTitle(text: "Goals")
                    Button {
                        adding = true
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(Theme.gold)
                    }
                    .accessibilityLabel("Add goal")
                }
                if goals.isEmpty {
                    EmptyHint(text: "Set a weekly distance, a run count or a race time to chase.")
                }
                ForEach(goals) { goal in
                    GoalRow(goal: goal, progress: goal.progress(runs: runs, calendar: calendar))
                        .contextMenu {
                            Button("Remove goal", role: .destructive) {
                                context.delete(goal)
                                try? context.save()
                            }
                        }
                }
            }
        }
        .sheet(isPresented: $adding) { AddGoalView() }
    }
}

struct GoalRow: View {
    let goal: Goal
    let progress: GoalProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(goal.kind.title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(progress.currentText).font(Theme.number(17, weight: .bold))
                    .foregroundStyle(progress.isMet ? Theme.gold : Theme.text)
                Text("/ \(progress.targetText)").font(.caption).foregroundStyle(Theme.secondaryText)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.panelBorder)
                    Capsule().fill(LinearGradient(colors: [Theme.dimGold, Theme.gold], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, geo.size.width * progress.fraction))
                }
            }
            .frame(height: 8)
            HStack {
                Text(progress.detail)
                if let deadline = goal.deadline {
                    Spacer()
                    Text("by \(deadline.formatted(date: .abbreviated, time: .omitted))")
                }
            }
            .font(.caption).foregroundStyle(Theme.secondaryText)
        }
    }
}

struct AddGoalView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var kind: GoalKind = .weeklyKm
    @State private var km: Double = 25
    @State private var runsPerWeek: Double = 3
    @State private var raceDistance = "5K"
    @State private var minutes = 25
    @State private var seconds = 0
    @State private var hasDeadline = false
    @State private var deadline = Calendar.current.date(byAdding: .month, value: 3, to: .now) ?? .now

    var body: some View {
        NavigationStack {
            Form {
                Picker("Goal", selection: $kind) {
                    ForEach(GoalKind.allCases) { Text($0.title).tag($0) }
                }
                switch kind {
                case .weeklyKm, .monthlyKm, .yearlyKm:
                    Stepper("\(Int(km)) km", value: $km, in: 1...5000, step: kind == .yearlyKm ? 50 : (kind == .monthlyKm ? 10 : 1))
                case .runsPerWeek:
                    Stepper("\(Int(runsPerWeek)) runs", value: $runsPerWeek, in: 1...14)
                case .raceTime:
                    Picker("Distance", selection: $raceDistance) {
                        ForEach(Records.distances) { Text($0.name).tag($0.name) }
                    }
                    HStack {
                        Picker("Minutes", selection: $minutes) {
                            ForEach(0..<360, id: \.self) { Text("\($0) min").tag($0) }
                        }
                        Picker("Seconds", selection: $seconds) {
                            ForEach(0..<60, id: \.self) { Text("\($0) s").tag($0) }
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 120)
                }
                Section {
                    Toggle("Deadline", isOn: $hasDeadline)
                    if hasDeadline {
                        DatePicker("By", selection: $deadline, in: Date.now..., displayedComponents: .date)
                    }
                } footer: {
                    if kind == .raceTime {
                        Text("Progress compares your goal with a time predicted from your recent runs (Riegel's formula).")
                    }
                }
            }
            .navigationTitle("New goal")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: kind) { _, new in
                km = new == .yearlyKm ? 1000 : (new == .monthlyKm ? 100 : 25)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(kind == .raceTime && minutes * 60 + seconds == 0)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let target: Double
        switch kind {
        case .weeklyKm, .monthlyKm, .yearlyKm: target = km
        case .runsPerWeek: target = runsPerWeek
        case .raceTime: target = Double(minutes * 60 + seconds)
        }
        context.insert(Goal(kind: kind, target: target,
                            raceDistanceName: kind == .raceTime ? raceDistance : nil,
                            deadline: hasDeadline ? deadline : nil))
        try? context.save()
        dismiss()
    }
}
