import CoreLocation
import Foundation

struct RoutePoint {
    let coordinate: CLLocationCoordinate2D
    let elevation: Double?
    let time: Date?
}

/// A GPX file parsed into points with simple stats.
struct ParsedRoute {
    let name: String
    let points: [RoutePoint]

    var distanceM: Double {
        guard points.count > 1 else { return 0 }
        var total = 0.0
        for i in 1..<points.count {
            total += RouteMath.distance(points[i - 1].coordinate, points[i].coordinate)
        }
        return total
    }

    var elevationGainM: Double {
        var gain = 0.0
        var last: Double?
        for p in points {
            guard let e = p.elevation else { continue }
            if let l = last, e - l > 1 { gain += e - l } // ignore sub-metre GPS noise
            if last == nil || abs(e - (last ?? e)) > 1 { last = e }
        }
        return gain
    }

    var durationSec: Double? {
        guard let a = points.first?.time, let b = points.last?.time else { return nil }
        return b.timeIntervalSince(a)
    }

    /// Pace (sec/km) for each segment of about `metres`, used to colour the line.
    func segments(every metres: Double = 100) -> [(coordinates: [CLLocationCoordinate2D], paceSecPerKm: Double?)] {
        guard points.count > 1 else { return [] }
        var out: [(coordinates: [CLLocationCoordinate2D], paceSecPerKm: Double?)] = []
        var current: [CLLocationCoordinate2D] = [points[0].coordinate]
        var dist = 0.0
        var startTime = points[0].time
        for i in 1..<points.count {
            dist += RouteMath.distance(points[i - 1].coordinate, points[i].coordinate)
            current.append(points[i].coordinate)
            if dist >= metres || i == points.count - 1 {
                var pace: Double?
                if let a = startTime, let b = points[i].time, dist > 10 {
                    pace = b.timeIntervalSince(a) / (dist / 1000)
                }
                out.append((current, pace))
                current = [points[i].coordinate]
                dist = 0
                startTime = points[i].time
            }
        }
        return out
    }
}

enum RouteMath {
    /// Haversine distance in metres.
    static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let r = 6_371_000.0
        let dLat = (b.latitude - a.latitude) * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2)
            + cos(a.latitude * .pi / 180) * cos(b.latitude * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }
}

/// Reads <trkpt> and <rtept> points (with <ele> and <time>) from GPX 1.0/1.1.
final class GPXParser: NSObject, XMLParserDelegate {
    private var points: [RoutePoint] = []
    private var name: String?
    private var lat: Double?
    private var lon: Double?
    private var ele: Double?
    private var time: Date?
    private var text = ""
    private var inPoint = false
    private let iso = ISO8601DateFormatter()
    private let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func parse(url: URL) -> ParsedRoute? {
        guard let parser = XMLParser(contentsOf: url) else { return nil }
        let delegate = GPXParser()
        parser.delegate = delegate
        guard parser.parse() || !delegate.points.isEmpty, !delegate.points.isEmpty else { return nil }
        return ParsedRoute(name: delegate.name ?? url.deletingPathExtension().lastPathComponent, points: delegate.points)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        text = ""
        if elementName == "trkpt" || elementName == "rtept" {
            inPoint = true
            lat = attributeDict["lat"].flatMap(Double.init)
            lon = attributeDict["lon"].flatMap(Double.init)
            ele = nil
            time = nil
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "ele" where inPoint:
            ele = Double(value)
        case "time" where inPoint:
            time = isoFrac.date(from: value) ?? iso.date(from: value)
        case "name" where !inPoint && name == nil && !value.isEmpty:
            name = value
        case "trkpt", "rtept":
            if let lat, let lon {
                points.append(RoutePoint(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon), elevation: ele, time: time))
            }
            inPoint = false
        default:
            break
        }
        text = ""
    }
}

/// GPX files live in Documents/Routes, which the Files app shows under "On My iPhone › Pace".
enum RouteStore {
    static var folder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("Routes", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func url(for fileName: String) -> URL {
        folder.appendingPathComponent(fileName)
    }

    struct Entry: Identifiable, Hashable {
        let url: URL
        let modified: Date
        var id: URL { url }
        var isRecordedRun: Bool { url.lastPathComponent.hasPrefix("run-") }
        var displayName: String {
            url.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: "route-", with: "")
                .replacingOccurrences(of: "-", with: " ")
        }
    }

    static func list() -> [Entry] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return urls.filter { $0.pathExtension.lowercased() == "gpx" }.map { url in
            let date = (try? url.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
            return Entry(url: url, modified: date)
        }
        .sorted { $0.modified > $1.modified }
    }

    /// Copies a GPX file picked in the Files app into the Routes folder. Returns the new URL.
    static func importGPX(from source: URL) throws -> URL {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        guard GPXParser.parse(url: source) != nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let base = source.deletingPathExtension().lastPathComponent
        var dest = folder.appendingPathComponent("route-\(base).gpx")
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = folder.appendingPathComponent("route-\(base)-\(n).gpx")
            n += 1
        }
        try FileManager.default.copyItem(at: source, to: dest)
        return dest
    }

    static func delete(_ entry: Entry) {
        try? FileManager.default.removeItem(at: entry.url)
    }
}
