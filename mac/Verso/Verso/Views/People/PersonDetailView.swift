import SwiftUI

extension Notification.Name {
    static let peopleChanged = Notification.Name("peopleChanged")
    static let personThumbnailChanged = Notification.Name("personThumbnailChanged")
}

struct PersonDetailView: View {
    @Environment(LibrarySession.self) private var session
    @State var person: Person
    @State private var count: Int?
    @State private var editing = false
    @State private var merging = false
    @State private var mergeCandidate: Person?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        // As in Immich, the person's header is where they are recognised and named: the face, the name and birthday
        // edited in place, and how many photos. It scrolls away with the photos, and the toolbar shows the name
        // once it has.
        AssetGridContainer(source: .person(person.id), title: Text(verbatim: person.displayName), headerScrolls: true) {
            header
        }
        // On the photo selected, so in the top bar, after the zoom.
        .environment(\.gridPageControls, GridPageControls(key: person.id + String(busy), view: AnyView(
            Button { useAsFacePhoto() } label: { Label(Self.useAsFacePhoto, systemImage: "person.crop.square") }
                .disabled(grid.selection.count != 1 || busy)
                .help(Self.useAsFacePhoto))))
        .task { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: .peopleChanged, object: session.services)) { _ in
            Task { await reload(); await session.gridModel(for: .person(person.id)).reload() }
        }
        .sheet(isPresented: $editing) {
            PersonEditSheet(person: person) { person = $0; changed() }
        }
        .sheet(isPresented: $merging) {
            PeoplePicker(title: tr("Merge into {name}", ["name": person.displayName],
                                   comment: "The title of the sheet that picks a person to merge into another; {name} is the name of the person merged into."),
                         excludedID: person.id) { mergeCandidate = $0 }
        }
        .confirmationDialog(tr("Merge People?", comment: "The title of the confirmation that asks before merging two people (faces Immich recognized) into one."),
                            isPresented: Binding(get: { mergeCandidate != nil }, set: { if !$0 { mergeCandidate = nil } }), titleVisibility: .visible) {
            Button(tr("Merge", comment: "The button in the confirmation that merges two people into one."), role: .destructive) {
                guard let candidate = mergeCandidate else { return }
                mergeCandidate = nil
                busy = true
                Task {
                    defer { busy = false }
                    do {
                        try await session.client.mergePeople(into: person.id, ids: [candidate.id])
                        changed()
                    } catch { report(error) }
                }
            }
        } message: {
            if let candidate = mergeCandidate {
                Text(tr("All faces of {source} will move to {target}. This cannot be undone.",
                        ["source": candidate.displayName, "target": person.displayName],
                        comment: "The message of the confirmation that asks before merging two people; {source} is the name of the person who goes, {target} the name of the one who stays."))
            }
        }
        .alert(tr("People", context: "page", comment: "The name of the page of the people Immich recognized in the photos; also the title of a message when a change to a person failed."),
               isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(tr("OK", comment: "A button that closes a message once it is read.")) { error = nil }
        } message: { Text(error ?? "") }
    }

    /// The tooltip of what opens the sheet that edits the person's name and birthday.
    private static var editNameAndBirthday: String {
        tr("Edit Name and Birthday…", comment: "The tooltip of the Edit button and the birthday in a person's header, which open the sheet to change the person's name and birthday.")
    }

    /// The top bar's button that makes the selected photo the person's face.
    private static var useAsFacePhoto: String {
        tr("Use as Face Photo", comment: "The name and tooltip of the toolbar button on a person's page that makes the one selected photo the picture of the person's face.")
    }

    private var grid: AssetGridModel { session.gridModel(for: .person(person.id)) }

    private var header: some View {
        HStack(spacing: 20) {
            PersonCell(person: person, showsName: false).frame(width: 96)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    InlineEditableText(text: person.name,
                                       placeholder: tr("Add a Name", comment: "Dimmed in place of the name on the page of a person Immich recognized who has no name yet; a click lets one type it."),
                                       font: .largeTitle.bold(), enabled: !busy) { name in
                        update(PersonEdit(name: name))
                    }
                }
                HStack(spacing: 6) {
                    if let count {
                        Text(tr(one: "{count} photo or video", other: "{count} photos and videos", count: count,
                                comment: "Under a person's name on their page: how many photos and videos they are in."))
                    }
                    if let birthday = person.birthday {
                        let age = Calendar.current.dateComponents([.year], from: birthday, to: .now).year ?? 0
                        if count != nil { Text(verbatim: "·") }
                        Text(tr(one: "{birthday} · Age {count}", other: "{birthday} · Age {count}", count: age,
                                ["birthday": birthday.formatted(date: .abbreviated, time: .omitted)],
                                comment: "Under a person's name on their page: their birthday, then how many years old they are; {birthday} is the date, {count} the age in years."))
                            .onTapGesture { editing = true }
                            .help(Self.editNameAndBirthday)
                    } else {
                        if count != nil { Text(verbatim: "·") }
                        Button(tr("Add Birthday", comment: "The link under a person's name on their page, when they have no birthday, that opens the sheet to add one.")) { editing = true }
                            .buttonStyle(.link)
                    }
                }
                .font(.callout).foregroundStyle(.secondary)
                // A row of the person's statuses and actions under their details, as an album's (DESIGN.md, "The apps'
                // interfaces"): each status names what is so, and a click changes it.
                HStack(spacing: 4) {
                    let favorite = person.isFavorite == true
                    Button { update(PersonEdit(isFavorite: !favorite)) } label: {
                        Label(favorite
                              ? tr("Favorite", context: "noun", comment: "A status in a person's header, beside a heart: the person is a favorite. A click changes it.")
                              : tr("Not a Favorite", comment: "A status in a person's header, beside an empty heart: the person is not a favorite. A click changes it."),
                              systemImage: favorite ? "heart.fill" : "heart")
                    }
                    .help(favorite
                          ? tr("Click to take them out of Favorites", comment: "The tooltip of the Favorite status in a person's header.")
                          : tr("Click to make them a favorite", comment: "The tooltip of the Not a Favorite status in a person's header."))
                    Button { update(PersonEdit(isHidden: !person.isHidden)) } label: {
                        Label(person.isHidden
                              ? tr("Hidden", comment: "A status of a person Immich recognized: they are hidden from the People page.")
                              : tr("Shown", comment: "A status in a person's header: the person is shown on the People page. A click hides them."),
                              systemImage: person.isHidden ? "eye.slash" : "eye")
                    }
                    .help(person.isHidden
                          ? tr("Hidden from People. Click to show them.", comment: "The tooltip of the Hidden status in a person's header; People is the page of the people Immich recognized.")
                          : tr("Shown in People. Click to hide them.", comment: "The tooltip of the Shown status in a person's header; People is the page of the people Immich recognized."))
                    Divider().frame(height: 18).padding(.horizontal, 8)
                    Button { merging = true } label: {
                        Label(tr("Merge…", comment: "A menu item or button that opens a sheet to choose another person to merge this person into, when both are the same person."), systemImage: "person.2")
                    }
                    .help(tr("Merge with Another Person…", comment: "The tooltip of the Merge button in a person's header."))
                    Button { editing = true } label: { Label(tr("Edit", comment: "A button or menu item that starts editing the item it belongs to."), systemImage: "pencil") }
                        .help(Self.editNameAndBirthday)
                }
                .buttonStyle(.headerStatus)
                .disabled(busy)
                .padding(.leading, -8)
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 12)
    }


    /// The selected photo becomes the person's face, as the viewer's face tools do it.
    private func useAsFacePhoto() {
        guard grid.selection.count == 1, let assetID = grid.selection.first else { return }
        let personID = person.id
        busy = true
        Task {
            defer { busy = false }
            do {
                let previous = try? await session.client.data(for: session.client.personThumbnailRequest(personID))
                person = try await session.client.editPerson(personID, PersonEdit(featureFaceAssetId: assetID))
                session.pipeline.invalidatePerson(personID)
                NotificationCenter.default.post(name: .personThumbnailChanged, object: session.services, userInfo: ["personID": personID])
                await session.pipeline.refreshPersonThumbnail(personID, replacing: previous)
                NotificationCenter.default.post(name: .personThumbnailChanged, object: session.services, userInfo: ["personID": personID])
            } catch { report(error) }
        }
    }

    private func update(_ edit: PersonEdit) {
        busy = true
        Task {
            defer { busy = false }
            do { person = try await session.client.editPerson(person.id, edit); changed() }
            catch { report(error) }
        }
    }
    private func reload() async {
        do {
            person = try await session.client.person(person.id)
            count = try await session.client.personStatistics(person.id).assets
        } catch { report(error) }
    }
    private func report(_ error: Error) { session.handle(error); self.error = error.localizedDescription }
    private func changed() {
        session.invalidateGrids()
        NotificationCenter.default.post(name: .peopleChanged, object: session.services)
    }
}

