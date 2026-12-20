// The one menu of photo actions on iOS, wherever a photo is acted on: a long press on a tile, the "..." in the
// selection's bar, and the viewer's "..." (ARCHITECTURE.md, "Verso on the iPhone"). It has the shape of Photos' own
// long-press menu on iOS 26: a row of three along the top, the submenus, which open in place as iOS 26's submenus in a
// context menu do, what only this page offers, and Delete alone, in red, at the bottom. The row holds what is done most,
// in the same places wherever the menu opens, so the hand learns them: Share, Favorite (Unfavorite once every photo is
// a favorite) and Archive (Unarchive once every photo is archived), Immich's way of putting a photo away, where Photos
// has Hide. Then Add To and Adjust Info; Copy and Save to Photos, the way back to the phone's own library, at hand but
// below what is done most; the page's own (Show in All Photos or Show in Archive, Use as Album Cover or Use as Folder
// Cover, Stack, Remove from Album); Move to Locked Folder…, which asks first, as the Locked Folder opens only with the
// PIN code; and Delete.
//
// What does not apply is left out rather than dimmed: someone else's photo has no Favorite, Archive, Adjust Info,
// Locked Folder or Delete; Recently Deleted has Restore and Delete Permanently alone; a photo still on its way from the
// phone has Share, Favorite, Copy and Delete. The row shows its actions wherever they apply, beside a bar that has some
// of them too (the viewer's Share and Favorite, the selection bar's), so it never changes shape; below it each action
// shows once, and the menu leaves Add To, Restore and Delete to a bar that has them.
//
// The menu decides nothing itself: the page says what applies to its photos (PhotoActionsContext, made by
// PhotoActionsRules for a grid and for the viewer alike) and does what is chosen (PhotoAction, GridActions.perform for
// a grid).

import SwiftUI

/// Where the menu shows, which says what the page's own bar offers beside it.
enum PhotoActionsPlace {
    /// A long press on a tile: every action.
    case tile
    /// The "..." in the selection's bar, beside its Share, Add To, Favorite and Delete.
    case selectionBar
    /// The viewer's "...", beside its bottom bar's Share, Favorite and Delete.
    case viewer
}

/// What can be chosen in the menu.
enum PhotoAction {
    /// The originals on the pasteboard.
    case copy
    /// The originals into the phone's photo library.
    case saveToPhotos
    /// Into Immich's Locked Folder, after asking, and back out of it.
    case lock, unlock
    case share
    case favorite(Bool)
    /// Into Immich's Archive, out of the timeline, or back.
    case archive(Bool)
    /// Add To: an album of one's own that is not shared, or one shared with people.
    case addToAlbum(shared: Bool)
    /// Add To: a new album with the photos, which a shared one then opens the sharing of.
    case newAlbum(shared: Bool)
    case tag
    case adjustDate, adjustLocation, adjustDescription
    /// One to five stars, or none.
    case rate(Int?)
    case showInAllPhotos, showInArchive, useAsAlbumCover, stack
    /// The folder the page shows takes the photo as its cards' first (FolderCovers).
    case useAsFolderCover
    /// Out of the album, link or memory the page shows.
    case removeFromPage
    case delete, restore
}

/// Add To's choices, each where it applies.
struct PhotoAddTo {
    /// The account's own albums that are not shared.
    var albums = false
    /// Albums shared with people that the account may add to: its own, and others' where it is an editor.
    var sharedAlbums = false
    /// New Album and New Shared Album.
    var newAlbums = false
    var tags = false

    var any: Bool { albums || sharedAlbums || newAlbums || tags }
}

