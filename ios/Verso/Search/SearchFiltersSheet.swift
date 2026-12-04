// Search's filters in a sheet (ARCHITECTURE.md, "Verso on the iPhone"), as the Mac's search filters: what the words
// search (smart search, file name, description, text in the photos, as the server offers them), people, a place, the
// dates taken, the media type, and favorites, the archive, photos in no album and a rating. Search runs the search with
// them. For a smart album (`albumName` set) the sheet has its name, its words and its order too, says under them where
// smart albums are kept, and Save keeps it (SmartAlbums).

import SwiftUI

struct SearchFiltersSheet: View {
    let session: LibrarySession
    @State var query: SearchQuery
    let ratingsEnabled: Bool
    /// A smart album's name to start from, which makes the sheet a smart album's.
    var albumName: String? = nil
    /// Keeps the smart album, its rule and its name; true once it is kept.
    var saveAlbum: ((SearchQuery, String) -> Bool)? = nil
    let apply: (SearchQuery) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                if albumName != nil {
                    Section(tr("Smart Album",
                               comment: "The title of the sheet that makes or edits a smart album (a saved search kept as an album), and a group's title on it.")) {
                        TextField(tr("Name",
                                     comment: "A text field on the smart album sheet for the smart album's name."), text: $name)
                            .textInputAutocapitalization(.words)
                        TextField(tr("Words to Look For",
                                     comment: "A text field on the smart album sheet for the words its search looks for."),
                                  text: $query.text)
                    }
                }
                Section(tr("Search By",
                           comment: "A group's title and a picker's name on the search filters sheet: what the typed words search, as the photos' content, file names or descriptions.")) {
                    Picker(tr("Search By",
                              comment: "A group's title and a picker's name on the search filters sheet: what the typed words search, as the photos' content, file names or descriptions."),
                           selection: $query.mode) {
                        ForEach(modes) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                if session.features.facialRecognition {
                    Section(tr("People", context: "page",
                               comment: "People the page or group: the people Immich recognised in the photos, as a tab, title or settings group.")) {
                        SearchPeoplePicker(session: session, query: $query)
                    }
                }
                Section(tr("Place",
                           comment: "A group's title on the search filters sheet: the country, state and city the photos were taken in.")) {
                    SearchSuggestionRow(session: session,
                                        title: tr("Country",
                                                  comment: "A row on the search filters sheet that chooses the country the photos were taken in."),
                                        type: "country", value: $query.country, filters: query)
                    SearchSuggestionRow(session: session,
                                        title: tr("State",
                                                  comment: "A row on the search filters sheet that chooses the state or region the photos were taken in."),
                                        type: "state", value: $query.state, filters: query)
                    SearchSuggestionRow(session: session,
                                        title: tr("City",
                                                  comment: "A row on the search filters sheet that chooses the city the photos were taken in."),
                                        type: "city", value: $query.city, filters: query)
                }
                Section {
                    SearchDateRow(title: tr("From",
                                            comment: "A switch and date on the search filters sheet: the first day the photos were taken on."),
                                  date: $query.takenAfter)
                    SearchDateRow(title: tr("To",
                                            comment: "A switch and date on the search filters sheet: the last day the photos were taken on."),
                                  date: $query.takenBefore)
                } header: {
                    Text(tr("Date Taken",
                            comment: "A group's title on the search filters sheet: the days the photos were taken between."))
                } footer: {
                    if !query.validDates {
                        Text(tr("The start date must precede the end date.",
                                comment: "A warning under the dates on the search filters sheet when the first day is after the last."))
                            .foregroundStyle(.red)
                    }
                }
                Section(tr("Media Type",
                           comment: "A group's title and a picker's name on the search filters sheet: photos, videos or both.")) {
                    Picker(tr("Media Type",
                              comment: "A group's title and a picker's name on the search filters sheet: photos, videos or both."),
                           selection: $query.mediaType) {
                        Text(tr("All",
                                comment: "A choice of media type on the search filters sheet: both photos and videos.")).tag("")
                        Text(tr("Photos", context: "filter",
                                comment: "A filter that shows photos only, not videos, as a choice, a switch or a search suggestion.")).tag("IMAGE")
                        Text(tr("Videos", context: "filter",
                                comment: "A filter that shows videos only, not photos, as a choice, a switch or a search suggestion.")).tag("VIDEO")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Section {
                    Toggle(tr("Favorites Only",
                              comment: "A switch on the search filters sheet that finds only photos marked as favorites."),
                           isOn: $query.favorites)
                    Toggle(tr("In the Archive",
                              comment: "A switch on the search filters sheet that finds only photos in Immich's Archive."),
                           isOn: $query.archived)
                    Toggle(tr("Not in Any Album",
                              comment: "A switch on the search filters sheet that finds only photos in no album."),
                           isOn: $query.notInAlbum)
                    if ratingsEnabled {
                        Picker(tr("Rating", comment: "A picker on the search filters sheet for the star rating the photos have."),
                               selection: $query.rating) {
                            Text(tr("Any",
                                    comment: "A filter's value when it does not narrow the search: any rating, country, state or city.")).tag(nil as Int?)
                            ForEach(1...5, id: \.self) { stars in
                                Text(tr(one: "{count} star", other: "{count} stars", count: stars,
                                        comment: "A choice of star rating on the search filters sheet: photos rated this many stars, from 1 to 5."))
                                    .tag(Optional(stars))
                            }
                        }
                    }
                }
                if albumName != nil {
                    Section(tr("Order",
                               comment: "A group's title and a picker's name on the smart album sheet: the order its photos are shown in.")) {
                        Picker(tr("Order",
                                  comment: "A group's title and a picker's name on the smart album sheet: the order its photos are shown in."),
                               selection: $query.sort) {
                            ForEach(SearchSort.allCases) { sort in
                                Text(sort.title).tag(sort)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                }
                Section {
                    Button(tr("Reset Filters",
                              comment: "A button on the search filters sheet that takes off every filter, keeping the typed words."),
                           role: .destructive) {
                        var cleared = SearchQuery()
                        cleared.text = query.text
                        cleared.mode = query.mode
                        cleared.sort = query.sort
                        query = cleared
                    }
                    .disabled(query.chips.isEmpty)
                } footer: {
                    if albumName != nil {
                        Text(SmartAlbums.keptNote)
                    }
                }
            }
            .navigationTitle(albumName == nil
                             ? tr("Filters",
                                  comment: "The filters set on a search: the title of the sheet that sets them, and a heading above them on the Search page.")
                             : tr("Smart Album",
                                  comment: "The title of the sheet that makes or edits a smart album (a saved search kept as an album), and a group's title on it."))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel",
                              comment: "A button that closes a sheet, dialog or question without doing anything.")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let saveAlbum {
                        Button(tr("Save", comment: "A button that keeps the changes made on the sheet or page it is on.")) {
                            if saveAlbum(query, name) { dismiss() }
                        }
                        .disabled(!query.validDates || !SmartAlbums.canSave(name: name, query: query))
                    } else {
                        Button(tr("Search", context: "verb",
                                  comment: "A button on the search filters sheet that runs the search with the filters set.")) {
                            apply(query)
                            dismiss()
                        }
                        .disabled(!query.validDates || (query.text.trimmingCharacters(in: .whitespaces).isEmpty && query.chips.isEmpty))
                    }
                }
            }
            .onAppear { if name.isEmpty, let albumName { name = albumName } }
            // A place or camera within another: choosing the wider one again clears the narrower, as on the Mac.
            .onChange(of: query.country) { query.state = ""; query.city = "" }
            .onChange(of: query.state) { query.city = "" }
        }
    }

    /// The ways the server can search words: smart search and text in the photos only where it has them on.
    private var modes: [SearchMode] {
        SearchMode.allCases.filter { mode in
            (mode != .context || session.features.smartSearch) && (mode != .ocr || session.features.ocr)
        }
    }
}

/// The people to search for: the first Immich lists, those chosen first, and whom a typed name finds; a tap chooses or
/// lets go. Faces are rounded squares, as every person in Verso.
private struct SearchPeoplePicker: View {
    let session: LibrarySession
    @Binding var query: SearchQuery
    @State private var listed: [Person] = []
    @State private var name = ""
    @State private var found: [Person]?
    @State private var error: String?

