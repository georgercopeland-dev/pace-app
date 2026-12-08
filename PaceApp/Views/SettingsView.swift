import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var health: HealthService
    @EnvironmentObject private var sync: HealthSyncService
    @AppStorage(DataSourceMode.storageKey) private var mode: DataSourceMode = .importAndShortcut
    @Query private var settingsRows: [UserSettings]
    @Query private var days: [DailyMetrics]
    @Query private var runs: [RunRecord]
    @State private var liveError: String?

    private var lastImport: Date? { UserDefaults.standard.object(forKey: "lastExportImport") as? Date }

    var body: some View {
        Form {
            Section {
                Picker("Health data source", selection: $mode) {
                    ForEach(DataSourceMode.allCases) { Text($0.title).tag($0) }
                }
                if mode == .liveHealthKit {
                    Button(sync.isSyncing ? "Syncing…" : "Sync now") {
                        Task { await sync.sync(context: context) }
                    }
                    .disabled(sync.isSyncing)
                    Button("Ask for Apple Health access again") {
                        Task {
                            do { try await health.requestAccess() } catch { liveError = error.localizedDescription }
                        }
                    }
                    if let last = sync.lastSync {
                        LabeledContent("Last sync", value: last.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let error = liveError ?? sync.lastError {
                        Text(error).font(.footnote).foregroundStyle(Theme.signalRed)
                    }
                }
            } header: {
                Text("Apple Health")
            } footer: {
                Text(mode == .liveHealthKit
                     ? "Live access needs a build signed with a paid Apple Developer Program team. Apple never tells apps whether read access was granted, so missing data usually means a permission is off in Settings › Health › Data Access."
                     : "Free route: import the Apple Health export for history, and let the daily Shortcut send each morning's data.")
            }

            Section("Import") {
                ImportHealthView()
                    .listRowBackground(Color.clear)
                if let lastImport {
                    LabeledContent("Last import", value: lastImport.formatted(date: .abbreviated, time: .shortened))
                }
                NavigationLink("Set up the daily Shortcut") { ShortcutGuideView() }
            }

            if let settings = settingsRows.first {
                PersonalSection(settings: settings, suggestedMaxHR: health.age().map { 208 - 0.7 * Double($0) })
            }

            Section("Stored on this iPhone") {
                LabeledContent("Days of health data", value: "\(days.count)")
                LabeledContent("Runs", value: "\(runs.count)")
                NavigationLink("Stored health data") { HealthDataListView() }
            }

            Section {
                Text("No account, no server, no analytics. Your data lives in Apple Health and in this app's private storage on this iPhone. Recovery and strain are wellness estimates, not medical measurements.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            } header: {
                Text("Privacy")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Settings")
    }
}

private struct PersonalSection: View {
    @Bindable var settings: UserSettings
    let suggestedMaxHR: Double?

    var body: some View {
        Section {
            Stepper(value: $settings.sleepNeedMin, in: 360...600, step: 15) {
                LabeledContent("Sleep need", value: Fmt.hoursMinutes(settings.sleepNeedMin))
            }
            Stepper(value: $settings.maxHR, in: 150...220, step: 1) {
                LabeledContent("Maximum heart rate", value: "\(Int(settings.maxHR)) bpm")
            }
            if let suggestedMaxHR, abs(suggestedMaxHR - settings.maxHR) >= 1 {
                Button("Use \(Int(suggestedMaxHR.rounded())) bpm from your age") {
                    settings.maxHR = suggestedMaxHR.rounded()
                }
                .font(.footnote)
            }
        } header: {
            Text("You")
        } footer: {
            Text("Maximum heart rate sets your heart-rate zones and strain. If you know yours from a hard effort, use that.")
        }
    }
}

/// Every stored day, newest first, so you can check exactly what arrived.
struct HealthDataListView: View {
    @Query(sort: \DailyMetrics.day, order: .reverse) private var days: [DailyMetrics]

    var body: some View {
        List(days) { day in
            VStack(alignment: .leading, spacing: 4) {
                Text(day.day.formatted(date: .complete, time: .omitted)).font(.subheadline.weight(.semibold))
                Text("HRV \(Fmt.number(day.hrvSDNN)) ms · RHR \(Fmt.number(day.restingHR)) · Resp \(Fmt.number(day.respiratoryRate, digits: 1)) · SpO2 \(Fmt.number(day.spo2, digits: 1))% · Temp \(Fmt.number(day.wristTempC, digits: 2))°C")
                Text("Asleep \(Fmt.hoursMinutes(day.sleepAsleepMin)) · Deep \(Fmt.hoursMinutes(day.sleepDeepMin)) · REM \(Fmt.hoursMinutes(day.sleepREMMin)) · Core \(Fmt.hoursMinutes(day.sleepCoreMin))")
                Text("Steps \(Fmt.number(day.steps)) · Active \(Fmt.number(day.activeKcal)) kcal · Exercise \(Fmt.number(day.exerciseMin)) min · \(Fmt.number(day.walkRunKm, digits: 1)) km")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.secondaryText)
            .listRowBackground(Theme.panel)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Stored health data")
    }
}
