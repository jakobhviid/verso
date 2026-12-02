import MapKit
import SwiftUI

struct MetadataSheet: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let request: MetadataState.Presentation
    @State private var asset: AssetResponse?
    @State private var loaded = false
    @State private var loadError: String?

    private var minimumWidth: CGFloat {
        switch request.kind {
        case .date: return 480
        case .location: return 580
        case .crop: return 680
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let loadError {
                Text(loadError)
                Button(tr("Close", comment: "A button or menu item that closes the window, panel or sheet it is in.")) { dismiss() }
            } else if loaded {
                switch request.kind {
                case .date: MetadataDateEditor(ids: request.ids, asset: asset)
                case .location: MetadataLocationEditor(ids: request.ids, asset: asset)
                case .crop:
                    if let asset { MetadataCropEditor(asset: asset) }
                }
            } else { ProgressView().padding(40) }
        }
        .padding(20)
        // Sized for the editor from the start: a sheet keeps the width it had while loading
        // (on macOS 15 and 27), which clipped the location map and the crop canvas.
        .frame(minWidth: minimumWidth)
        .interactiveDismissDisabled(session.metadata.busy)
        .task {
            do {
                if let id = request.ids.first { asset = try await session.client.asset(id) }
                loaded = true
            } catch { loadError = error.localizedDescription }
        }
    }
}

struct MetadataDateEditor: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let ids: [String]
    let asset: AssetResponse?
    @State private var date = Date()
    @State private var zone = "UTC"
    @State private var zoneTouched = false
    @State private var relative = false
    @State private var minutes = 0
    private var timeZone: TimeZone { TimeZone(identifier: zone) ?? TimeZone(secondsFromGMT: 0)! }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Adjust Date and Time", comment: "The title of the sheet that changes the date and time of the selected photos.")).font(.title2)
            Text(tr(one: "{count} selected item", other: "{count} selected items", count: ids.count, comment: "In the sheet that changes the date and time of the selected photos: how many photos it changes.")).foregroundStyle(.secondary)
            Toggle(tr("Shift each item's date by an offset", comment: "In the sheet that changes the date and time of the selected photos: a switch that moves each photo's date by the same number of minutes, rather than giving them one date."), isOn: $relative.animation(.smooth(duration: 0.25)))
            if relative {
                TextField(tr("Offset in minutes", comment: "In the sheet that changes the date and time of the selected photos: the placeholder of the field for how many minutes to move each date."), value: $minutes, format: .number)
                Text(tr("Positive values move dates later; negative values move them earlier.", comment: "In the sheet that changes the date and time of the selected photos, under the minutes.")).font(.caption)
            } else {
                DatePicker(tr("Date and time", comment: "In the sheet that changes the date and time of the selected photos: the label of the date and time to give them."), selection: $date, displayedComponents: [.date, .hourAndMinute])
                    .environment(\.timeZone, timeZone)
                if ids.count > 1 { Text(tr("All selected items will receive the same date and time.", comment: "In the sheet that changes the date and time of the selected photos, when it gives several photos one date.")).font(.caption) }
            }
            // A closure, not the method itself: Xcode 26's compiler crashed turning it into the binding's setter.
            Picker(tr("Time zone", comment: "In the sheet that changes the date and time of the selected photos: the label of the choice of time zone."), selection: Binding(get: { zone }, set: { changeTimeZone($0) })) {
                if !TimeZone.knownTimeZoneIdentifiers.contains(zone) { Text(zone).tag(zone) }
                ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { name in Text(name).tag(name) }
            }
            if relative && !zoneTouched { Text(tr("Existing time zones will be preserved.", comment: "In the sheet that changes the date and time of the selected photos, when the time zone is not changed.")).font(.caption) }
            Text(tr("UTC offset: {minutes} minutes", ["minutes": (timeZone.secondsFromGMT(for: date) / 60).formatted()], comment: "In the sheet that changes the date and time of the selected photos: how far the chosen time zone is from UTC. {minutes} is a number, maybe negative.")).font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything.")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Adjust", comment: "In the sheet that changes the date and time of the selected photos: the button that makes the change.")) {
                    let formatter = ISO8601DateFormatter()
                    formatter.timeZone = timeZone
                    let update = relative
                        ? MetadataUpdate(ids: ids, dateTimeRelative: minutes, timeZone: zoneTouched ? zone : nil)
                        : MetadataUpdate(ids: ids, dateTimeOriginal: formatter.string(from: date), timeZone: zone)
                    Task { if await session.metadata.update(update, session: session) { dismiss() } }
                }.keyboardShortcut(.defaultAction)
            }
        }
        .disabled(session.metadata.busy)
        .onAppear {
            if let name = asset?.exifInfo?.timeZone, TimeZone(identifier: name) != nil { zone = name }
            date = ImmichDate.parse(asset?.exifInfo?.dateTimeOriginal ?? asset?.fileCreatedAt ?? "") ?? Date()
        }
    }

    private func changeTimeZone(_ name: String) {
        guard let new = TimeZone(identifier: name) else { return }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        calendar.timeZone = new
        if let adjusted = calendar.date(from: components) { date = adjusted }
        zoneTouched = true
        zone = name
    }
}

