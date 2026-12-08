import Foundation

/// Imports the file you get from Health app > profile picture > Export All Health Data.
/// Unzip export.zip in the Files app first, then pick apple_health_export/export.xml.
/// The file can be hundreds of MB, so it is streamed, and the very large heart-rate
/// series is skipped (runs keep their average and maximum heart rate).
enum HealthExportImporter {
    struct Result {
        var snapshot: HealthSnapshot
        var recordsRead: Int
        var firstDay: Date?
        var lastDay: Date?
    }

    enum ImportError: LocalizedError {
        case unreadable, parse(String)

        var errorDescription: String? {
            switch self {
            case .unreadable: return "That file couldn't be opened. Pick export.xml from the unzipped export folder."
            case .parse(let message): return "The export couldn't be read: \(message)"
            }
        }
    }

    /// Parses the export on a background thread.
    static func parse(url: URL, calendar: Calendar = .current) async throws -> Result {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            guard let stream = InputStream(url: url) else { throw ImportError.unreadable }
            let delegate = ExportParserDelegate(calendar: calendar)
            let parser = XMLParser(stream: stream)
            parser.delegate = delegate
            parser.shouldResolveExternalEntities = false
            if !parser.parse(), delegate.recordsRead == 0 {
                throw ImportError.parse(parser.parserError?.localizedDescription ?? "unknown error")
            }
            let snapshot = delegate.makeSnapshot()
            let days = snapshot.daysWithData(calendar: calendar)
            return Result(snapshot: snapshot, recordsRead: delegate.recordsRead, firstDay: days.min(), lastDay: days.max())
        }.value
    }
}

private final class ExportParserDelegate: NSObject, XMLParserDelegate {
    let calendar: Calendar
    private(set) var recordsRead = 0

    // type -> day -> source -> total. Summing per source and keeping the largest
    // source stops iPhone and Watch step counts being added together.
    private var sums: [String: [Date: [String: Double]]] = [:]
    private var restingHR: [Date: [Double]] = [:]
    private var hrv: [RawSample] = []
    private var resp: [RawSample] = []
    private var spo2: [RawSample] = []
    private var temp: [RawSample] = []
    private var sleep: [RawSleep] = []
    private var runs: [RawRun] = []

    private var workout: RawRun?

    init(calendar: Calendar) { self.calendar = calendar }

