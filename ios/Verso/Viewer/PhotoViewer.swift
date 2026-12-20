// The photo viewer on iOS, as Photos has it: the grid's photos full screen, swiped through left and right in the grid's
// order (ViewerPager), shown in place over the grid, the photo flying out of its tile and back, or dragged down back
// into it (ViewerHost), and pinched to zoom. A tap hides every control, leaving the photo on black. The controls are
// glass, in bars of the viewer's own where the system's would be, so they fade where they stand as it opens, closes and
// is tapped (the system's slide, and take no touch while they do): at the top Back, the place over the day and time in
// one capsule, and More; under Back a
// Live Photo's LIVE badge, and under More a stacked photo's badge, which opens its stack (ViewerStackSheet); above the
// bottom bar a filmstrip of the photos beside it; along the bottom Share, then Favorite, Info and Edit together, then
// Delete, or Restore and Delete Permanently in Recently Deleted. In a regular width (an iPad), as Photos has it there,
// the bottom bar's buttons are in the top bar, Share and Favorite together beside Back and Edit, Info and Delete
// together before More, with the filmstrip alone at the foot. Edit turns and crops the picture (ViewerPictureEditor). A
// swipe up or Info slides the photo up with its details beneath (ViewerDetails), or on an iPad brings them in a panel
// at the trailing side (ViewerStage). The keyboard's keys are the viewer's own (ViewerKeys). More is the
// menu of photo actions a long press on a tile shows (PhotoActionsMenu), for the photo shown, with Start Slideshow;
// what the bar holds it leaves to the bar. Deleting, archiving or hiding a photo shows the next one, through the
// grid's model, so the grids change with it.

import SwiftUI
import UIKit

struct PhotoViewer: View {
    let session: LibrarySession
    /// The grid it opened from, whose photos it pages through.
    let model: AssetGridModel
    /// The host it is shown in, which closes it.
    let host: ViewerHost
    @State private var state: ViewerState
    @State private var confirmingDelete = false
    /// Move to Locked Folder… was chosen, and is being asked.
    @State private var confirmingLock = false
    @State private var copying = false
    /// The originals going into the phone's photo library (Save to Photos), and the last time they arrived.
    @State private var saving = false
    @State private var saved = 0
    /// Add To's albums and tags, from the menu of photo actions.
    @State private var actionSheet: PhotoActionSheet?
    /// The photo in the share sheet.
    @State private var sharing: GridAssetIDs?
    @State private var actionError: String?
    /// Look Up Place Names with Apple Maps, from the account's Verso Settings: off, places are named from Immich's data alone.
    @AppStorage(ViewerPlaceNames.appleMapsKey) private var looksUpPlaceNames = false
    @Environment(LibraryChrome.self) private var chrome: LibraryChrome?
    @Environment(\.pushRoute) private var pushRoute
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// The bars' buttons are at the top, as Photos has them on an iPad, the details in a panel beside the photo.
    private var barsAtTop: Bool { horizontalSizeClass == .regular }
    /// The room a resized iPad window's controls take at its top leading corner, which Back keeps clear of.
    @State private var controlsInset: CGFloat = 0

    /// The state says which photo it opens on and whether the grid shows the model's photos last to first
    /// (ViewerState.readsBackwards); the host shares it, for the photo's flight and its drag.
    init(state: ViewerState, host: ViewerHost) {
        session = state.session
        model = state.model
        self.host = host
        _state = State(initialValue: state)
    }