struct MetadataLocationEditor: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let ids: [String]
    let asset: AssetResponse?
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var position: MapCameraPosition = .automatic
    @State private var error: String?
    @State private var searching = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Assign Location", comment: "The title of the sheet that gives the selected photos a place on the map.")).font(.title2)
            HStack {
                TextField(tr("Search for a place", comment: "In the sheet that gives the selected photos a place on the map: the placeholder of the field to search for a place by name."), text: $query).onSubmit { search() }
                Button(tr("Search", context: "verb", comment: "In the sheet that gives the selected photos a place on the map: the button that searches for the place typed."), action: search).disabled(searching || query.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let error { Text(error).foregroundStyle(.red) }
            if !results.isEmpty {
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(results.indices, id: \.self) { i in
                            Button(results[i].name ?? tr("Place", context: "noun", comment: "In the sheet that gives the selected photos a place on the map: a place found that has no name.")) {
                                coordinate = results[i].adaptiveCoordinate
                                if let coordinate { position = .region(.init(center: coordinate, latitudinalMeters: 5000, longitudinalMeters: 5000)) }
                            }.buttonStyle(.link)
                        }
                    }
                }.frame(maxHeight: 95)
            }
            MapReader { proxy in
                Map(position: $position) {
                    if let coordinate { Marker(tr("Selected Location", comment: "In the sheet that gives the selected photos a place on the map: the pin's label."), coordinate: coordinate) }
                }
                .mapControls {
                    MapZoomStepper()
                    MapCompass()
                    MapScaleView()
                }
                .onTapGesture { point in
                    if let value = proxy.convert(point, from: .local) {
                        let normalized = metadataCoordinate(latitude: value.latitude, longitude: value.longitude)
                        coordinate = .init(latitude: normalized.latitude, longitude: normalized.longitude)
                    }
                }
            }
            .frame(minWidth: 540, maxWidth: .infinity).frame(height: 330).clipShape(.rect(cornerRadius: 10))
            HStack(alignment: .firstTextBaseline) {
                Text(tr(one: "Click the map to place a pin. Applies to {count} item.", other: "Click the map to place a pin. Applies to {count} items.", count: ids.count, comment: "In the sheet that gives the selected photos a place on the map, under the map. {count} is how many photos it changes."))
                Spacer()
                // Fixed decimal points, as in Immich: a comma decimal separator made "56,23, 9,68" ambiguous.
                if let coordinate {
                    Text(verbatim: String(format: "%.6f, %.6f", coordinate.latitude, coordinate.longitude))
                        .monospacedDigit().textSelection(.enabled)
                }
            }.font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything.")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Assign", comment: "In the sheet that gives the selected photos a place on the map: the button that gives them the place chosen.")) {
                    guard let coordinate else { return }
                    Task {
                        if await session.metadata.update(.init(ids: ids, latitude: coordinate.latitude, longitude: coordinate.longitude), session: session) { dismiss() }
                    }
                }.keyboardShortcut(.defaultAction).disabled(coordinate == nil)
            }
        }
        .disabled(session.metadata.busy)
        .onAppear {
            if ids.count == 1, let lat = asset?.exifInfo?.latitude, let lon = asset?.exifInfo?.longitude {
                coordinate = .init(latitude: lat, longitude: lon)
                position = .region(.init(center: coordinate!, latitudinalMeters: 5000, longitudinalMeters: 5000))
            }
        }
    }

    private func search() {
        searching = true
        error = nil
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        Task {
            defer { searching = false }
            do { results = try await MKLocalSearch(request: request).start().mapItems }
            catch { self.error = error.localizedDescription }
        }
    }
}