/// What the menu offers for the photos, as the page finds it: each true where the action applies to every photo it
/// takes.
struct PhotoActionsContext {
    var place: PhotoActionsPlace
    /// How many photos the actions take.
    var count = 1
    /// Recently Deleted: Restore and Delete Permanently alone.
    var restore = false
    var copy = false
    var saveToPhotos = false
    /// Move to Locked Folder…, and Move Out of the Locked Folder inside it.
    var lock = false
    var unlock = false
    var share = false
    var favorite = false
    /// They are all favourites already: Unfavorite.
    var allFavorite = false
    var archive = false
    /// They are all archived already: Unarchive.
    var allArchived = false
    var addTo = PhotoAddTo()
    var adjustDate = false
    var adjustLocation = false
    var adjustDescription = false
    /// The stars, where the account has ratings on, and the photo's own when they are known.
    var rating = false
    var currentRating: Int?
    var showInAllPhotos = false
    /// The Archive at the photo, for an archived photo shown on another page.
    var showInArchive = false
    var albumCover = false
    /// A photo on a folder's page, which holds the photos directly in it.
    var folderCover = false
    var stack = false
    /// "Remove from Album", "Remove from Link" or "Remove from Memory", where the page lets the account.
    var removal: String?
    /// "Delete", "Delete Permanently" or "Delete from iPhone", where the photos may be deleted.
    var delete: String?

    /// Whether the menu has anything to offer here.
    var isEmpty: Bool {
        !(showsRestore || rowCount > 0 || showsAddTo || showsAdjustInfo || copy || saveToPhotos || showInAllPhotos
            || showInArchive || albumCover || folderCover || stack || removal != nil || lock || unlock || showsDelete)
    }

    // MARK: What shows here

    /// Restore and Delete Permanently are the bottom bar's in the viewer and the selection's bar.
    var showsRestore: Bool { restore && place == .tile }
    var showsAddTo: Bool { addTo.any && place != .selectionBar }
    var showsDelete: Bool { delete != nil && place == .tile }
    var showsAdjustInfo: Bool { adjustDate || adjustLocation || adjustDescription || rating }
    /// Share, Favorite and Archive along the top, wherever the menu opens.
    var rowCount: Int { [share, favorite, archive].filter { $0 }.count }
}

/// The menu's items, for a context menu or a Menu's content. `pageItems` are what only the page around it offers
/// beyond the shared ones, such as the viewer's Start Slideshow; they go with the page's section.
struct PhotoActionsMenu<PageItems: View>: View {
    let context: PhotoActionsContext
    let perform: (PhotoAction) -> Void
    @ViewBuilder var pageItems: () -> PageItems

    init(context: PhotoActionsContext, perform: @escaping (PhotoAction) -> Void,
         @ViewBuilder pageItems: @escaping () -> PageItems) {
        self.context = context
        self.perform = perform
        self.pageItems = pageItems
    }