    private static let summed: Set<String> = [
        "HKQuantityTypeIdentifierStepCount",
        "HKQuantityTypeIdentifierActiveEnergyBurned",
        "HKQuantityTypeIdentifierBasalEnergyBurned",
        "HKQuantityTypeIdentifierAppleExerciseTime",
        "HKQuantityTypeIdentifierDistanceWalkingRunning",
    ]

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                qualifiedName: String?, attributes a: [String: String] = [:]) {
        switch element {
        case "Record":
            handleRecord(a)
        case "Workout":
            guard a["workoutActivityType"] == "HKWorkoutActivityTypeRunning",
                  let start = a["startDate"].flatMap(ExportDate.parse),
                  let end = a["endDate"].flatMap(ExportDate.parse) else { return }
            var duration = Double(a["duration"] ?? "") ?? end.timeIntervalSince(start)
            if a["durationUnit"] == "min" { duration *= 60 } else if a["durationUnit"] == "hr" { duration *= 3600 }
            let device = (a["device"] ?? "") + (a["sourceName"] ?? "")
            var run = RawRun(id: ExportDate.stableID(start: start, end: end), start: start, end: end,
                             distanceM: 0, movingSec: duration,
                             source: device.contains("Watch") ? .watch : .other)
            // Older exports put totals on the Workout element itself.
            if let d = Double(a["totalDistance"] ?? "") {
                run.distanceM = Units.metres(d, unit: a["totalDistanceUnit"])
            }
            if let e = Double(a["totalEnergyBurned"] ?? "") {
                run.activeKcal = Units.kcal(e, unit: a["totalEnergyBurnedUnit"])
            }
            workout = run
        case "WorkoutStatistics":
            guard workout != nil else { return }
            switch a["type"] {
            case "HKQuantityTypeIdentifierDistanceWalkingRunning":
                if let s = Double(a["sum"] ?? "") { workout?.distanceM = Units.metres(s, unit: a["unit"]) }
            case "HKQuantityTypeIdentifierActiveEnergyBurned":
                if let s = Double(a["sum"] ?? "") { workout?.activeKcal = Units.kcal(s, unit: a["unit"]) }
            case "HKQuantityTypeIdentifierHeartRate":
                workout?.avgHR = Double(a["average"] ?? "")
                workout?.maxHR = Double(a["maximum"] ?? "")
            default:
                break
            }
        case "MetadataEntry":
            guard workout != nil, a["key"] == "HKElevationAscended", let raw = a["value"] else { return }
            let parts = raw.split(separator: " ")
            if let v = Double(parts.first ?? "") {
                workout?.elevationGainM = Units.metres(v, unit: parts.count > 1 ? String(parts[1]) : "m")
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        if element == "Workout", let run = workout {
            runs.append(run)
            workout = nil
        }
    }

    private func handleRecord(_ a: [String: String]) {
        guard let type = a["type"] else { return }
        // Skip the huge types before parsing any dates.
        if type == "HKQuantityTypeIdentifierHeartRate" { return }

        let isSummed = Self.summed.contains(type)
        let interesting = isSummed || [
            "HKQuantityTypeIdentifierRestingHeartRate",
            "HKQuantityTypeIdentifierHeartRateVariabilitySDNN",
            "HKQuantityTypeIdentifierRespiratoryRate",
            "HKQuantityTypeIdentifierOxygenSaturation",
            "HKQuantityTypeIdentifierAppleSleepingWristTemperature",
            "HKCategoryTypeIdentifierSleepAnalysis",
        ].contains(type)
        guard interesting,
              let start = a["startDate"].flatMap(ExportDate.parse),
              let end = a["endDate"].flatMap(ExportDate.parse) else { return }
        recordsRead += 1

        if type == "HKCategoryTypeIdentifierSleepAnalysis" {
            guard let stage = Self.sleepStage(a["value"]) else { return }
            let source = (a["device"] ?? "") + (a["sourceName"] ?? "")
            sleep.append(RawSleep(start: start, end: end, stage: stage, fromWatch: source.contains("Watch")))
            return
        }

        guard let value = Double(a["value"] ?? "") else { return }
        let unit = a["unit"]

        if isSummed {
            let day = calendar.startOfDay(for: start)
            let source = a["sourceName"] ?? "?"
            let converted: Double
            switch type {
            case "HKQuantityTypeIdentifierActiveEnergyBurned", "HKQuantityTypeIdentifierBasalEnergyBurned":
                converted = Units.kcal(value, unit: unit)
            case "HKQuantityTypeIdentifierDistanceWalkingRunning":
                converted = Units.metres(value, unit: unit)
            default:
                converted = value
            }
            sums[type, default: [:]][day, default: [:]][source, default: 0] += converted
            return
        }

        let sample = RawSample(start: start, end: end, value: value)
        switch type {
        case "HKQuantityTypeIdentifierRestingHeartRate":
            restingHR[calendar.startOfDay(for: start), default: []].append(value)
        case "HKQuantityTypeIdentifierHeartRateVariabilitySDNN":
            hrv.append(sample)
        case "HKQuantityTypeIdentifierRespiratoryRate":
            resp.append(sample)
        case "HKQuantityTypeIdentifierOxygenSaturation":
            // Stored as a fraction (0.97) in the export.
            spo2.append(RawSample(start: start, end: end, value: value <= 1 ? value * 100 : value))
        case "HKQuantityTypeIdentifierAppleSleepingWristTemperature":
            temp.append(RawSample(start: start, end: end, value: unit == "degF" ? (value - 32) * 5 / 9 : value))
        default:
            break
        }
    }

    private static func sleepStage(_ value: String?) -> SleepStage? {
        switch value {
        case "HKCategoryValueSleepAnalysisInBed": return .inBed
        case "HKCategoryValueSleepAnalysisAwake": return .awake
        case "HKCategoryValueSleepAnalysisAsleep", "HKCategoryValueSleepAnalysisAsleepUnspecified": return .asleepUnspecified
        case "HKCategoryValueSleepAnalysisAsleepCore": return .core
        case "HKCategoryValueSleepAnalysisAsleepDeep": return .deep
        case "HKCategoryValueSleepAnalysisAsleepREM": return .rem
        default: return nil
        }
    }

    func makeSnapshot() -> HealthSnapshot {
        func largestSource(_ type: String) -> [Date: Double] {
            (sums[type] ?? [:]).mapValues { $0.values.max() ?? 0 }
        }
        var s = HealthSnapshot()
        s.steps = largestSource("HKQuantityTypeIdentifierStepCount")
        s.activeKcal = largestSource("HKQuantityTypeIdentifierActiveEnergyBurned")
        s.basalKcal = largestSource("HKQuantityTypeIdentifierBasalEnergyBurned")
        s.exerciseMin = largestSource("HKQuantityTypeIdentifierAppleExerciseTime")
        s.walkRunM = largestSource("HKQuantityTypeIdentifierDistanceWalkingRunning")
        s.restingHR = restingHR.mapValues { $0.reduce(0, +) / Double($0.count) }
        s.hrv = hrv
        s.respiratoryRate = resp
        s.spo2 = spo2
        s.wristTemp = temp
        s.sleep = sleep
        s.runs = runs
        return s
    }
}

enum Units {
    static func metres(_ value: Double, unit: String?) -> Double {
        switch unit {
        case "km": return value * 1000
        case "mi": return value * 1609.344
        case "cm": return value / 100
        case "ft": return value * 0.3048
        default: return value
        }
    }

    static func kcal(_ value: Double, unit: String?) -> Double {
        unit == "kJ" ? value / 4.184 : value
    }
}

/// Fast parser for the export's "2024-03-01 06:12:45 +1300" dates.
/// DateFormatter is too slow for millions of records.
enum ExportDate {
    static func parse(_ s: String) -> Date? {
        let u = Array(s.utf8)
        guard u.count >= 25 else { return nil }
        func num(_ from: Int, _ len: Int) -> Int? {
            var v = 0
            for i in from..<(from + len) {
                let c = Int(u[i]) - 48
                guard c >= 0 && c <= 9 else { return nil }
                v = v * 10 + c
            }
            return v
        }
        guard let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2),
              let h = num(11, 2), let mi = num(14, 2), let se = num(17, 2),
              let oh = num(21, 2), let om = num(23, 2) else { return nil }
        let sign = u[20] == UInt8(ascii: "-") ? -1 : 1

        // Days from 1970-01-01 (Howard Hinnant's days_from_civil).
        let yy = mo <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let mp = (mo + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146097 + doe - 719468

        let seconds = days * 86400 + h * 3600 + mi * 60 + se - sign * (oh * 3600 + om * 60)
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    /// A stable ID for an exported workout, so importing twice doesn't duplicate it.
    static func stableID(start: Date, end: Date) -> UUID {
        var a = UInt64(bitPattern: Int64(start.timeIntervalSince1970))
        var b = UInt64(bitPattern: Int64(end.timeIntervalSince1970))
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            bytes[i] = UInt8(a & 0xFF); a >>= 8
            bytes[8 + i] = UInt8(b & 0xFF); b >>= 8
        }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
