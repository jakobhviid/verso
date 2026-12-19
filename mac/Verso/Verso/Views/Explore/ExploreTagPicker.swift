import SwiftUI

struct ExploreTagRequest: Identifiable {
    let id = UUID()
    let ids: [String]
    let removing: Bool
}

/// The list is built only after choosing a tag action, never while opening a context menu. Removing, it lists the
/// tags the photos carry, where the server says which (`carried`, Immich v4); an older server's, every tag.
struct ExploreTagPicker: View {
    @Environment(\.dismiss) private var dismiss
    let tags: [ExploreTag]
    let removing: Bool
    let apply: (ExploreTag) async throws -> Void
    @State var query = ""
    var carried: (() async throws -> Set<String>?)?
    /// The ids of the tags the photos carry, once known; nil lists every tag.
    @State var carriedIDs: Set<String>?
    @State private var gathering = false
    @State private var busy = false
    @State private var error: String?
    @FocusState private var searchFocused: Bool

    var matchingTags: [ExploreTag] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let offered = carriedIDs.map { carried in tags.filter { carried.contains($0.id) } } ?? tags
        return search.isEmpty ? offered : offered.filter { $0.value.localizedStandardContains(search) }
    }

    var body: some View {
        let matches = matchingTags
        return VStack(alignment: .leading, spacing: 16) {
            Text(removing ? tr("Remove Tag", comment: "On the Tags page or in the tag menu of selected photos: the title of the sheet that takes a tag off the photos.") : tr("Add Tag", comment: "On the Tags page or in the tag menu of selected photos: the title of the sheet that puts a tag on the photos.")).font(.title2.bold())
            TextField(tr("Search Tags", comment: "On the Tags page or in the tag menu of selected photos: the placeholder of the field that finds a tag."), text: $query).textFieldStyle(.roundedBorder).focused($searchFocused)
            List(matches) { tag in
                Button {
                    guard !busy else { return }
                    busy = true
                    Task {
                        defer { busy = false }
                        do { try await apply(tag); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                } label: {
                    Text(tag.value).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
            .overlay {
                if gathering { ProgressView() }
                else if carriedIDs?.isEmpty == true { ContentUnavailableView(tr("No Tags on These Items", comment: "In the Remove Tag sheet of selected photos: shown when none of the photos has a tag."), systemImage: "tag") }
                else if matches.isEmpty { ContentUnavailableView(tr("No Results", comment: "Shown in a photo grid with no photos: a search that found nothing."), systemImage: "tag") }
            }
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything.")) { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
            }
        }
        .padding(24).frame(width: 440, height: 440)
        .interactiveDismissDisabled(busy)
        .onAppear { searchFocused = true }
        .task {
            guard removing, let carried, carriedIDs == nil else { return }
            gathering = true
            defer { gathering = false }
            do { carriedIDs = try await carried() }
            catch { self.error = error.localizedDescription }
        }
        .alert(tr("Tags", context: "title", comment: "On the Tags page or in the tag menu of selected photos: the title of a message when something failed."), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(tr("OK", comment: "A button that closes a message once it is read.")) { error = nil }
        } message: { Text(error ?? "") }
    }
}
