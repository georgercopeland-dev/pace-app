import Foundation

/// Saves each phone-recorded run as a standard GPX file in the app's Documents folder
/// (visible in the Files app), listed on the Routes screen and shareable as GPX.
enum GPXWriter {
    @discardableResult
    static func save(_ fixes: [LocationFix], runID: UUID, start: Date) -> String? {
        guard fixes.count > 1 else { return nil }
        let folder = RouteStore.folder

        let iso = ISO8601DateFormatter()
        var gpx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Pace" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>Run \(iso.string(from: start))</name><type>running</type><trkseg>

        """
        for f in fixes {
            gpx += "<trkpt lat=\"\(f.latitude)\" lon=\"\(f.longitude)\">"
            if let ele = f.altitude { gpx += "<ele>\(String(format: "%.1f", ele))</ele>" }
            gpx += "<time>\(iso.string(from: f.timestamp))</time></trkpt>\n"
        }
        gpx += "</trkseg></trk></gpx>\n"

        let name = "run-\(iso.string(from: start).replacingOccurrences(of: ":", with: "-"))-\(runID.uuidString.prefix(8)).gpx"
        do {
            try gpx.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
            return name
        } catch {
            return nil
        }
    }
}
