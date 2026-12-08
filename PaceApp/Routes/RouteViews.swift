import MapKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Map of a route. With timestamps, each ~100 m piece is green when at or faster than your
/// target pace (plus tolerance) and red when slower; without them the line is gold.
struct RouteMapView: View {
    let route: ParsedRoute
    var targetPace: Double?
    var tolerance: Double = 10
    var height: CGFloat = 260

    private struct Piece: Identifiable {
        let id: Int
        let coordinates: [CLLocationCoordinate2D]
        let color: Color
    }

    private var pieces: [Piece] {
        route.segments().enumerated().map { index, seg in
            var color = Theme.gold
            if let target = targetPace, let pace = seg.paceSecPerKm {
                color = pace <= target + tolerance ? Theme.neonGreen : Theme.signalRed
            }
            return Piece(id: index, coordinates: seg.coordinates, color: color)
        }
    }

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
            ForEach(pieces) { piece in
                MapPolyline(coordinates: piece.coordinates)
                    .stroke(piece.color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if let first = route.points.first {
                Annotation("Start", coordinate: first.coordinate) {
                    Circle().fill(Theme.gold).frame(width: 12, height: 12).overlay(Circle().stroke(.black, lineWidth: 2))
                }
            }
            if let last = route.points.last, route.points.count > 1 {
                Annotation("Finish", coordinate: last.coordinate) {
                    Image(systemName: "flag.checkered").font(.caption.bold()).padding(5)
                        .background(Theme.panel, in: Circle()).foregroundStyle(Theme.paleGold)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Every GPX file: runs recorded on this iPhone and routes imported from elsewhere.
struct RoutesView: View {
    @Query private var settingsRows: [UserSettings]
    @State private var entries: [RouteStore.Entry] = []
    @State private var importing = false
    @State private var importError: String?

    var body: some View {
        List {
            Section {
                Button {
                    importing = true
                } label: {
                    Label("Import a GPX file", systemImage: "square.and.arrow.down")
                }
            } footer: {
                Text("Imported routes and every run recorded in Pace are stored as GPX in Files › On My iPhone › Pace › Routes. Share any of them to Strava, Komoot or a friend.")
            }
            if let importError {
                Text(importError).font(.footnote).foregroundStyle(Theme.signalRed)
            }
            Section(entries.isEmpty ? "No routes yet" : "\(entries.count) routes") {
                ForEach(entries) { entry in
                    NavigationLink {
                        RouteDetailView(entry: entry, targetPace: settingsRows.first?.targetPaceSecPerKm,
                                        tolerance: settingsRows.first?.paceToleranceSec ?? 10)
                    } label: {
                        HStack {
                            Image(systemName: entry.isRecordedRun ? "figure.run" : "map")
                                .foregroundStyle(Theme.gold).frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.isRecordedRun ? "Run" : entry.displayName).font(.subheadline.weight(.semibold))
                                Text(entry.modified.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    offsets.map { entries[$0] }.forEach(RouteStore.delete)
                    entries = RouteStore.list()
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Routes")
        .onAppear { entries = RouteStore.list() }
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.gpxTypes, allowsMultipleSelection: true) { result in
            importError = nil
            switch result {
            case .success(let urls):
                for url in urls {
                    do { _ = try RouteStore.importGPX(from: url) } catch {
                        importError = "\(url.lastPathComponent) isn't a GPX file with track or route points."
                    }
                }
                entries = RouteStore.list()
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
    }

    static var gpxTypes: [UTType] {
        var types: [UTType] = [.xml]
        if let gpx = UTType(filenameExtension: "gpx") { types.insert(gpx, at: 0) }
        return types
    }
}

struct RouteDetailView: View {
    let entry: RouteStore.Entry
    var targetPace: Double?
    var tolerance: Double = 10
    @State private var route: ParsedRoute?
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let route {
                    RouteMapView(route: route, targetPace: targetPace, tolerance: tolerance, height: 340)
                    Panel {
                        HStack {
                            StatTile(title: "Distance", value: Fmt.km(route.distanceM), unit: "km", color: Theme.gold)
                            StatTile(title: "Climb", value: Fmt.number(route.elevationGainM), unit: "m")
                            if let d = route.durationSec, d > 0 {
                                StatTile(title: "Time", value: Fmt.duration(d))
                            }
                        }
                    }
                    if route.durationSec != nil, targetPace != nil {
                        PaceLegend()
                    }
                    ShareLink(item: entry.url) {
                        Label("Share GPX", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Theme.gold, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .foregroundStyle(.black).font(.headline)
                    }
                } else if loaded {
                    EmptyHint(text: "This file couldn't be read as GPX.")
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(16)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(route?.name ?? entry.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let url = entry.url
            route = await Task.detached { GPXParser.parse(url: url) }.value
            loaded = true
        }
    }
}

struct PaceLegend: View {
    var body: some View {
        HStack(spacing: 16) {
            legend(Theme.neonGreen, "On target pace")
            legend(Theme.signalRed, "Slower than target")
        }
        .font(.caption).foregroundStyle(Theme.secondaryText)
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Capsule().fill(color).frame(width: 18, height: 5)
            Text(text)
        }
    }
}
