import Foundation
import SwiftData

/// One on-device store shared by the app and its Shortcuts actions. Nothing leaves the phone.
@MainActor
enum Persistence {
    static let container: ModelContainer = {
        let schema = Schema([DailyMetrics.self, RunRecord.self, UserSettings.self, Goal.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Could not open the local database: \(error)")
        }
    }()
}