struct PersonEditSheet: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let person: Person
    let saved: (Person) -> Void
    @State private var name = ""
    @State private var birthday = Date.now
    @State private var hasBirthday = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(tr("Edit Person", comment: "The title of the sheet that changes the name and birthday of a person Immich recognized.")).font(.headline)
            TextField(tr("Name", comment: "A label or column for an item's name."), text: $name)
            Toggle(tr("Birthday", comment: "The switch in the sheet that edits a person, which gives the person a birthday or takes it away."),
                   isOn: $hasBirthday.animation(.smooth(duration: 0.25)))
            if hasBirthday {
                DatePicker(tr("Date of Birth", comment: "The label of the date field in the sheet that edits a person: the person's birthday."),
                           selection: $birthday, in: ...Date.now, displayedComponents: .date)
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything.")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Save", comment: "A button that saves the changes made in a sheet or form.")) {
                    busy = true
                    Task {
                        defer { busy = false }
                        do {
                            let edit = PersonEdit(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                                  birthDate: hasBirthday ? Person.birthdayFormatter.string(from: birthday) : nil,
                                                  clearBirthDate: !hasBirthday)
                            saved(try await session.client.editPerson(person.id, edit))
                            dismiss()
                        } catch { session.handle(error); self.error = error.localizedDescription }
                    }
                }.keyboardShortcut(.defaultAction)
            }.disabled(busy)
        }
        .padding(24).frame(width: 380)
        .onAppear { name = person.name; birthday = person.birthday ?? .now; hasBirthday = person.birthday != nil }
    }
}

