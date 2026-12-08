# Pace: private running, recovery and sleep app

A personal iPhone app (SwiftUI, SwiftData, Swift Charts, App Intents) inspired by Strava and WHOOP.
Single user, no server, no accounts, no analytics. All data stays on the iPhone.

**Status: all five phases are written.** Every push to `main` is compiled by GitHub Actions (Xcode 26),
which produces an unsigned `.ipa` to install with Sideloadly. Nothing has been tested on a real iPhone yet.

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

## What's in it

**Phase 1, foundation.** Dark black-and-gold five-tab app (Home, Run, Recovery, Sleep, Progress) plus Settings.
`HealthExportImporter` streams Apple Health's `export.xml` into one row per day (HRV, resting HR, respiratory rate,
wrist temperature, blood oxygen, sleep stages, steps, energy, exercise minutes) and every running workout.
`LogMorningMetricsIntent` is a Shortcuts action that saves last night's values without opening the app and
answers with today's recovery score.

**Phase 2, live run.** `PaceEngine`, `RunSession`, `LiveRunView`: iPhone GPS with filtering, 10-second smoothing,
hysteresis so the colour doesn't flicker, auto-pause, km splits, ahead/behind, catch-up pace, spoken cues and a
GPX file per run. The `PaceLiveActivity` extension shows the green/red card on the Lock Screen, Dynamic Island and
Apple Watch Smart Stack, and buzzes the Watch on each colour change. **Send to Apple Watch** schedules pace-alert
and Pacer runs into the Watch's Workout app (`WatchWorkoutSender`).

**Phase 3, recovery** (`Analytics/RecoveryEngine.swift`). Each metric is compared with your own previous 30 days:
z = (today − mean) / SD, with HRV on a log scale and signs flipped so higher is better. Each sub-score is
100 / (1 + e^−(1.5z + 0.4)), so an ordinary night is about 60. Weights: HRV 40%, resting HR 25%, sleep vs your
need 25%, respiratory rate 10% (only rises count), renormalised over what was measured. It needs HRV and resting HR
with 14 nights of history, and is marked provisional until 28. Wrist temperature (+0.5 °C), low blood oxygen and a
breathing-rate spike raise flags without changing the score. Zones: green 67+, yellow 34–66, red 33 and under.
The Sleep tab learns your sleep need from the nights before your best-recovered mornings.

**Phase 4, strain and records** (`StrainEngine`, `Records`). Run load is Banister TRIMP from average heart rate,
resting HR and max HR; phone runs without heart rate are estimated from pace against your usual pace and marked
"est.". Other exercise minutes count as light load. Day strain = 21 × (1 − e^(−load/250)). The Strain screen shows
today, 6 weeks of strain and the 7-day vs 28-day load ratio. Records: best 1K, 5K, 10K, half and marathon (from km
splits, or whole runs within 10% of the distance), longest run, biggest week, fastest pace, and Riegel race
predictions.

**Phase 5, goals, routes and analytics.** Weekly, monthly or yearly distance, runs per week and race-time goals
(`Goal` model). Routes screen: every recorded run plus imported GPX files on an Apple map, coloured green/red
against your target pace, with Share GPX. Run detail: map, splits chart, strain, heart rate, records set.
Progress: weekly and monthly km, pace trend with a 5-run average, heart-rate trend, records, predictions.

## Build it (no Mac)

1. The code lives in the private GitHub repository `pace-app`.
2. Open the repository's **Actions** tab, choose **Build unsigned IPA**, then **Run workflow**.
   It also runs on every push to `main`.
3. When it finishes (about 5 to 10 minutes), download the **PaceApp-unsigned-ipa** artifact and unzip it.

GitHub's free plan covers this: private repositories get USD 12 of Actions time a month, which is roughly
190 macOS minutes, or about 30 to 40 builds. With no card on file, builds stop until the next month instead of
charging you. Edits to `.md` files and `tools/` don't trigger a build.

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

## Test checklist

- [ ] App installs and opens on the iPhone.
- [ ] Export import finishes and shows at least 60 days.
- [ ] Settings › Stored health data matches the Health app for 3 spot-checked days.
- [ ] The Shortcut runs on opening Pace, saves today's HRV, resting HR and sleep, and speaks the recovery score.
- [ ] Recovery shows a score (with 14+ nights imported) and the "What drove it" reasons look right.
- [ ] Home's Strain card opens the Strain screen; a hard run day scores higher than a rest day.
- [ ] Progress shows records, predictions, the pace trend and a goal you add.
- [ ] A 2 km test run: the screen and Watch card turn green and red at the right moments, without flickering at steady pace.
- [ ] After the run, its detail shows a map coloured green/red, splits, and Share GPX works.
- [ ] Routes › Import a GPX file from Files and it appears on the map.
- [ ] Run tab › Pace-alert run appears in the Watch's Workout app, and the Watch buzzes when you go outside the range.

## Project layout

```
PaceApp.xcodeproj      Xcode 16 project (folder-synchronised groups)
PaceApp/               iPhone app: models, services, analytics (recovery, strain, records), goals, routes, views
Shared/                Theme, formatting, baselines, pace engine, Live Activity model, HealthKit wrapper
PaceLiveActivity/      Live Activity widget extension (Lock Screen, Dynamic Island, Watch Smart Stack)
Config/                Entitlements (used only with a paid team)
.github/workflows/     Free cloud build
```

Change `PACE_BUNDLE_ID` in the project build settings if Sideloadly reports the bundle ID is taken.

This is a wellness and fitness tool, not a medical device.