    var body: some View {
        if context.showsRestore {
            Button(tr("Restore",
                      comment: "A button or menu item that takes the chosen photos out of the trash, back into the library."), systemImage: "arrow.uturn.backward") { perform(.restore) }
        }
        row
        if context.showsAddTo || context.showsAdjustInfo {
            Section {
                if context.showsAddTo {
                    Menu {
                        PhotoAddToItems(addTo: context.addTo, perform: perform)
                    } label: {
                        Label(tr("Add To",
                                 comment: "A menu that adds the chosen photos to an album, a shared album, a tag or a link."), systemImage: "rectangle.stack.badge.plus")
                    }
                }
                if context.showsAdjustInfo { adjustInfoMenu }
            }
        }
        if context.copy || context.saveToPhotos {
            Section {
                if context.copy {
                    Button(tr("Copy", comment: "A menu item that copies the chosen photos' originals, ready to paste elsewhere."),
                           systemImage: "doc.on.doc") { perform(.copy) }
                }
                if context.saveToPhotos {
                    Button(tr("Save to Photos",
                              comment: "A menu item that saves the chosen photos' originals into the system's Photos app on this device."),
                           systemImage: "square.and.arrow.down") { perform(.saveToPhotos) }
                }
            }
        }
        Section {
            if context.showInAllPhotos {
                Button(tr("Show in All Photos", comment: "A menu item that opens the Library's timeline at the chosen photo."),
                       systemImage: "photo.on.rectangle") { perform(.showInAllPhotos) }
            }
            if context.showInArchive {
                Button(tr("Show in Archive",
                          comment: "A menu item that opens Immich's Archive at the chosen photo, which is archived."),
                       systemImage: "archivebox") { perform(.showInArchive) }
            }
            if context.albumCover {
                Button(tr("Use as Album Cover",
                          comment: "A menu item that makes the chosen photo the picture of the album the page shows."),
                       systemImage: "photo.badge.checkmark") { perform(.useAsAlbumCover) }
            }
            if context.folderCover {
                Button(tr("Use as Folder Cover",
                          comment: "A menu item that makes the chosen photo the picture on the card of the server folder the page shows."),
                       systemImage: "photo.badge.checkmark") { perform(.useAsFolderCover) }
            }
            if context.stack {
                Button(tr("Stack", context: "verb",
                          comment: "A menu item that puts the chosen photos in one stack in Immich, shown as one photo with the others under it."),
                       systemImage: "square.stack.3d.up") { perform(.stack) }
            }
            pageItems()
            if let removal = context.removal {
                Button(removal, systemImage: "rectangle.stack.badge.minus", role: .destructive) { perform(.removeFromPage) }
            }
        }
        if context.lock || context.unlock {
            Section {
                if context.lock {
                    Button(tr("Move to Locked Folder…",
                              comment: "A menu item that moves the chosen photos into Immich's Locked Folder, which only a PIN code opens, after asking."),
                           systemImage: "lock") { perform(.lock) }
                } else {
                    Button(tr("Move Out of the Locked Folder",
                              comment: "A menu item on photos in the Locked Folder that moves them back to the library."),
                           systemImage: "lock.open") { perform(.unlock) }
                }
            }
        }
        if context.showsDelete, let title = context.delete {
            Section {
                Button(title, systemImage: "trash", role: .destructive) { perform(.delete) }
            }
        }
    }

    // MARK: The parts

    /// Share, Favorite and Archive in a row along the top, each in its place wherever the menu opens; one alone is a
    /// plain row.
    @ViewBuilder private var row: some View {
        if context.rowCount > 1 {
            ControlGroup { rowButtons }
        } else if context.rowCount == 1 {
            Section { rowButtons }
        }
    }

    @ViewBuilder private var rowButtons: some View {
        if context.share {
            Button(tr("Share",
                      comment: "A button or menu item that opens the system's share sheet for the chosen photos or item."), systemImage: "square.and.arrow.up") { perform(.share) }
        }
        if context.favorite {
            Button(context.allFavorite ? tr("Unfavorite",
                                            comment: "A button or menu item that takes the chosen photos out of the favorites.") : tr("Favorite", context: "verb",
                                                                                                                                      comment: "A button or menu item that marks the chosen photos as favorites."),
                   systemImage: context.allFavorite ? "heart.slash" : "heart") {
                perform(.favorite(!context.allFavorite))
            }
        }
        if context.archive {
            Button(context.allArchived ? tr("Unarchive",
                                            comment: "A menu item that takes the chosen photos out of Immich's Archive, back into the timeline.") : tr("Archive", context: "verb",
                                                                                                                                                         comment: "A menu item that moves the chosen photos into Immich's Archive, out of the timeline."),
                   systemImage: context.allArchived ? "tray.and.arrow.up" : "archivebox") {
                perform(.archive(!context.allArchived))
            }
        }
    }

    private var adjustInfoMenu: some View {
        Menu {
            if context.adjustDate {
                Button(tr("Adjust Date & Time",
                          comment: "A menu item that changes when the chosen photos were taken, and the title of the sheet that does it."), systemImage: "calendar") { perform(.adjustDate) }
            }
            if context.adjustLocation {
                Button(tr("Adjust Location",
                          comment: "A menu item that changes where the chosen photos were taken, and the title of the sheet that does it."), systemImage: "mappin.and.ellipse") { perform(.adjustLocation) }
            }
            if context.adjustDescription {
                Button(tr("Adjust Description",
                          comment: "A menu item that changes the chosen photos' description, and the title of the sheet that does it."), systemImage: "text.alignleft") { perform(.adjustDescription) }
            }
            if context.rating { ratingMenu }
        } label: {
            Label(tr("Adjust Info",
                     comment: "A submenu that changes the chosen photos' date, place, description or rating."), systemImage: "info.circle")
        }
    }

