// What Verso shows in Messages (MessagesViewController), at the size Messages gives it. Compact, beneath the
// conversation: the library's newest photos, with Albums and Search, which ask for the expanded picker. Expanded,
// over the conversation: Recents, Favorites and Albums under the bar's segmented control, an album's photos pushed
// from its cover, and the search field in the bar, which searches the library by meaning where the server can. A tap
// on a photo puts a preview-sized copy into the message field, or its original where the Original toggle at the top
// says so, in both sizes. Messages gives an app one item in the field, so a tap's photo takes the place of the one
// before, and the expanded picker gives way to the compact one so the field shows. Signed out, it says to open Verso,
// with a button that does. Nothing fades or slides in as it loads.

import SwiftUI

struct MessagesPicker: View {
    let model: PickerModel

    var body: some View {
        content
            .alert(tr("Can't Add the Photo",
                      comment: "The title of an alert in Verso's Messages app when a tapped photo could not be put into the message field."),
                   isPresented: problemShown) {
                Button(tr("OK", comment: "A button that closes a message after it has been read.")) { model.problem = nil }
            } message: {
                Text(model.problem ?? "")
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .reading:
            Color.clear
        case .signedOut(let sessionEnded):
            SignedOutView(sessionEnded: sessionEnded) { model.openVerso() }
        case .signedIn(let library):
            if model.isExpanded {
                ExpandedPicker(model: model, library: library)
                    .id(ObjectIdentifier(library))
            } else {
                CompactPicker(model: model, library: library)
                    .id(ObjectIdentifier(library))
            }
        }
    }

    private var problemShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { shown in if !shown { model.problem = nil } })
    }
}

/// Beneath the conversation: the newest photos, and the way to the rest.
private struct CompactPicker: View {
    let model: PickerModel
    let library: PickerLibrary

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text(tr("Recents", comment: "The title over the newest photos in Verso's Messages app, beneath the conversation, and a section of the expanded picker."))
                    .font(.headline)
                Spacer()
                OriginalToggle(model: model)
                Button(tr("Albums", context: "noun", comment: "A button in Verso's Messages app that opens the expanded picker on the library's albums."),
                       systemImage: "rectangle.stack") {
                    model.section = .albums
                    model.expand(searching: false)
                }
                Button(tr("Search", comment: "The Search tab, or a search field's name, where the library is searched."),
                       systemImage: "magnifyingglass") {
                    model.expand(searching: true)
                }
            }
            .labelStyle(.iconOnly)
            .imageScale(.large)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            PhotoGrid(feed: library.recents, model: model, thumbnails: library.thumbnails, emptyText: PhotoGrid.noPhotos)
        }
    }
}

/// Over the conversation: the sections, an album's photos, and search.
private struct ExpandedPicker: View {
    @Bindable var model: PickerModel
    let library: PickerLibrary
    @State private var query = ""
    @State private var searchFieldActive = false

    var body: some View {
        NavigationStack {
            shown
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Picker(tr("Section", comment: "The VoiceOver name of the segmented control in Verso's Messages app that switches between Recents, Favorites and Albums."),
                               selection: $model.section) {
                            ForEach(PickerSection.allCases) { section in
                                Text(section.title).tag(section)
                            }
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        OriginalToggle(model: model)
                    }
                }
                .searchable(text: $query, isPresented: $searchFieldActive,
                            placement: .navigationBarDrawer(displayMode: .always), prompt: Text(tr("Search Your Library", comment: "The placeholder in the search field of Verso's Messages app, which searches the Immich library.")))
                .onSubmit(of: .search) {
                    Task { await library.search(for: query) }
                }
                .onChange(of: query) {
                    if query.isEmpty { library.clearSearch() }
                }
                .navigationDestination(for: Album.self) { album in
                    AlbumPhotos(album: album, model: model, library: library)
                }
        }
        .onAppear {
            if model.searchRequested {
                searchFieldActive = true
                model.searchRequested = false
            }
        }
    }

    /// The search's results while there is a search, else the section.
    @ViewBuilder
    private var shown: some View {
        if let search = library.search {
            PhotoGrid(feed: search, model: model, thumbnails: library.thumbnails, emptyText: tr("No Results",
                      comment: "Shown in Verso's Messages app in place of photos when a search of the library finds nothing."))
                .id(ObjectIdentifier(search))
        } else {
            switch model.section {
            case .recents:
                PhotoGrid(feed: library.recents, model: model, thumbnails: library.thumbnails, emptyText: PhotoGrid.noPhotos)
            case .favorites:
                PhotoGrid(feed: library.favorites, model: model, thumbnails: library.thumbnails,
                          emptyText: tr("No Favorites",
                                        comment: "Shown in Verso's Messages app in place of photos when the library has no favorites."))
            case .albums:
                AlbumsGrid(library: library)
            }
        }
    }
}

/// An album's photos, newest first, under its name.
private struct AlbumPhotos: View {
    let album: Album
    let model: PickerModel
    let library: PickerLibrary
    @State private var feed: PhotoFeed?

    var body: some View {
        Group {
            if let feed {
                PhotoGrid(feed: feed, model: model, thumbnails: library.thumbnails, emptyText: PhotoGrid.noPhotos)
            } else {
                Color.clear
            }
        }
        .navigationTitle(album.albumName)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if feed == nil { feed = library.feed(for: album) }
        }
    }
}

/// Signed out: what to do, and a way to Verso to do it.
private struct SignedOutView: View {
    let sessionEnded: Bool
    let openVerso: () -> Void

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Verso"  // Untranslated: the app's name
    }

    var body: some View {
        ContentUnavailableView {
            Label(sessionEnded
                  ? tr("Sign In Again", comment: "The title in Verso's Messages app when the Immich server ended Verso's sign-in.")
                  : tr("Not Signed In", comment: "The title in Verso's Messages app when nobody is signed in to Verso."),
                  systemImage: "person.crop.circle.badge.questionmark")
        } description: {
            if sessionEnded {
                Text(tr("Your Immich server ended {app}'s sign-in. Open {app} and sign in again to send your photos here.",
                        ["app": appName],
                        comment: "The explanation in Verso's Messages app when the server ended the sign-in. {app} is the app's name, Verso (or Verso Dev)."))
            } else {
                Text(tr("Open {app} and sign in to your Immich server to send its photos here.", ["app": appName],
                        comment: "The explanation in Verso's Messages app when nobody is signed in. {app} is the app's name, Verso (or Verso Dev)."))
            }
        } actions: {
            Button(tr("Open {app}", ["app": appName],
                      comment: "A button in Verso's Messages app that opens the app to sign in. {app} is the app's name, Verso (or Verso Dev)."),
                   action: openVerso)
                .buttonStyle(.glassProminent)
        }
    }
}

/// Original: a tap sends the photo as it was taken, full size with its metadata, such as where it was taken, rather
/// than a copy sized for Messages. Lit while on.
private struct OriginalToggle: View {
    @Bindable var model: PickerModel

    var body: some View {
        Toggle(isOn: $model.sendsOriginals) {
            Label(tr("Original", comment: "A toggle button at the top of Verso's Messages app: while on, a tapped photo is sent as it was taken, full size, rather than a smaller copy."),
                  systemImage: "photo.badge.arrow.down")
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .fixedSize()
        }
        .toggleStyle(.button)
        .buttonBorderShape(.capsule)
        .font(.subheadline.weight(.semibold))
        .imageScale(.medium)
        .accessibilityHint(tr("Sends photos full size, with where they were taken.",
                              comment: "The VoiceOver hint of the Original toggle in Verso's Messages app."))
        .accessibilityIdentifier("picker.original")
    }
}
