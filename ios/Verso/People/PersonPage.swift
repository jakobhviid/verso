// A person's page: their photos (AssetGridPage over the person's source), their name the large title in the bar's
// row, under a header drawn as the Mac's (mac/Verso/Verso/Views/People/PersonDetailView.swift): the face, how many
// photos, the birthday with the age (a tap edits it, Add Birthday where there is none), and a row of statuses and
// actions (HeaderStatus.swift): Favorite and Shown or Hidden, each naming what is so and changed with a tap (DESIGN.md,
// "The apps' interfaces"), then Merge and Rename (Add Name for someone unnamed). Route.person pushes it, from People
// and wherever else a person is shown.

import SwiftUI

struct PersonPage: View {
    let session: LibrarySession
    @State private var person: Person
    @State private var count: Int?
    @State private var busy = false
    @State private var error: String?
    @State private var renaming: Person?
    @State private var editingBirthday = false
    @State private var choosingMerge = false
    @State private var mergeCandidate: Person?
    /// The person chosen in the picker, asked about once the picker has closed.
    @State private var chosenCandidate: Person?

    init(session: LibrarySession, person: Person) {
        self.session = session
        _person = State(initialValue: person)
    }

    var body: some View {
        AssetGridPage(session: session, source: .person(person.id), title: person.displayName, header: AnyView(header))
            .task(id: person.id) { await reload() }
            .onReceive(NotificationCenter.default.publisher(for: .versoPeopleChanged, object: session.services)) { _ in
                Task { await reload() }
            }
            .personRenameAlert($renaming) { _, name in save(PersonEdit(name: name)) }
            .sheet(isPresented: $editingBirthday) {
                PersonBirthdaySheet(session: session, person: person) { person = $0 }
            }
            .sheet(isPresented: $choosingMerge, onDismiss: askToMerge) {
                PersonMergePicker(session: session, target: person) { chosenCandidate = $0 }
            }
            .alert(tr("Merge People?", comment: "The title of the question asked before one person's faces are moved to another person."),
                   isPresented: mergeConfirmationShown, presenting: mergeCandidate) { candidate in
                Button(tr("Cancel", comment: "A button that closes a sheet, dialog or question without doing anything."), role: .cancel) {}
                Button(tr("Merge", comment: "The button in the question before merging two people that moves one person's faces to the other."),
                       role: .destructive) { merge(candidate) }
            } message: { candidate in
                Text(tr("All faces of {source} will move to {target}. This cannot be undone.",
                        ["source": candidate.displayName, "target": person.displayName],
                        comment: "The message of the question before merging two people. {source} is the name of the person whose faces move, {target} the person they move to, as Anna and Anna Berg."))
            }
            .alert(tr("Can't Change This Person", comment: "The title of the alert shown when renaming, hiding, favoriting or merging a person failed; the reason is under it."),
                   isPresented: errorShown) {
                Button(tr("OK", comment: "A button that closes a message after it has been read.")) { error = nil }
            } message: {
                Text(error ?? "")
            }
    }

    // MARK: The header