    var body: some View {
        @Bindable var state = state
        let titles = titles
        NavigationStack(path: $state.detailsPath) {
            ZStack {
                ViewerStage(state: state, modelRevision: modelRevision)
                controls(titles)
            }
            // The keyboard's keys while the photo shows: the arrows, Space, ".", ⌘I, ⌘⌫ and Esc.
            .background(ViewerKeys(state: state))
            // For UI tests, which ask whether a viewer shows.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("Viewer")
            .navigationTitle(titles.title)
            .navigationBarTitleDisplayMode(.inline)
            // The bars are the viewer's own (`controls`); the pages its details open have the system's.
            .toolbar(.hidden, for: .navigationBar)
            // The stage draws the backdrop, which fades in and out with the viewer.
            .containerBackground(.clear, for: .navigation)
            .statusBarHidden(state.isOpen && (!state.chromeVisible || (state.detailsActive && !barsAtTop)))
            .persistentSystemOverlays(state.chromeVisible ? .automatic : .hidden)
            .navigationDestination(for: ViewerDetailsRoute.self) { route in destination(route) }
            .sheet(item: $state.presented) { presentation in
                ViewerPresentationSheet(state: state, presentation: presentation)
            }
            .sheet(item: $actionSheet) { sheet in
                PhotoActionSheetView(session: session, sheet: sheet) { _ in }
            }
            .shareSheet(item: $sharing, fromTop: barsAtTop) { request in shareContent(request.ids) }
            .sensoryFeedback(.success, trigger: saved)
            .fullScreenCover(item: $state.editing) { asset in
                ViewerPictureEditor(session: session, asset: asset)
            }
            .fullScreenCover(isPresented: $state.slideshowShown) {
                ViewerSlideshow(state: state) { item in
                    state.slideshowShown = false
                    if let item { state.jump(to: item) }
                }
            }
            // A viewer opened from the details' pages (a person's photos, say) shows over this one.
            .alert(tr("Something Went Wrong", comment: "The title of the alert shown when an action on the photo shown failed; the reason is under it."),
                   isPresented: errorShown) {
                Button(tr("OK", comment: "A button that closes a message after it has been read.")) {}
            } message: {
                Text(model.lastError ?? actionError ?? "")
            }
            .alert(tr("Can't Change the Album", comment: "The title of the alert shown when adding photos to an album, or changing it, failed; the reason is under it."),
                   isPresented: albumErrorShown) {
                Button(tr("OK", comment: "A button that closes a message after it has been read.")) {}
            } message: {
                Text(session.albumActions.error ?? "")
            }
        }
        .viewerHost()
        .onAppear(perform: start)
        .onDisappear {
            state.stop()
            chrome?.viewerShown(state, false)
        }
        // The keyboard's commands leave the photo alone while a sheet or a question of the viewer's shows over it.
        .onChange(of: sharing != nil || actionSheet != nil || confirmingDelete || confirmingLock, initial: true) { _, shown in
            state.sheetShown = shown
        }
        .task(id: "\(state.currentID)|\(session.metadata.revision)|\(state.detailsAttempt)") {
            await state.loadDetails()
        }
        .task(id: placeKey) {
            if looksUpPlaceNames { await state.lookUpPlaceName() }
        }
        .task(id: state.currentID) { await state.loadRatingsPreference() }
        // A video's title in Now Playing is the capsule's, kept as its place is found.
        .onChange(of: [state.currentID, titles.title], initial: true) { _, named in
            guard state.currentItem?.isVideo == true else { return }
            state.video.nameForNowPlaying(named[1], itemID: named[0])
        }
    }

    private func start() {
        let host = host
        state.start(close: { host.close() })
        // The keyboard's commands reach the viewer in front (VersoCommands): its bar's Favorite and Delete.
        state.keyActions = ViewerKeyActions(favorite: toggleFavorite, delete: { confirmingDelete = true }, archive: archiveKey)
        chrome?.viewerShown(state, true)
        // Where the viewer opened from a tab's page, the details' people, albums and tags open on that tab's stack,
        // as a link there does, once the viewer has closed into its tile; the Locked Folder keeps them inside the
        // viewer.
        if chrome != nil, session.lockedFolder == nil {
            let push = pushRoute
            state.openInTab = { route in
                host.close { push(route) }
            }
        }
    }

    // MARK: Title

    /// As Photos titles a photo: its place over the day and time; with no place, the day over the time. The place is
    /// Immich's most precise name for it, its city, else its state or country, as the Mac's details name it; with Look
    /// Up Place Names with Apple Maps on, the point of interest Apple's maps name there comes first.
    private var titles: (title: String, subtitle: String) {
        guard let item = state.currentItem else { return ("", "") }
        let details = state.currentDetails
        let exif = details?.exifInfo
        let named = looksUpPlaceNames ? details.flatMap { state.placeName(for: $0) } : nil
        let place = [named, exif?.city, exif?.state, exif?.country, item.city].compactMap { $0 }.first { !$0.isEmpty }
        guard let date = details.flatMap({ ImmichDate.parse($0.localDateTime) }) ?? item.date else { return (place ?? "", "") }
        let day = ViewerDays.name(date)
        if let place { return (place, day + " " + ImmichDate.time(date)) }
        return (day, ImmichDate.time(date))
    }

