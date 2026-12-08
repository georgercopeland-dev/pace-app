import SwiftUI

struct OnboardingView: View {
    var onDone: () -> Void
    @EnvironmentObject private var health: HealthService
    @EnvironmentObject private var sync: HealthSyncService
    @Environment(\.modelContext) private var context
    @AppStorage(DataSourceMode.storageKey) private var mode: DataSourceMode = .importAndShortcut
    @State private var liveError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("PACE").font(Theme.number(44)).foregroundStyle(Theme.gold)
                        .shadow(color: Theme.gold.opacity(0.5), radius: 12)
                    Text("Your private running, recovery and sleep system. Everything stays on this iPhone.")
                        .font(.title3).foregroundStyle(Theme.text)
                }
                .padding(.top, 32)

                Panel {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(text: "Step 1 · Bring in your Apple Watch history")
                        ImportHealthView()
                    }
                }

                Panel {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "Step 2 · Daily updates")
                        Text("Set up the free \"Log Morning Metrics\" Shortcut so last night's HRV, resting heart rate and sleep arrive every morning automatically.")
                            .font(.subheadline)
                        NavigationLink("Show me how") { ShortcutGuideView() }
                            .font(.subheadline.bold())
                    }
                }

                Panel {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "Have the paid Apple Developer Program?")
                        Text("Live Apple Health access needs Apple's HealthKit entitlement, which free accounts don't get. If this build was signed with a paid membership, connect it here instead.")
                            .font(.footnote).foregroundStyle(Theme.secondaryText)
                        Button("Connect live Apple Health") {
                            Task { await connectLive() }
                        }
                        .font(.subheadline.bold())
                        if let liveError {
                            Text(liveError).font(.footnote).foregroundStyle(Theme.signalRed)
                        }
                    }
                }

                Button(action: onDone) {
                    Text("Continue").fontWeight(.bold)
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                        .background(Theme.text, in: Capsule())
                        .foregroundStyle(.black)
                }

                Text("A wellness and fitness tool, not a medical device.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
            }
            .padding(20)
        }
        .background(Theme.background.ignoresSafeArea())
        .embedInNavigation()
    }

    @MainActor
    private func connectLive() async {
        do {
            try await health.requestAccess()
            mode = .liveHealthKit
            await sync.sync(context: context)
            onDone()
        } catch {
            liveError = "Apple Health refused the connection (\(error.localizedDescription)). This usually means the app was signed with a free Apple ID. Use the export and Shortcut instead."
        }
    }
}

extension View {
    func embedInNavigation() -> some View {
        NavigationStack { self }
    }
}