    /// The stars, one to five, and none; the photo's own ticked when it is known.
    private var ratingMenu: some View {
        Menu {
            ForEach(1...5, id: \.self) { stars in
                Toggle(isOn: Binding(get: { context.currentRating == stars }, set: { on in if on { perform(.rate(stars)) } })) {
                    Text(verbatim: String(repeating: "★", count: stars) + String(repeating: "☆", count: 5 - stars))
                }
                .accessibilityLabel(tr(one: "{count} Star", other: "{count} Stars", count: stars,
                                       comment: "VoiceOver's label for a rating in the Rating submenu, shown as stars: the photo is rated this many stars, from 1 to 5."))
            }
            Toggle(isOn: Binding(get: { context.currentRating == 0 }, set: { on in if on { perform(.rate(nil)) } })) {
                Text(tr("No Rating", comment: "An item in the Rating submenu that takes the chosen photo's star rating off."))
            }
        } label: {
            Label(tr("Rating",
                     comment: "A submenu that gives the chosen photo a rating of one to five stars."), systemImage: "star")
        }
    }
}

/// The question before photos go into the Locked Folder, asked by a grid and by the viewer alike.
enum LockedFolderQuestion {
    static func title(_ count: Int) -> String {
        count == 1
            ? tr("Move Item to the Locked Folder?",
                 comment: "The title of the question before the chosen photo is moved into Immich's Locked Folder.")
            : tr(one: "Move {count} Item to the Locked Folder?", other: "Move {count} Items to the Locked Folder?", count: count,
                 comment: "The title of the question before the chosen photos and videos are moved into Immich's Locked Folder.")
    }

    static var message: String {
        tr("Items in the Locked Folder show only there, once it is opened with your PIN code.",
           comment: "The message of the question before photos are moved into Immich's Locked Folder.")
    }

    static var confirm: String {
        tr("Move to Locked Folder",
           comment: "The button in the question that moves the chosen photos into Immich's Locked Folder.")
    }
}

extension PhotoActionsMenu where PageItems == EmptyView {
    init(context: PhotoActionsContext, perform: @escaping (PhotoAction) -> Void) {
        self.init(context: context, perform: perform) { EmptyView() }
    }
}

/// Add To's items: the albums to add to, new ones, and tags. The menu's Add To and the selection bar's hold them.
struct PhotoAddToItems: View {
    let addTo: PhotoAddTo
    let perform: (PhotoAction) -> Void

    var body: some View {
        if addTo.albums || addTo.sharedAlbums {
            Section {
                if addTo.albums {
                    Button(tr("Album…",
                              comment: "An Add To menu item that opens the list of the account's own albums to add the chosen photos to."),
                           systemImage: "rectangle.stack") { perform(.addToAlbum(shared: false)) }
                }
                if addTo.sharedAlbums {
                    Button(tr("Shared Album…",
                              comment: "An Add To menu item that opens the list of albums shared with other people to add the chosen photos to."),
                           systemImage: "rectangle.stack.badge.person.crop") {
                        perform(.addToAlbum(shared: true))
                    }
                }
            }
        }
        if addTo.newAlbums {
            Section {
                Button(tr("New Album…", comment: "An Add To menu item that makes a new album with the chosen photos in it."),
                       systemImage: "plus.rectangle.on.rectangle") { perform(.newAlbum(shared: false)) }
                Button(tr("New Shared Album…",
                          comment: "An Add To menu item that makes a new album with the chosen photos in it, to share with other people."),
                       systemImage: "person.2.crop.square.stack") { perform(.newAlbum(shared: true)) }
            }
        }
        if addTo.tags {
            Section {
                Button(tr("Tag…",
                          comment: "An Add To menu item that opens the list of tags to give the chosen photos."), systemImage: "tag") { perform(.tag) }
            }
        }
    }
}