/// The people in a photo, in the Info panel: their round faces and names. A person shows their page with the photo
/// selected in it, as a face below the photo does.
struct InspectorPeopleList: View {
    @Environment(LibrarySession.self) private var session
    let assetID: String
    let people: [AssetPerson]
    var source: GridSource?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if people.isEmpty {
                Text(tr("No people", comment: "Shown in the Info panel's people section when Immich recognized no one in the photo.")).foregroundStyle(.secondary)
            }
            ForEach(people) { person in
                Button {
                    session.showFace(of: person.id, in: assetID, shownFrom: source)
                } label: {
                    HStack(spacing: 8) {
                        InspectorPersonFace(personID: person.id)
                        Text(person.name.isEmpty
                             ? tr("Unnamed Person", comment: "Shown in place of the name of a person Immich recognized who has no name yet.")
                             : person.name)
                            .foregroundStyle(person.name.isEmpty ? .secondary : .primary)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A person's face, small and round, as people show beside their names elsewhere.
private struct InspectorPersonFace: View {
    @Environment(LibrarySession.self) private var session
    let personID: String
    @State private var image: CGImage?

    var body: some View {
        PersonShape().fill(.quaternary)
            .overlay { if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
            .clipShape(PersonShape())
            .frame(width: 26, height: 26)
            .task(id: personID) { image = await session.pipeline.personThumbnail(personID) }
    }
}
