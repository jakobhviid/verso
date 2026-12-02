import SwiftUI

/// Search's filters in a sheet; for a smart album (`albumName` set), its name, words, where they are looked for and its
/// order above them, where smart albums are kept under them, and Save.
struct SearchFiltersView: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Binding var query: SearchQuery
    let ratingsEnabled: Bool
    var albumName: Binding<String>? = nil
    let apply: () -> Void
    @State private var peopleName = ""
    /// The people read so far, in Immich's order: favorites, then those in the most photos.
    @State private var people: [Person] = []
    @State private var page = 1
    @State private var hasMorePeople = true
    @State private var loadingPeople = false
    @State private var peopleError: String?
    /// Show All: every person, read as the row scrolls; otherwise the first twelve.
    @State private var showingAllPeople = false
    /// Whom a typed name found on the server, anyone in the library; nil while no name is typed.
    @State private var foundPeople: [Person]?

    /// As on Linux (ARCHITECTURE.md, "Verso on the Mac"): the first twelve with any already picked, or everyone after
    /// Show All, or whom a typed name found. Only the faces shown are read, so a library naming hundreds reads twelve
    /// pictures.
    private var shownPeople: [Person] {
        if let foundPeople { return foundPeople }
        let listed = showingAllPeople ? people : Array(people.prefix(12))
        let picked = query.personIDs.sorted().filter { id in !listed.contains { $0.id == id } }.map { id in
            people.first { $0.id == id } ?? Person(id: id, name: query.personNames[id] ?? "", isHidden: false, isFavorite: nil, birthDate: nil)
        }
        return picked + listed
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(albumName == nil ? tr("Search Filters", comment: "The title of the sheet of search filters.") : tr("Smart Album", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): its title when it makes or edits a smart album, Verso's saved search shown among the albums; also the placeholder of its name.")).font(.title2.bold())
                Spacer()
                Button(tr("Reset", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): a button that clears every filter.")) {
                    let text = query.text; let mode = query.mode; let sort = query.sort
                    query = SearchQuery(); query.text = text; query.mode = mode; query.sort = sort
                }
            }.padding()
            Form {
                if let albumName {
                    Section {
                        TextField(tr("Name", comment: "A label or column for an item's name."), text: albumName, prompt: Text(tr("Smart Album", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): its title when it makes or edits a smart album, Verso's saved search shown among the albums; also the placeholder of its name.")))
                        TextField(tr("Words", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the label of the field for the words to search for."), text: $query.text, prompt: Text(tr("Any", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the placeholder of a field or the choice that leaves a filter open, anything matches.")))
                        Picker(tr("Search By", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the label of the choice of what the words are matched against."), selection: $query.mode) {
                            ForEach(SearchMode.allCases.filter { ($0 != .context || session.features.smartSearch) && ($0 != .ocr || session.features.ocr) }) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        Picker(tr("Order", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the label of the choice of the results' order."), selection: $query.sort) {
                            ForEach(SearchSort.allCases) { sort in Text(sort.title).tag(sort) }
                        }
                    }
                }
                if session.features.facialRecognition {
                    Section(tr("People", context: "filter", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the heading of the people and pets the photos must show.")) {
                        TextField(tr("Find a Person", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the label of the field that finds a person or pet by name."), text: $peopleName, prompt: Text(tr("Name", comment: "A label or column for an item's name.")))
                            .task(id: peopleName) { await findPeople() }
                        ScrollView(.horizontal) {
                            LazyHStack {
                                ForEach(shownPeople) { person in
                                    SearchPersonButton(person: person, selected: query.personIDs.contains(person.id)) {
                                        query.personNames[person.id] = person.name.isEmpty ? tr("Unnamed Person", comment: "Shown for a person or pet Immich recognised that has no name yet.") : person.name
                                        if !query.personIDs.insert(person.id).inserted { query.personIDs.remove(person.id) }
                                    }
                                    .onAppear {
                                        if showingAllPeople, foundPeople == nil, person.id == people.last?.id { Task { await loadPeople() } }
                                    }
                                }
                                if foundPeople == nil, !showingAllPeople, people.count > 12 || hasMorePeople {
                                    Button(tr("Show All", comment: "A button or link that shows every item of a section that shows only a few.")) { showingAllPeople = true; Task { await loadPeople() } }
                                }
                                if foundPeople?.isEmpty == true {
                                    Text(tr("No one by that name.", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): no person or pet has the name typed.")).foregroundStyle(.secondary)
                                }
                            }.padding(.vertical, 4)
                        }.frame(height: 90)
                        if let peopleError { Text(peopleError).foregroundStyle(.secondary) }
                    }
                }
                Section(tr("Location", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the heading of the filters by country, state and city.")) {
                    SearchSuggestionField(title: tr("Country", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the field for the country the photos were taken in."), type: "country", value: $query.country, filters: query)
                    SearchSuggestionField(title: tr("State", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the field for the state or region the photos were taken in."), type: "state", value: $query.state, filters: query)
                    SearchSuggestionField(title: tr("City", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the field for the city the photos were taken in."), type: "city", value: $query.city, filters: query)
                }
                Section(tr("Camera", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the heading of the filters by camera make, model and lens.")) {
                    SearchSuggestionField(title: tr("Make", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the field for the camera's maker."), type: "camera-make", value: $query.make, filters: query)
                    SearchSuggestionField(title: tr("Model", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the field for the camera's model."), type: "camera-model", value: $query.model, filters: query)
                    SearchSuggestionField(title: tr("Lens", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the field for the camera's lens."), type: "camera-lens-model", value: $query.lensModel, filters: query)
                }
                Section(tr("Date Taken", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the heading of the filters by the day the photos were taken.")) {
                    SearchDateFilter(title: tr("After", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the field for the day the photos were taken after."), date: $query.takenAfter)
                    SearchDateFilter(title: tr("Before", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the field for the day the photos were taken before."), date: $query.takenBefore)
                    if !query.validDates { Text(tr("The start date must precede the end date.", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): when After is later than Before.")).foregroundStyle(.red) }
                }
                Section {
                    Picker(tr("Media Type", comment: "In a photo grid's View Options menu: the heading of the choice of photos, videos or both."), selection: $query.mediaType) {
                        Text(tr("All", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the choice of photos and videos both.")).tag(""); Text(tr("Photos", context: "filter", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the choice of photos only.")).tag("IMAGE"); Text(tr("Videos", context: "filter", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the choice of videos only.")).tag("VIDEO")
                    }
                    Toggle(tr("Not in an album", comment: "In Search, a chip for a filter in use, which removes it when clicked. Only photos in no album."), isOn: $query.notInAlbum)
                    Toggle(tr("Archived", comment: "In Search, a chip for a filter in use, which removes it when clicked. Only photos in Immich's Archive."), isOn: $query.archived)
                    Toggle(tr("Favorites", context: "filter", comment: "In Search, a chip for a filter in use, which removes it when clicked. Only photos marked as favorites."), isOn: $query.favorites)
                    if ratingsEnabled {
                        Picker(tr("Rating", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the label of the choice of the photos' star rating."), selection: $query.rating) {
                            Text(tr("Any", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the placeholder of a field or the choice that leaves a filter open, anything matches.")).tag(nil as Int?)
                            ForEach(1...5, id: \.self) { Text(tr(one: "{count} star", other: "{count} stars", count: $0, comment: "In Search, a chip for a filter in use, which removes it when clicked. Photos rated this many stars.")).tag(Optional($0)) }
                        }
                    }
                } header: {
                    Text(tr("Display", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the heading of the choices of how the results show."))
                } footer: {
                    if albumName != nil {
                        Text(SmartAlbums.keptNote).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything.")) { dismiss() }.keyboardShortcut(.cancelAction)
                if let albumName {
                    Button(tr("Save", comment: "A button that saves the changes made in a sheet or form."), action: apply).keyboardShortcut(.defaultAction)
                        .disabled(!query.validDates || !SmartAlbums.canSave(name: albumName.wrappedValue, query: query))
                } else {
                    Button(tr("Search", context: "verb", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the button that searches with the filters chosen."), action: apply).keyboardShortcut(.defaultAction).disabled(!query.validDates)
                }
            }.padding()
        }
        .frame(width: 560, height: 680)
        .task { if session.features.facialRecognition { await loadPeople() } }
        .onChange(of: query.country) { query.state = ""; query.city = "" }
        .onChange(of: query.state) { query.city = "" }
        .onChange(of: query.make) { query.model = ""; query.lensModel = "" }
        .onChange(of: query.model) { query.lensModel = "" }
    }

    private func loadPeople() async {
        guard !loadingPeople, hasMorePeople else { return }
        loadingPeople = true
        defer { loadingPeople = false }
        do {
            let result = try await session.client.peoplePage(page: page, withHidden: false)
            let known = Set(people.map(\.id))
            people += result.people.filter { !known.contains($0.id) }
            hasMorePeople = result.hasNextPage ?? (result.people.count == 100)
            page += 1; peopleError = nil
        } catch { session.handle(error); peopleError = error.localizedDescription }
    }

    /// Whom a typed name finds, asked of the server a moment after typing stops.
    private func findPeople() async {
        let name = peopleName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { foundPeople = nil; return }
        do {
            try await Task.sleep(for: .milliseconds(250))
            let result = try await session.client.peoplePage(page: 1, withHidden: false, name: name)
            try Task.checkCancellation()
            foundPeople = result.people
            peopleError = nil
        } catch {
            if !error.isCancellation { session.handle(error); peopleError = error.localizedDescription }
        }
    }
}

private struct SearchSuggestionField: View {
    @Environment(LibrarySession.self) private var session
    let title: String
    let type: String
    @Binding var value: String
    let filters: SearchQuery
    @State private var suggestions: [String] = []
    @State private var unavailable = false
    @State private var errorMessage: String?

    private var dependencies: [String] {
        [type, type == "state" || type == "city" ? filters.country : "", type == "city" ? filters.state : "",
         type == "camera-model" || type == "camera-lens-model" ? filters.make : "",
         type == "camera-lens-model" ? filters.model : ""]
    }

    var body: some View {
        HStack {
            TextField(title, text: $value)
            if !unavailable {
                Menu {
                    Button(tr("Any", comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the placeholder of a field or the choice that leaves a filter open, anything matches.")) { value = "" }
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button(suggestion) { value = suggestion }
                    }
                    if let errorMessage { Text(errorMessage) }
                } label: { Image(systemName: "chevron.down") }
                .menuStyle(.borderlessButton).modifier(SuggestionMenuIndicator()).fixedSize().accessibilityLabel(tr("{field} suggestions", ["field": title], comment: "In the sheet of search filters (also the sheet that makes or edits a smart album): the accessibility label of the menu of values the server suggests for a field. {field} is the field's name, as City."))
            }
        }
        .task(id: dependencies) {
            suggestions = []
            do {
                try await Task.sleep(for: .milliseconds(250))
                let result = try await session.client.searchSuggestions(type, filters: filters)
                try Task.checkCancellation()
                suggestions = result; errorMessage = nil
            }
            catch ImmichError.http(404, _) { unavailable = true }
            catch { if !error.isCancellation { session.handle(error); errorMessage = error.localizedDescription } }
        }
    }
}

private struct SearchDateFilter: View {
    let title: String
    @Binding var date: Date?
    var body: some View {
        HStack {
            Toggle(title, isOn: Binding(get: { date != nil }, set: { date = $0 ? Date() : nil }))
            if date != nil {
                DatePicker(title, selection: Binding(get: { date ?? Date() }, set: { date = $0 }), displayedComponents: .date).labelsHidden()
            }
        }
    }
}

private struct SearchPersonButton: View {
    @Environment(LibrarySession.self) private var session
    let person: Person
    let selected: Bool
    let action: () -> Void
    @State private var image: CGImage?
    var body: some View {
        Button(action: action) {
            VStack {
                PersonShape().fill(.quaternary).overlay {
                    if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() }
                }.clipShape(PersonShape()).frame(width: 48, height: 48)
                    .overlay { PersonShape().stroke(selected ? Color.accentColor : .clear, lineWidth: 3) }
                Text(person.name.isEmpty ? tr("Unnamed Person", comment: "Shown for a person or pet Immich recognised that has no name yet.") : person.name).lineLimit(1).font(.caption)
            }.frame(width: 85)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .task(id: person.id) { image = await session.pipeline.personThumbnail(person.id) }
    }
}

/// macOS 15 adds its own indicator next to the chevron label, showing two chevrons.
private struct SuggestionMenuIndicator: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) { content } else { content.menuIndicator(.hidden) }
    }
}
