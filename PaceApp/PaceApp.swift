import SwiftData
import SwiftUI

@main
struct PaceApp: App {
    @StateObject private var health = HealthService.shared
    @StateObject private var sync = HealthSyncService()
    @StateObject private var runSession = RunSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(health)
                .environmentObject(sync)
                .environmentObject(runSession)
                .preferredColorScheme(.dark)
                .tint(Theme.gold)
        }
        .modelContainer(Persistence.container)
    }
}

/// How health data reaches the app.
enum DataSourceMode: String, CaseIterable, Identifiable {
    /// Free route: Apple Health export file + a daily Shortcuts automation.
    case importAndShortcut
    /// Paid route: live HealthKit (needs the Apple Developer Program entitlement).
    case liveHealthKit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .importAndShortcut: return "Health export + Shortcut"
        case .liveHealthKit: return "Live Apple Health"
        }
    }

    static let storageKey = "dataSourceMode"
}

struct RootView: View {
    @AppStorage("onboardingDone") private var onboardingDone = false

    var body: some View {
        Group {
            if onboardingDone {
                RootTabView()
            } else {
                OnboardingView { onboardingDone = true }
            }
        }
        .background(Theme.background)
    }
}

struct RootTabView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var sync: HealthSyncService
    @AppStorage(DataSourceMode.storageKey) private var mode: DataSourceMode = .importAndShortcut

    var body: some View {
        TabView {
            HomeView().tabItem { Label("Home", systemImage: "house.fill") }
            RunSetupView().tabItem { Label("Run", systemImage: "figure.run") }
            RecoveryView().tabItem { Label("Recovery", systemImage: "heart.circle.fill") }
            SleepView().tabItem { Label("Sleep", systemImage: "bed.double.fill") }
            ProgressTabView().tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
        }
        .task { await refreshIfLive() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshIfLive() } }
        }
    }

    private func refreshIfLive() async {
        _ = UserSettings.current(in: context)
        if mode == .liveHealthKit {
            await sync.sync(context: context)
        }
    }
}
