import SwiftUI

extension SidebarGroup {
    var title: String {
        switch self {
        case .photos: tr("Photos", context: "sidebar", comment: "The heading of a section of the sidebar: the library's photos, favorites, videos and the like.")
        case .explore: tr("Explore", comment: "The heading of a section of the sidebar: the map, places, memories, tags and folders.")
        case .collections: tr("Collections", comment: "The heading of a section of the sidebar: albums and people.")
        case .sharing: tr("Sharing", comment: "The heading of a section of the sidebar: shared links and partners.")
        case .utilities: tr("Utilities", comment: "The heading of a section of the sidebar: duplicates, large files, the archive, recently deleted and the like.")
        case .myAlbums: tr("My Albums", comment: "The heading of a section of the sidebar: the albums the account owns.")
        case .sharedAlbums: tr("Shared Albums", comment: "The heading of a section of the sidebar: the albums others share with the account.")
        }
    }
}

extension SidebarSection {
    var label: Text {
        if let group = SidebarGroup(rawValue: id) { Text(group.title) }
        else { Text(verbatim: name ?? "") }
    }
}

extension SidebarLink {
    var presentation: (title: String, icon: String, destination: SidebarItem) {
        switch self {
        case .search: (tr("Search", comment: "The name of the page of searching the library, in the sidebar and as the window's title."), "magnifyingglass", .search)
        case .library: (tr("Library", comment: "The name of the page of every photo and video in the library, in the sidebar and as the window's title."), "photo.on.rectangle", .library)
        case .favorites: (tr("Favorites", context: "page", comment: "The name of the page of the photos marked as favorites, in the sidebar and as the window's title."), "heart", .favorites)
        case .videos: (tr("Videos", comment: "The name of the page of every video in the library, in the sidebar and as the window's title."), "video", .videos)
        case .map: (tr("Map", comment: "The name of the page of the map of where photos were taken, in the sidebar and as the window's title."), "map", .explore(.map))
        case .places: (tr("Places", context: "page", comment: "The name of the page of the places photos were taken, by city or country, in the sidebar and as the window's title."), "globe.europe.africa", .explore(.places))
        case .memories: (tr("Memories", comment: "The name of the page of Immich's memories (photos from this day in years before), in the sidebar and as the window's title."), "sparkles.rectangle.stack", .explore(.memories))
        case .tags: (tr("Tags", comment: "The name of the page of the library's tags, in the sidebar and as the window's title."), "tag", .explore(.tags))
        case .folders: (tr("Folders", comment: "The name of the page of the folders the server keeps photos in, in the sidebar and as the window's title."), "folder", .explore(.folders))
        case .albums: (tr("Albums", context: "page", comment: "The name of the page of the albums, in the sidebar and as the window's title."), "rectangle.stack", .albums)
        case .people: (tr("People", context: "page", comment: "The name of the page of the people and pets Immich recognises, in the sidebar and as the window's title."), "person.crop.square", .people)
        case .sharedLinks: (tr("Shared Links", comment: "The name of the page of the links that share photos and albums (Immich's Shared Links), in the sidebar and as the window's title."), "link", .sharedLinks)
        case .partners: (tr("Partner Sharing", comment: "The name of the page of the partners the library is shared with (Immich's Partner Sharing), in the sidebar and as the window's title."), "person.2", .partners)
        case .duplicates: (tr("Duplicates", comment: "The name of the page of photos Immich found to be duplicates, in the sidebar and as the window's title."), "square.on.square", .duplicates)
        case .largeFiles: (tr("Large Files", comment: "The name of the page of the library's largest files, in the sidebar and as the window's title."), "externaldrive", .largeFiles)
        case .geolocation: (tr("Assign Location", comment: "The name of the page of the photos without a location, where one can be given them, in the sidebar and as the window's title."), "mappin.and.ellipse", .geolocation)
        case .archive: (tr("Archive", context: "page", comment: "The name of the page of the archived photos (Immich's Archive, hidden from the library), in the sidebar and as the window's title."), "archivebox", .archive)
        case .trash: (tr("Recently Deleted", comment: "The name of the page of the photos in Immich's Trash, in the sidebar and as the window's title."), "trash", .trash)
        case .locked: (tr("Locked Folder", comment: "The name of the page of Immich's Locked Folder, photos kept apart behind a PIN code, in the sidebar and as the window's title."), "lock", .explore(.locked))
        }
    }
}

struct SidebarNavigationRow: View {
    let link: SidebarLink
    let sectionID: String
    @Binding var layout: String
    let edit: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SidebarNavigationLabel(link: link)
            .contextMenu {
                Menu(tr("Move to Section", comment: "A submenu of a sidebar item's menu: moves the item to another section of the sidebar.")) {
                    ForEach(SidebarLayout(stored: layout).sections.filter { !$0.hidden && $0.id != sectionID }) { destination in
                        Button { move(link, to: destination.id) } label: { destination.label }
                    }
                }
                Divider()
                Button(tr("Hide from Sidebar", comment: "A menu item that hides the item from the sidebar; Edit Sidebar shows it again.")) {
                    var updated = SidebarLayout(stored: layout)
                    updated.setHidden(true, link: link)
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { layout = updated.stored }
                }
                Button(tr("Edit Sidebar", comment: "A button or menu item that starts editing the sidebar: which items and sections show, and their order."), action: edit)
            }
    }

    private func move(_ source: SidebarLink, to sectionID: String) {
        var updated = SidebarLayout(stored: layout)
        guard updated.move(source, to: sectionID) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { layout = updated.stored }
    }
}

struct SidebarNavigationLabel: View {
    let link: SidebarLink
    var body: some View {
        Label(link.presentation.title, systemImage: link.presentation.icon)
    }
}