    /// The face beside how many photos and the birthday, then the statuses and actions. The name is the bar's title.
    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                PersonFaceImage(pipeline: session.pipeline, personID: person.id)
                    .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 4) {
                    if let count {
                        Text(tr(one: "{count} photo or video", other: "{count} photos and videos", count: count,
                                comment: "Under a person's face on their page: how many photos and videos they are in, as 1,234 photos and videos."))
                            .foregroundStyle(.secondary)
                    }
                    birthday
                }
                .font(.subheadline)
            }
            statuses
                .padding(.leading, -8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 14)
    }

    /// The birthday with the age, which a tap edits, or Add Birthday.
    @ViewBuilder private var birthday: some View {
        if let birthday = person.birthday {
            let age = Calendar.current.dateComponents([.year], from: birthday, to: .now).year ?? 0
            Button { editingBirthday = true } label: {
                Text([tr("Born {date}", ["date": birthday.formatted(date: .abbreviated, time: .omitted)],
                         comment: "A person's birthday under their face on their page. {date} is the date, as Mar 4, 1990."),
                      tr("Age {age}", ["age": age.formatted()],
                         comment: "A person's age in years, beside their birthday on their page. {age} is a number, as 34.")]
                    .joined(separator: " · "))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Edits the birthday", comment: "VoiceOver's hint on a person's birthday on their page, which a tap edits."))
        } else {
            Button(tr("Add Birthday", comment: "A button under a person's face on their page that sets their birthday; shown when they have none.")) {
                editingBirthday = true
            }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
        }
    }

    /// Favorite and Shown or Hidden, each naming what is so, its icon in the accent colour, and a tap changes it; then
    /// merging someone into them and their name.
    private var statuses: some View {
        HeaderStatusRow {
            let favorite = person.isFavorite == true
            Button { save(PersonEdit(isFavorite: !favorite)) } label: {
                Label(favorite
                      ? tr("Favorite", context: "state",
                           comment: "Says that a person or photo is a favorite: VoiceOver's word for the heart on it, or a status on a person's page.")
                      : tr("Not a Favorite", comment: "A status on a person's page saying they are not a favorite; a tap makes them one."),
                      systemImage: favorite ? "heart.fill" : "heart")
            }
            .accessibilityHint(favorite
                               ? tr("Takes them out of Favorites", comment: "VoiceOver's hint on the Favorite status on a person's page.")
                               : tr("Makes them a favorite", comment: "VoiceOver's hint on the Not a Favorite status on a person's page."))
            Button { save(PersonEdit(isHidden: !person.isHidden)) } label: {
                Label(person.isHidden
                      ? tr("Hidden", comment: "Says that a person is hidden from People: VoiceOver's word for the mark on them, or a status on their page.")
                      : tr("Shown", comment: "A status on a person's page saying they are shown on People; a tap hides them."),
                      systemImage: person.isHidden ? "eye.slash" : "eye")
            }
            .accessibilityHint(person.isHidden
                               ? tr("Shows them in People", comment: "VoiceOver's hint on the Hidden status on a person's page.")
                               : tr("Hides them from People", comment: "VoiceOver's hint on the Shown status on a person's page."))
            HeaderStatusRule()
            Button(tr("Merge…", comment: "A button or menu item on a person that opens a list of people to choose from; the chosen person's faces move to this person."),
                   systemImage: "person.2") { choosingMerge = true }
                .accessibilityHint(tr("Moves another person's faces to them", comment: "VoiceOver's hint on the Merge button on a person's page."))
            Button(person.name.isEmpty
                   ? tr("Add Name", comment: "A button on a person's page, or the title of the alert it opens, that gives a name to a person who has none.")
                   : tr("Rename", comment: "A button or menu item that gives the item it is on a new name."),
                   systemImage: "pencil") { renaming = person }
        }
        .buttonStyle(.headerStatus)
        .disabled(busy)
    }

    // MARK: Changes

    private var mergeConfirmationShown: Binding<Bool> {
        Binding(get: { mergeCandidate != nil }, set: { shown in if !shown { mergeCandidate = nil } })
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { error != nil }, set: { shown in if !shown { error = nil } })
    }

    private func save(_ edit: PersonEdit) {
        busy = true
        Task {
            defer { busy = false }
            do { person = try await PersonEditing.save(edit, to: person.id, session: session) }
            catch { report(error) }
        }
    }

    private func askToMerge() {
        mergeCandidate = chosenCandidate
        chosenCandidate = nil
    }

    private func merge(_ candidate: Person) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await PersonEditing.merge(candidate, into: person, session: session)
                await session.gridModel(for: .person(person.id)).reload()
            } catch { report(error) }
        }
    }

    private func reload() async {
        do {
            person = try await session.client.person(person.id)
            count = try await session.client.personStatistics(person.id).assets
        } catch is CancellationError {
        } catch {
            session.handle(error)
        }
    }

    private func report(_ error: Error) {
        session.handle(error)
        self.error = error.localizedDescription
    }
}