    /// The shown photo and its coordinates, so the place is asked for again once they are known or changed, or once
    /// Apple's names are switched on.
    private var placeKey: String {
        let exif = state.currentDetails?.exifInfo
        return "\(state.currentID)|\(exif?.latitude ?? 0)|\(exif?.longitude ?? 0)|\(looksUpPlaceNames)"
    }

    /// Changes as the model's months load or change, for the pager to ask for the neighbours again.
    private var modelRevision: Int {
        var hasher = Hasher()
        for section in model.sections {
            hasher.combine(section.id)
            hasher.combine(section.count)
            hasher.combine(section.assets == nil)
        }
        return hasher.finalize()
    }

    // MARK: Controls

    private var currentIDs: [String] { [state.currentID] }

    /// The controls, in Photos' places: the top bar, the LIVE badge under Back and the stack's badge under More, the
    /// filmstrip above the bottom bar (for a video, its bar: ViewerVideoBar), and the bottom bar. They show while the viewer is open and the controls are, and
    /// none while a drag down or a pinch takes the photo away; with the details up, the bottom bar alone. Fading in, they take
    /// touches from its first moment.
    private func controls(_ titles: (title: String, subtitle: String)) -> some View {
        let shown = state.isOpen && state.chromeVisible && state.closeDrag == nil && state.closePinch == nil
        let topShown = shown && !state.detailsActive
        // With the bars at the top, they stay beside the details' panel, as the bottom bar stays beside the details.
        let barShown = barsAtTop ? shown : topShown
        return VStack(spacing: 0) {
            topBar(titles)
                .opacity(barShown ? 1 : 0)
                .allowsHitTesting(barShown)
            HStack(alignment: .top, spacing: 0) {
                if topShown, let item = state.currentItem, item.livePhotoVideoID != nil {
                    ViewerLiveBadge(state: state, item: item)
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
                if topShown, let count = state.stackCount, count > 1 {
                    ViewerStackBadge(count: count) { state.showStack() }
                        .disabled(state.currentDetails?.stack == nil)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 16)
            // Where they were under the system's bar, which reached 10 points below its buttons.
            .padding(.top, 18)
            .overlay(alignment: .top) {
                if topShown, let notice = state.liveNotice {
                    ViewerLiveNotice(state: state, notice: notice)
                        .padding(.top, 8)
                        .transition(.opacity)
                }
            }
            Spacer(minLength: 0)
            if topShown, state.currentItem?.isVideo == true {
                // Its ends line up with the bottom bar's, 28 points from the edges; on an iPad, as wide as a sheet, in
                // the middle.
                ViewerVideoBar(video: state.video) { state.fadeChromeForVideo() }
                    .frame(maxWidth: barsAtTop ? 640 : .infinity)
                    .padding(.horizontal, 28)
                    .padding(.bottom, barsAtTop ? 16 : 12)
                    .transition(.opacity)
            } else if topShown, model.totalCount > 1 {
                ViewerFilmstrip(state: state)
                    .padding(.bottom, barsAtTop ? 16 : 10)
                    .transition(.opacity)
            }
            if !barsAtTop {
                bottomBar
                    .opacity(shown ? 1 : 0)
                    .allowsHitTesting(shown)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Back, the place and day in their capsule, and More, where the system's bar has them: glass circles of 44 points,
    /// 20 from the edges, at the top of the safe area (as the system's bar has them on an iPhone 17 Pro Max).
    private func topBar(_ titles: (title: String, subtitle: String)) -> some View {
        Group {
            if barsAtTop {
                topBarWithActions
                    // The title in the middle of the screen, whatever the sides hold, and never over them.
                    .overlay {
                        ViewerTitleCapsule(title: titles.title, subtitle: titles.subtitle) { state.toggleDetails() }
                            .frame(maxWidth: 320)
                    }
            } else {
                HStack(spacing: 8) {
                    Button(tr("Back", comment: "The button at the top left of the photo viewer that closes it and goes back to the grid; read by VoiceOver."),
                           systemImage: "chevron.backward") { host.close() }
                        .modifier(ViewerBarCircle(size: 44))
                    Spacer(minLength: 0)
                    ViewerTitleCapsule(title: titles.title, subtitle: titles.subtitle) { state.toggleDetails() }
                    Spacer(minLength: 0)
                    moreMenu
                        .modifier(ViewerBarCircle(size: 44))
                }
            }
        }
        .padding(.leading, max(20, controlsInset + 8))
        .padding(.trailing, 20)
        .frame(height: 44)
        .windowControlsInset($controlsInset)
    }

    /// The top bar on an iPad, as Photos': Back, then Share and Favorite together; at the other end Edit, Info, Delete
    /// and More together (in Recently Deleted, Restore, Info, Delete Permanently and More).
    private var topBarWithActions: some View {
        HStack(spacing: 8) {
            Button(tr("Back", comment: "The button at the top left of the photo viewer that closes it and goes back to the grid; read by VoiceOver."),
                   systemImage: "chevron.backward") { host.close() }
                .modifier(ViewerBarCircle(size: 44))
            if model.source != .trash {
                HStack(spacing: 0) {
                    shareButton.modifier(ViewerBarItem(width: 52, height: 44))
                    favoriteButton.modifier(ViewerBarItem(width: 52, height: 44))
                }
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                if model.source == .trash {
                    restoreButton.modifier(ViewerBarItem(width: 52, height: 44))
                } else {
                    editButton.modifier(ViewerBarItem(width: 52, height: 44))
                }
                infoButton.modifier(ViewerBarItem(width: 52, height: 44))
                deleteButton.modifier(ViewerBarItem(width: 52, height: 44))
                moreMenu.modifier(ViewerBarItem(width: 52, height: 44))
            }
            .glassEffect(.regular.interactive(), in: .capsule)
        }
    }

    /// Share, then Favorite, Info and Edit in one capsule, then Delete, where the system's bottom bar has them: circles
    /// of 48 points, 28 from the edges, their foot 6 points into the bottom safe area; in Recently Deleted, Restore, Info
    /// and Delete Permanently.
    private var bottomBar: some View {
        HStack(spacing: 0) {
            if model.source == .trash {
                restoreButton.modifier(ViewerBarCircle(size: 48))
                Spacer(minLength: 0)
                infoButton.modifier(ViewerBarCircle(size: 48))
                Spacer(minLength: 0)
                deleteButton.modifier(ViewerBarCircle(size: 48))
            } else {
                shareButton.modifier(ViewerBarCircle(size: 48))
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    favoriteButton.modifier(ViewerBarItem(width: 55, height: 48))
                    infoButton.modifier(ViewerBarItem(width: 56, height: 48))
                    editButton.modifier(ViewerBarItem(width: 55, height: 48))
                }
                .glassEffect(.regular.interactive(), in: .capsule)
                Spacer(minLength: 0)
                deleteButton.modifier(ViewerBarCircle(size: 48))
            }
        }
        .padding(.horizontal, 28)
        .frame(height: 48)
        .padding(.bottom, -6)
    }

    /// The share sheet for the photo shown, as a grid's (ShareSheet.swift): its original downloads only once an app in
    /// the sheet takes it, and Create Link… and Add to Link… are beside the apps where they apply.
    private var shareButton: some View {
        Button(tr("Share", comment: "A button or menu item that opens the system's share sheet for the chosen photos or item."),
               systemImage: "square.and.arrow.up") { sharing = GridAssetIDs(ids: [state.currentID]) }
            .disabled(state.currentItem == nil)
    }

    /// What Share shares of the photo shown: as the grid decides it, the original under its own name and in its own
    /// format once the photo's details have loaded.
    private func shareContent(_ ids: [String]) -> ShareContent {
        var content = PhotoActionsRules(model: model, session: session, chrome: chrome).shareContent(ids)
        if let item = state.currentItem, ids == [item.id], let details = state.currentDetails {
            let original = ViewerOriginal(item: item, details: details, client: session.client)
            content.originals = [ShareOriginal(id: item.id, isVideo: item.isVideo, name: original.name, type: original.type)]
        }
        return content
    }

    private var favoriteButton: some View {
        let favorite = state.currentItem?.isFavorite == true
        return Button(favorite
                      ? tr("Unfavorite", comment: "A button, menu item or key command that takes the photo shown out of Favorites.")
                      : tr("Favorite", context: "verb", comment: "A button, menu item or key command that marks the chosen photos as favorites."),
                      systemImage: favorite ? "heart.fill" : "heart",
                      action: toggleFavorite)
        .contentTransition(.symbolEffect(.replace))
        .disabled(!model.canMutate(currentIDs))
    }

    /// In Favorites, unfavoriting takes the photo out of the grid, and the next one shows.
    private func toggleFavorite() {
        guard model.canMutate(currentIDs) else { return }
        let favorite = state.currentItem?.isFavorite == true
        leave { id in await model.setFavorite([id], !favorite) }
    }

    private var infoButton: some View {
        Button(tr("Info", comment: "A button in the photo viewer's bar that shows or hides the photo's details: date, camera, place, people, albums."),
               systemImage: state.showsDetails ? "info.circle.fill" : "info.circle") {
            state.toggleDetails()
        }
    }

    /// Photos' Edit: the editor that turns and crops the picture, for the photos Immich can edit.
    private var editButton: some View {
        Button(tr("Edit", comment: "A button or menu item that starts editing the item it is on."),
               systemImage: "slider.horizontal.3") { state.edit() }
            .disabled(!state.canEditPicture)
    }

    private var deleteButton: some View {
        Button(deletesPermanently
               ? tr("Delete Permanently", comment: "A button, menu item or key command that deletes the photo for good, without Recently Deleted; it asks first.")
               : tr("Delete", comment: "A button or menu item that deletes the chosen item or photos; it may ask first."),
               systemImage: "trash") { confirmingDelete = true }
            .disabled(!model.canDelete(currentIDs))
            .confirmationDialog(deleteActionTitle, isPresented: $confirmingDelete, titleVisibility: .hidden) {
                Button(deleteActionTitle, role: .destructive) {
                    let permanently = deletesPermanently
                    leave { id in await model.delete([id], permanently: permanently) }
                }
            } message: {
                Text(deleteMessage)
            }
    }

    private var restoreButton: some View {
        Button(tr("Restore", comment: "A button in Recently Deleted that puts the photo back in the library."),
               systemImage: "arrow.uturn.backward") {
            leave { id in await model.restore([id]) }
        }
        .disabled(!model.canDelete(currentIDs))
    }

    // MARK: More

    /// More: the menu of photo actions every place shares (PhotoActionsMenu), for the photo shown, with the slideshow
    /// among the page's own; Delete is the bar's, and Share and Favorite are both the bar's and the menu's row.
    private var moreMenu: some View {
        Menu {
            PhotoActionsMenu(context: actionsContext, perform: perform) {
                Button(tr("Start Slideshow", comment: "A menu item in the photo viewer's More menu that shows the photos one after another, full screen."),
                       systemImage: "play.rectangle") { state.slideshowShown = true }
                    .disabled(state.currentItem == nil)
            }
        } label: {
            if copying || saving {
                ProgressView()
            } else {
                Label(tr("More", comment: "The name of the menu with more actions for the photo or item; read by VoiceOver."), systemImage: "ellipsis")
            }
        }
        .confirmationDialog(LockedFolderQuestion.title(1), isPresented: $confirmingLock, titleVisibility: .visible) {
            Button(LockedFolderQuestion.confirm) { leave { id in await model.moveToLockedFolder([id]) } }
        } message: {
            Text(LockedFolderQuestion.message)
        }
    }

    /// What the menu offers for the photo shown, by the grid's rules: Remove from Album alone of the page's removals,
    /// and the photo's own rating ticked.
    private var actionsContext: PhotoActionsContext {
        var context = PhotoActionsRules(model: model, session: session, chrome: chrome)
            .context(for: [state.currentID], place: .viewer, ratingsEnabled: state.ratingsEnabled)
        if model.source.albumID.map(canEditAlbum) != true { context.removal = nil }
        context.currentRating = state.currentDetails?.exifInfo?.rating ?? 0
        if copying || saving {
            context.copy = false
            context.saveToPhotos = false
        }
        return context
    }

    /// ⌘L: the menu's Archive or Unarchive for the photo shown, as the Mac's key; nil where neither applies.
    private func archiveKey() -> GridKeys.Action? {
        let context = actionsContext
        guard context.archive else { return nil }
        return GridKeys.Action(title: context.allArchived ? tr("Unarchive",
                                                               comment: "A menu item that takes the chosen photos out of Immich's Archive, back into the timeline.")
                                   : tr("Archive", context: "verb",
                                        comment: "A menu item that moves the chosen photos into Immich's Archive, out of the timeline.")) {
            perform(.archive(!context.allArchived))
        }
    }

    private func perform(_ action: PhotoAction) {
        let id = state.currentID
        switch action {
        case .copy: copyCurrent()
        case .saveToPhotos: saveCurrent()
        case .lock: confirmingLock = true
        case .unlock: leave { id in await model.removeFromLockedFolder([id]) }
        case .share: sharing = GridAssetIDs(ids: [id])
        case .favorite: toggleFavorite()
        case .archive(let archiving): leave { id in await model.setArchived([id], archiving) }
        case .addToAlbum(let shared): actionSheet = PhotoActionSheet(kind: .addToAlbum(shared: shared), ids: [id])
        case .newAlbum(let shared): actionSheet = PhotoActionSheet(kind: .newAlbum(shared: shared), ids: [id])
        case .tag: actionSheet = PhotoActionSheet(kind: .tag, ids: [id])
        case .adjustDate: if let details = state.currentDetails { state.present(.date(details)) }
        case .adjustLocation: if let details = state.currentDetails { state.present(.location(details)) }
        case .adjustDescription: state.editCaption()
        case .rate(let stars): rate(stars)
        case .showInAllPhotos: showInLibrary()
        case .showInArchive: showInArchive()
        case .useAsAlbumCover: useAsAlbumCover(id)
        case .useAsFolderCover: if let path = model.source.folderPath { session.services.folderCovers.choose(id, for: path) }
        case .removeFromPage: if let albumID = model.source.albumID { removeFromAlbum(albumID) }
        // The viewer's bar holds them; the menu leaves them to it.
        case .delete, .restore, .stack: break
        }
    }

    /// The shown photo's stars, as the details' stars set them.
    private func rate(_ stars: Int?) {
        let id = state.currentID
        let update = stars.map { MetadataUpdate(ids: [id], rating: $0) } ?? MetadataUpdate(ids: [id], clearRating: true)
        let session = session
        Task { _ = await session.metadata.update(update, session: session) }
    }

    /// The album the grid shows, with the shown photo as its cover.
    private func useAsAlbumCover(_ id: String) {
        guard let albumID = model.source.albumID else { return }
        let session = session
        session.albumActions.perform(session: session, albumID: albumID, reloadTimeline: false) {
            _ = try await session.client.updateAlbum(albumID, AlbumUpdate(albumThumbnailAssetId: id))
        }
    }

    // MARK: Actions

    /// Locked items skip Recently Deleted, as in Immich, and a server without a trash deletes at once.
    private var deletesPermanently: Bool {
        model.source == .trash || model.source == .locked || !session.features.trash
    }

    private var deleteActionTitle: String {
        if deletesPermanently {
            return tr("Delete Permanently", comment: "A button, menu item or key command that deletes the photo for good, without Recently Deleted; it asks first.")
        }
        return state.currentItem?.isVideo == true
            ? tr("Delete Video", comment: "The button in the question before deleting the video shown in the viewer that deletes it.")
            : tr("Delete Photo", comment: "The button in the question before deleting the photo shown in the viewer that deletes it.")
    }

    private var deleteMessage: String {
        let isVideo = state.currentItem?.isVideo == true
        if deletesPermanently {
            return isVideo
                ? tr("This video will be deleted permanently. This can't be undone.",
                     comment: "The message of the question before deleting the video shown for good.")
                : tr("This photo will be deleted permanently. This can't be undone.",
                     comment: "The message of the question before deleting the photo shown for good.")
        }
        return isVideo
            ? tr("This video will be moved to Recently Deleted.",
                 comment: "The message of the question before deleting the video shown. Recently Deleted is the page deleted photos stay on for a while.")
            : tr("This photo will be moved to Recently Deleted.",
                 comment: "The message of the question before deleting the photo shown. Recently Deleted is the page deleted photos stay on for a while.")
    }

    /// Runs an action on the shown photo that may take it out of the grid; the next photo then shows.
    private func leave(_ action: @escaping @MainActor (String) async -> Void) {
        let state = state
        Task { await state.performLeaving(action) }
    }

    /// The shown photo's original into the phone's photo library, as the grid's Save to Photos.
    private func saveCurrent() {
        let id = state.currentID
        let session = session
        saving = true
        Task {
            do {
                _ = try await PhotoActionWork.saveToPhotos([id], phone: 0, session: session)
                saved += 1
            } catch where !error.isCancellation {
                session.handle(error)
                actionError = error.localizedDescription
            } catch {}
            saving = false
        }
    }

    private func copyCurrent() {
        guard let item = state.currentItem else { return }
        let original = ViewerOriginal(item: item, details: state.currentDetails, client: session.client)
        copying = true
        Task {
            do {
                try await original.copyToPasteboard()
            } catch where !error.isCancellation {
                session.handle(error)
                actionError = error.localizedDescription
            } catch {}
            copying = false
        }
    }

    /// The Library tab at its own page, scrolled to the photo, as the grid's Show in All Photos; the viewer closes.
    private func showInLibrary() {
        guard let chrome else { return }
        let id = state.currentID
        host.close()
        chrome.showInLibrary(id, from: model, session: session)
    }

    /// The Archive at the photo, as the grid's Show in Archive; the viewer closes.
    private func showInArchive() {
        guard let chrome else { return }
        let id = state.currentID
        host.close()
        chrome.showInArchive(id, from: model, session: session)
    }

    private func canEditAlbum(_ albumID: String) -> Bool {
        let userID = session.user?.id
        if let details = session.albumActions.details[albumID] { return details.canEdit(userID) }
        return session.albums.first { $0.id == albumID }?.canEdit(userID) == true
    }

    /// Takes the photo out of the album the grid shows, as the Mac's Remove from Album; it stays in the library.
    private func removeFromAlbum(_ albumID: String) {
        let session = session
        let model = model
        leave { id in
            do {
                try await model.removeFromAlbum([id])
            } catch {
                session.handle(error)
                session.albumActions.error = error.localizedDescription
            }
            session.invalidateAlbumGrid(albumID)
            await session.reloadAlbums()
        }
    }

    // MARK: Pages inside the viewer

    @ViewBuilder
    private func destination(_ route: ViewerDetailsRoute) -> some View {
        switch route {
        case .person(let id, let name):
            AssetGridPage(session: session, source: .person(id), title: name.isEmpty
                          ? tr("Unnamed Person", comment: "The title of the photos of a person Immich recognised who has no name yet.")
                          : name)
        case .album(let album):
            AlbumPage(session: session, album: album)
        case .tag(let id, let name):
            AssetGridPage(session: session, source: .explore(.tag(id)), title: name)
        case .place(let latitude, let longitude, let title):
            ViewerPlaceMap(latitude: latitude, longitude: longitude, title: title)
        }
    }

    // MARK: Alerts

    private var errorShown: Binding<Bool> {
        Binding(get: { model.lastError != nil || actionError != nil },
                set: { shown in
                    if !shown {
                        model.lastError = nil
                        actionError = nil
                    }
                })
    }

    private var albumErrorShown: Binding<Bool> {
        Binding(get: { session.albumActions.error != nil },
                set: { shown in if !shown { session.albumActions.error = nil } })
    }
}
