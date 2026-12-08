# Pace: private running, recovery and sleep app

A personal iPhone app (SwiftUI, SwiftData, Swift Charts, App Intents) inspired by Strava and WHOOP.
Single user, no server, no accounts, no analytics. All data stays on the iPhone.

**Status: Phase 1 (foundation) plus the Phase 2 run tracker.** This code has not been compiled yet: it was written on a Linux machine
without Xcode. The first real compile happens in GitHub Actions (below). Expect a round of small
compile fixes on the first run.

## The $0 route and what it means

Apple only grants the HealthKit entitlement (live Apple Health access) and reliable Watch app installs
to the paid Apple Developer Program (USD 99/year). This project is built for the free route:

| Need | Free route (this build) |
| --- | --- |
| Build the app | GitHub Actions free macOS runner, no Mac needed |
| Install on iPhone | Sideloadly on Windows, signed with a free Apple ID, re-signed every 7 days |
| Health history | Import Apple Health's *Export All Health Data* file |
| Daily health data | A Shortcuts automation runs **Log Morning Metrics** each time you open Pace |
| Runs on the Watch | The Run tab sends a pace-alert run or a Pacer run (ahead/behind your finish time) to the Watch's Workout app with WorkoutKit. The Watch records GPS and heart rate on its own and buzzes when you're off pace |
| Runs into Pace | The daily Shortcut's **Log Watch Runs** step (experimental) finds runs from the Watch's running-speed samples. The Health export is then only needed once, for history |
| Green/red on the Watch | Start the run in Pace on the iPhone and carry it. A Live Activity shows the green/red card on the Lock Screen and in the Watch Smart Stack (iOS 18 / watchOS 11+), and the Watch buzzes on every colour change. No live heart rate |
| Custom Watch app | Not possible on a free account |

The live HealthKit sync code (`HealthSyncService`) is already written. If the app is ever signed by a paid
team, choose *Live Apple Health* in Settings and it takes over.

## Phase 1 contents

- Dark five-tab app: Home, Run, Recovery, Sleep, Progress, plus Settings.
- `HealthExportImporter`: streams `export.xml` (hundreds of MB) and builds one row per day: HRV, resting HR,
  respiratory rate, wrist temperature, blood oxygen, sleep stages, steps, energy, exercise minutes, distance,
  and every running workout.
- `LogMorningMetricsIntent`: a Shortcuts action that saves last night's values without opening the app.
- `DailyMetricsWriter` + SwiftData models (`DailyMetrics`, `RunRecord`, `UserSettings`).
- Personal baselines (30-day mean and ±1 SD) and a 14-night calibration counter on the Recovery tab.
  The recovery score itself is Phase 3.
- Live run (`PaceEngine`, `RunSession`, `LiveRunView`): iPhone GPS with filtering, 10-second smoothing,
  hysteresis so the colour doesn't flicker, auto-pause, km splits, ahead/behind, catch-up pace, spoken cues,
  and a GPX file per run in Files › Pace › Routes.
- Live Activity extension (`PaceLiveActivity`): Lock Screen, Dynamic Island and Apple Watch Smart Stack card,
  tinted green or red, with an alert (Watch buzz) on each colour change.
- Pace preferences (target, tolerance, distance goal, alerts) and **Send to Apple Watch**: pace-alert and Pacer runs scheduled into the Watch's Workout app (`WatchWorkoutSender`). The iPhone GPS run screen is Phase 2.

## Build it (no Mac)

1. Push this folder to a GitHub repository (private is fine).
2. Open the repository's **Actions** tab, choose **Build unsigned IPA**, then **Run workflow**.
   It also runs on every push to `main`.
3. When it finishes (about 5 to 10 minutes), download the **PaceApp-unsigned-ipa** artifact and unzip it.

GitHub's free plan covers this: private repositories get a monthly allowance (roughly 190 macOS minutes),
public repositories are free. With no card on file, builds simply stop if the allowance runs out.

If the build fails, copy the red error lines from the log and send them over.

## Install it from Windows

1. Install the **web versions** of iTunes and iCloud from Apple's website (uninstall the Microsoft Store
   versions first), then install Sideloadly from sideloadly.io.
2. Connect the iPhone by USB, unlock it and tap **Trust**.
3. Open Sideloadly, drag in `PaceApp-unsigned.ipa`, enter an Apple ID and press **Start**.
   Tip: a separate free Apple ID used only for signing keeps your main account out of third-party tools.
4. On the iPhone: Settings › General › VPN & Device Management › trust your Apple ID.
   On iOS 16 and later, also turn on Settings › Privacy & Security › Developer Mode and restart.
5. Free signing expires after 7 days. Turn on Sideloadly's **auto-refresh** for Pace (in its app list) so it
   re-signs every few days over Wi-Fi by itself. That needs the PC switched on, on the same Wi-Fi as the iPhone,
   with Apple's Bonjour service installed. Reinstalling over the top keeps all your data.

**New builds:** `tools/update-pace.ps1 -Repo <you>/<repo>` downloads the newest build from GitHub and opens
Sideloadly (one-time setup: `winget install --id GitHub.cli` then `gh auth login`).

**No PC at all:** SideStore re-signs on the iPhone itself, but setup is harder and it uses one of the
3 free app slots. Not tested with Pace yet.

Free Apple IDs can have at most 3 sideloaded apps at once and 10 new app IDs a week. Pace uses 2 (the app and its Live Activity). Requires iOS 18 or later.

## Set it up on the iPhone

1. Health app › your picture › **Export All Health Data**. Save the zip to Files and tap it to unzip.
2. In Pace, **Choose export.xml** and pick `apple_health_export/export.xml`.
3. Follow **Set up the daily Shortcut** in the app (Settings or onboarding).

## Phase 1 test (gate to Phase 2)

- [ ] App installs and opens on the iPhone.
- [ ] Export import finishes and shows at least 60 days.
- [ ] Settings › Stored health data matches the Health app for 3 spot-checked days.
- [ ] The Shortcut runs on opening Pace and today's HRV, resting HR and sleep appear.
- [ ] Sleep and Progress charts show real nights and runs.
- [ ] A 2 km test run: the screen and Watch card turn green and red at the right moments, without flickering at steady pace.
- [ ] Run tab › Pace-alert run appears in the Watch's Workout app, and the Watch buzzes when you go outside the range.

## Project layout

```
PaceApp.xcodeproj      Xcode 16 project (folder-synchronised groups)
PaceApp/               iPhone app: models, services, views, assets
Shared/                Theme, formatting, baselines, pace engine, Live Activity model, HealthKit wrapper
PaceLiveActivity/      Live Activity widget extension (Lock Screen, Dynamic Island, Watch Smart Stack)
Config/                Entitlements (used only with a paid team)
.github/workflows/     Free cloud build
```

Change `PACE_BUNDLE_ID` in the project build settings if Sideloadly reports the bundle ID is taken.

This is a wellness and fitness tool, not a medical device.
