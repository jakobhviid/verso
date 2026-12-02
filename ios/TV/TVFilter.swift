import SwiftUI
import VersoCore

// What a grid of photos shows on the TV: all of them, the favorites, the videos, or the favorite videos, from a Filter
// menu beside the page's title (the Library's All Photos, Favorites, the Archive, an album, a person, the Locked
// Folder). Favorites narrow the timeline itself, month by month (`isFavorite`); videos, which a timeline cannot narrow
// to, come from a search for them where the page's photos are (its visibility, its person), newest first. An album has
// no search, so its menu offers favorites alone.

/// A grid's filter.
struct TVFilter: Hashable {
    var favorites = false
    var videos = false

    var isOn: Bool { favorites || videos }
}

extension TimelineQuery {
    /// The timeline with the filter's favorites: the account's own, as Immich refuses a partner's photos asked by
    /// favorite ("Only non-archived, non-trashed, non-favorited, non-locked assets can be requested for other users"),
    /// and a partner's are not the person's favorites anyway.
    func filtered(_ filter: TVFilter) -> TimelineQuery {
        var query = self
        if filter.favorites {
            query.isFavorite = true
            query.withPartners = nil
        }
        return query
    }

    /// Whether its photos can be searched for, as the videos filter does: not an album's, which a search cannot name.
    var searchable: Bool { albumId == nil }

    /// The search for its videos, with the filter's favorites, newest first.
    func videos(_ filter: TVFilter, page: Int) -> AdvancedSearchRequest {
        var search = AdvancedSearchRequest(size: 100)
        search.type = "VIDEO"
        search.order = "desc"
        search.page = page
        search.visibility = visibility
        search.personIds = personId.map { [$0] }
        if filter.favorites || isFavorite == true { search.isFavorite = true }
        return search
    }
}

/// The Filter menu: Favorites and, where the page's photos can be searched, Videos, each ticked when on.
struct TVFilterMenu: View {
    @Binding var filter: TVFilter
    var offersVideos = true

    var body: some View {
        Menu {
            Toggle(tr("Favorites", context: "filter", comment: "An item of the Apple TV's Filter menu that, ticked, shows only the photos marked as favorites."),
                   systemImage: "heart", isOn: $filter.favorites)
            if offersVideos {
                Toggle(tr("Videos", comment: "An item of the Apple TV's Filter menu that, ticked, shows only the videos."),
                       systemImage: "video", isOn: $filter.videos)
            }
        } label: {
            Label(filter.isOn
                  ? tr("Filtered", comment: "The Apple TV's Filter menu button beside a page's title while a filter is on.")
                  : tr("Filter", comment: "The Apple TV's menu button beside a page's title that narrows the photos to favorites or videos."),
                  systemImage: filter.isOn ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .labelStyle(.titleAndIcon)
        }
        // As tall as the segmented control beside it, not stretched to the title's height.
        .fixedSize()
    }
}

/// The albums to add a photo to, as Albums shows them (the shared core's arrangement: by year, the newest first, each
/// year's albums by their most recent photo), each a row with its name and count; choosing one adds the photo.
struct TVAlbumPicker: View {
    let choose: (Album) -> Void
    @Environment(TVModel.self) private var tv
    @Environment(\.dismiss) private var dismiss
    @State private var albums: [Album]?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Group {
                if let albums {
                    if albums.isEmpty {
                        TVNotice(title: tr("No Albums", comment: "The title shown in place of the albums when the library has none."),
                                 systemImage: "rectangle.stack")
                    } else {
                        List {
                            ForEach(AlbumsOptions().groups(albums, userID: nil)) { group in
                                Section {
                                    ForEach(group.albums) { album in
                                        Button {
                                            choose(album)
                                            dismiss()
                                        } label: {
                                            LabeledContent(album.albumName, value: itemCount(album.assetCount))
                                        }
                                    }
                                } header: {
                                    if let header = group.header { Text(Self.title(header)) }
                                }
                            }
                        }
                    }
                } else if let failure {
                    TVNotice(title: tr("Can't Load Albums", comment: "The title shown in place of the albums when they could not be read; the reason is under it."),
                             systemImage: "rectangle.stack", message: failure)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(tr("Add to Album", comment: "The title of the Apple TV's list of albums to add the photo to."))
        }
        .task {
            do { albums = try await tv.root.client?.albums() ?? [] }
            catch { failure = error.localizedDescription }
        }
    }

    private static func title(_ header: AlbumsGroup.Header) -> String {
        switch header {
        case .year(let year): String(year)
        case .unknownYear: tr("Unknown Year", comment: "The heading over the albums whose photos have no date, among the albums grouped by year.")
        case .mine: tr("My Albums", comment: "The heading over the albums the person owns, among the albums grouped by owner.")
        case .owner(let name): name
        }
    }
}