    var body: some View {
        TextField(tr("Find a Person",
                     comment: "A search field on the search filters sheet that finds people by name."), text: $name)
            .textInputAutocapitalization(.words)
            .task(id: name) { await find() }
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(shown) { person in
                    let chosen = query.personIDs.contains(person.id)
                    Button {
                        toggle(person)
                    } label: {
                        VStack(spacing: 4) {
                            CollectionsFace(pipeline: session.pipeline, personID: person.id)
                                .frame(width: 60, height: 60)
                                .clipShape(.rect(cornerRadius: 10))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(chosen ? Color.accentColor : .clear, lineWidth: 3)
                                }
                            Group {
                                if person.name.isEmpty {
                                    Text(tr("Unnamed Person",
                                            comment: "Stands for a person Immich recognised in the photos who has no name yet."))
                                } else {
                                    Text(verbatim: person.name)
                                }
                            }
                            .font(.caption)
                            .lineLimit(1)
                        }
                        .frame(width: 72)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
                if found?.isEmpty == true {
                    Text(tr("No one by that name.",
                            comment: "Shown on the search filters sheet when no person has the name typed."))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .task { await loadListed() }
        if let error {
            Text(error).font(.footnote).foregroundStyle(.secondary)
        }
    }

    /// Those chosen first, then whom the name found, or the people listed.
    private var shown: [Person] {
        let candidates = found ?? listed
        let chosen = query.personIDs.sorted().filter { id in !candidates.contains { $0.id == id } }.map { id in
            (listed + (found ?? [])).first { $0.id == id }
                ?? Person(id: id, name: query.personNames[id] ?? "", isHidden: false, isFavorite: nil, birthDate: nil)
        }
        return chosen + candidates
    }

    private func toggle(_ person: Person) {
        if query.personIDs.remove(person.id) == nil {
            query.personIDs.insert(person.id)
            query.personNames[person.id] = person.name.isEmpty ? tr("Unnamed Person",
                                                                    comment: "Stands for a person Immich recognised in the photos who has no name yet.") : person.name
        } else {
            query.personNames[person.id] = nil
        }
    }

    private func loadListed() async {
        guard listed.isEmpty else { return }
        do {
            listed = Array(try await session.client.peoplePage(page: 1, withHidden: false).people.prefix(24))
            error = nil
        } catch {
            session.handle(error)
            self.error = error.localizedDescription
        }
    }

    private func find() async {
        let typed = name.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { found = nil; return }
        do {
            try await Task.sleep(for: .milliseconds(250))
            let result = try await session.client.peoplePage(page: 1, withHidden: false, name: typed)
            try Task.checkCancellation()
            found = result.people
            error = nil
        } catch {
            if !error.isCancellation { session.handle(error); self.error = error.localizedDescription }
        }
    }
}

/// A place filter: its value, and a page of the values Immich has for it, within the wider ones chosen.
private struct SearchSuggestionRow: View {
    let session: LibrarySession
    let title: String
    /// Immich's suggestion type: country, state, city.
    let type: String
    @Binding var value: String
    let filters: SearchQuery

    var body: some View {
        NavigationLink {
            SearchSuggestionList(session: session, title: title, type: type, value: $value, filters: filters)
        } label: {
            LabeledContent(title) {
                if value.isEmpty {
                    Text(tr("Any",
                            comment: "A filter's value when it does not narrow the search: any rating, country, state or city."))
                } else {
                    Text(verbatim: value)
                }
            }
        }
    }
}

private struct SearchSuggestionList: View {
    let session: LibrarySession
    let title: String
    let type: String
    @Binding var value: String
    let filters: SearchQuery
    @Environment(\.dismiss) private var dismiss
    @State private var suggestions: [String]?
    @State private var unavailable = false
    @State private var error: String?
    @State private var filter = ""

    var body: some View {
        List {
            if unavailable {
                // The server lists no suggestions: the value typed.
                TextField(title, text: $value)
                    .onSubmit { dismiss() }
            } else {
                choice(Text(tr("Any",
                               comment: "A filter's value when it does not narrow the search: any rating, country, state or city.")), value: "")
                ForEach((suggestions ?? []).filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) }, id: \.self) { suggestion in
                    choice(Text(verbatim: suggestion), value: suggestion)
                }
            }
        }
        .overlay {
            if suggestions == nil && !unavailable && error == nil {
                ProgressView()
            } else if let error {
                ContentUnavailableView(tr("Suggestions Unavailable",
                                          comment: "A message on a list of countries, states or cities to search by when the server could not give them."),
                                       systemImage: "exclamationmark.triangle", description: Text(error))
            }
        }
        .searchable(text: $filter)
        .navigationTitle(title)
        .task {
            do {
                suggestions = try await session.client.searchSuggestions(type, filters: filters)
            } catch ImmichError.http(404, _) {
                unavailable = true
            } catch {
                session.handle(error)
                self.error = error.localizedDescription
            }
        }
    }

    private func choice(_ label: Text, value choice: String) -> some View {
        Button {
            value = choice
            dismiss()
        } label: {
            HStack {
                label.foregroundStyle(.primary)
                Spacer()
                if value == choice { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
    }
}

/// A date the photos were taken from or to, off until switched on.
private struct SearchDateRow: View {
    let title: String
    @Binding var date: Date?

    var body: some View {
        Toggle(title, isOn: Binding(get: { date != nil }, set: { date = $0 ? Date() : nil }))
        if let current = date {
            DatePicker(title, selection: Binding(get: { current }, set: { date = $0 }), displayedComponents: .date)
        }
    }
}
