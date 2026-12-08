import SwiftUI

/// Step-by-step instructions for the free daily Shortcut.
struct ShortcutGuideView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Apple's Shortcuts app can read Apple Health for free and hand the numbers to Pace. Build it once; an automation then runs it each time you open Pace.")
                    .font(.subheadline)

                guide("1 · Create the shortcut", [
                    "Open Shortcuts, tap +, name it Pace Morning.",
                    "Add Find Health Samples. Type: Heart Rate Variability. Start Date is in the last 12 hours.",
                    "Add Calculate Statistics → Average of Health Samples. Tap the result and rename it HRV.",
                    "Repeat for Resting Heart Rate (last 1 day), Respiratory Rate (last 12 hours), Blood Oxygen (last 12 hours) and Sleeping Wrist Temperature (last 1 day), if your Watch records them.",
                ])

                guide("2 · Sleep", [
                    "Add Find Health Samples. Type: Sleep Analysis. Value is Core. Start Date is in the last 18 hours.",
                    "Add Get Details of Health Sample → Duration, then Calculate Statistics → Sum, then Convert Measurement → hours. Name it Core.",
                    "Repeat for Deep, REM and Awake. Time asleep can stay empty: Pace adds Core + Deep + REM itself.",
                ])

                guide("3 · Send it to Pace", [
                    "Add the action Log Morning Metrics (from Pace).",
                    "Fill each field with the matching variable. Leave a field empty if your Watch doesn't record it.",
                    "Run it once by hand and allow Health access when Shortcuts asks.",
                ])

                guide("4 · Runs from your Watch (optional)", [
                    "In the same shortcut add Find Health Samples. Type: Running Speed. Start Date is in the last 2 days. The Watch only records running speed during runs.",
                    "Add Get Details of Health Sample → Start Date. Name it Speed Dates. Use the samples themselves as Speeds.",
                    "Do the same for Walking + Running Distance (last 2 days) and Heart Rate (last 2 days): Start Dates plus the samples.",
                    "Add Log Watch Runs (from Pace) and fill in the six lists. Pace groups the samples into runs and skips runs it already has.",
                    "With this in place you only need the Health export once, to bring in your history.",
                ])

                guide("5 · Make it automatic", [
                    "Shortcuts → Automation → + → App → Pace → Is Opened → Run Immediately.",
                    "Choose Pace Morning. Each time you open Pace, last night's data arrives within a few seconds.",
                    "An automation at a fixed time can fail while the iPhone is locked, because Apple Health is encrypted until you unlock. Opening Pace avoids that.",
                ])

                Panel {
                    Text("Check what arrived in Settings › Stored health data. If a value looks wrong (for example sleep in seconds instead of hours), change the Convert step.")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(20)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Daily Shortcut")
    }

    private func guide(_ title: String, _ lines: [String]) -> some View {
        Panel {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).foregroundStyle(Theme.gold)
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•").foregroundStyle(Theme.secondaryText)
                        Text(line).font(.subheadline)
                    }
                }
            }
        }
    }
}
