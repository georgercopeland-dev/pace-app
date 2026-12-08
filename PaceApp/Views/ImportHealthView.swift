import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Imports Apple Health's "Export All Health Data" file.
struct ImportHealthView: View {
    @Environment(\.modelContext) private var context
    @State private var showPicker = false
    @State private var isImporting = false
    @State private var message: String?
    @State private var failed = false
    var onFinished: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                step(1, "Open the Health app, tap your picture, then Export All Health Data. This can take a few minutes.")
                step(2, "Save export.zip to Files, then tap it in Files to unzip it.")
                step(3, "Tap Choose export.xml below and pick apple_health_export › export.xml.")
            }

            Button {
                showPicker = true
            } label: {
                HStack {
                    if isImporting { ProgressView().tint(.black) }
                    Text(isImporting ? "Importing…" : "Choose export.xml").fontWeight(.bold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.gold, in: Capsule())
                .foregroundStyle(.black)
            }
            .disabled(isImporting)

            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(failed ? Theme.signalRed : Theme.gold)
            }
        }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.xml]) { result in
            switch result {
            case .success(let url): Task { await runImport(url) }
            case .failure(let error): show(error.localizedDescription, failed: true)
            }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(Theme.label(13)).foregroundStyle(.black)
                .frame(width: 22, height: 22).background(Theme.gold, in: Circle())
            Text(text).font(.subheadline).foregroundStyle(Theme.text)
        }
    }

    @MainActor
    private func runImport(_ url: URL) async {
        isImporting = true
        defer { isImporting = false }
        do {
            let result = try await HealthExportImporter.parse(url: url)
            let days = result.snapshot.daysWithData(calendar: .current)
            try DailyMetricsWriter.apply(result.snapshot, days: days, context: context)
            UserDefaults.standard.set(Date.now, forKey: "lastExportImport")
            let range: String
            if let first = result.firstDay, let last = result.lastDay {
                range = " from \(first.formatted(date: .abbreviated, time: .omitted)) to \(last.formatted(date: .abbreviated, time: .omitted))"
            } else {
                range = ""
            }
            show("Imported \(result.recordsRead.formatted()) records, \(days.count) days\(range), \(result.snapshot.runs.count) runs.", failed: false)
            onFinished?()
        } catch {
            show(error.localizedDescription, failed: true)
        }
    }

    private func show(_ text: String, failed: Bool) {
        message = text
        self.failed = failed
    }
}
