// A photo on its way to Immich, full screen, from the phone (ARCHITECTURE.md, "Backing the iPhone up"): a viewer of its
// own rather than the grid's (PhotoViewer), which pages through a grid's model of Immich's assets and loads each
// photo's details, edits, people and stack from Immich, none of which a photo on the phone has yet. It looks as that
// one does: the photos on black, swiped through left and right in the order of the grid it opened from, opening out of
// their tile with the zoom transition and dragged down back into it, a tap hiding every control. At the top Back, the
// day and time over where it stands (uploading, waiting, waiting for Wi-Fi, needing a look, or in Immich) in one
// capsule, and More, the menu of photo actions (PhotoActionsMenu) with what a photo on its way has beside the bottom
// bar: Copy, the phone's copy; Immich's actions show once it has arrived. Along the bottom Share, the phone's copy at
// once, then Favorite, set in Photos and carried with the upload, Info and Edit, which wait for Immich, then Delete,
// from the phone, which iOS asks about, after which it never uploads. A grid opens it with `phoneViewer`, a
// presentation of its own beside the grid's viewer.

import AVKit
import Photos
import SwiftUI

struct PhoneViewer: View {
    let session: LibrarySession?
    @State private var photos: [BackupWaitingPhoto]
    @State private var currentID: String
    @State private var chromeVisible = true
    @State private var sharing: GridAssetIDs?
    @State private var working = false
    @State private var copyError: String?
    @Environment(\.dismiss) private var dismiss
    /// Told the photo shown, so the grid keeps its tile in view and closing zooms back into it.
    var onShow: (String) -> Void = { _ in }

    /// `photos`: the grid's photos on their way in its reading order, left to right.
    init(session: LibrarySession?, photos: [BackupWaitingPhoto], startID: String, onShow: @escaping (String) -> Void = { _ in }) {
        self.session = session
        _photos = State(initialValue: photos)
        _currentID = State(initialValue: startID)
        self.onShow = onShow
    }

    private var center: BackupCenter { BackupCenter.shared }
    private var current: BackupWaitingPhoto? { photos.first { $0.localID == currentID } }

    var body: some View {
        NavigationStack {
            TabView(selection: $currentID) {
                ForEach(photos) { photo in
                    PhonePhotoPage(photo: photo)
                        .tag(photo.localID)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(.black)
            .ignoresSafeArea()
            .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { chromeVisible.toggle() } }
            .toolbar { toolbar }
            .toolbarVisibility(chromeVisible ? .visible : .hidden, for: .navigationBar, .bottomBar)
            .statusBarHidden(!chromeVisible)
            .persistentSystemOverlays(chromeVisible ? .automatic : .hidden)
            .shareSheet(item: $sharing) { request in
                ShareContent(session: session, phoneIDs: request.ids)
            }
            .alert(tr("Can't Copy the Photo", comment: "The title of the alert when copying a photo from the device failed; the system's reason is below it."),
                   isPresented: Binding(get: { copyError != nil }, set: { if !$0 { copyError = nil } })) {
                Button(tr("OK", comment: "A button that closes a message after it has been read.")) {}
            } message: {
                Text(copyError ?? "")
            }
        }
        .onChange(of: currentID, initial: true) { _, id in onShow(id) }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(tr("Back", comment: "The button at the top left of the photo viewer that closes it and goes back to the grid; read by VoiceOver."),
                   systemImage: "chevron.backward") { dismiss() }
        }
        ToolbarItem(placement: .principal) {
            PhoneTitleCapsule(title: title, subtitle: standing)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .topBarTrailing) {
            Menu(tr("More", comment: "The name of the menu with more actions for the photo or item; read by VoiceOver."), systemImage: "ellipsis") {
                PhotoActionsMenu(context: moreContext) { action in
                    switch action {
                    case .copy: copy()
                    case .share: sharing = GridAssetIDs(ids: [currentID])
                    case .favorite(let value): setFavorite(value)
                    default: break
                    }
                }
            }
            .disabled(current == nil)
        }
        ToolbarItem(placement: .bottomBar) {
            Button(tr("Share", comment: "A button or menu item that opens the system's share sheet for the chosen photos or item."),
                   systemImage: "square.and.arrow.up") { sharing = GridAssetIDs(ids: [currentID]) }
                .disabled(current == nil)
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItemGroup(placement: .bottomBar) {
            let favorite = current?.favorite == true
            Button(favorite
                   ? tr("Unfavorite", comment: "A button, menu item or key command that takes the photo shown out of Favorites.")
                   : tr("Favorite", context: "verb", comment: "A button, menu item or key command that marks the chosen photos as favorites."),
                   systemImage: favorite ? "heart.fill" : "heart") {
                setFavorite(!favorite)
            }
            .contentTransition(.symbolEffect(.replace))
            .disabled(current == nil || working)
            Button(tr("Info", comment: "A button in the photo viewer's bar that shows or hides the photo's details: date, camera, place, people, albums."),
                   systemImage: "info.circle") {}
                .disabled(true)
                .accessibilityHint(tr("On its way to Immich", comment: "VoiceOver's hint for a button in the viewer of a photo still on its way to Immich: it does nothing until the photo has arrived."))
            Button(tr("Edit", comment: "A button or menu item that starts editing the item it is on."), systemImage: "slider.horizontal.3") {}
                .disabled(true)
                .accessibilityHint(tr("On its way to Immich", comment: "VoiceOver's hint for a button in the viewer of a photo still on its way to Immich: it does nothing until the photo has arrived."))
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Button(tr("Delete", comment: "A button or menu item that deletes the chosen item or photos; it may ask first."), systemImage: "trash") { delete() }
                .disabled(current == nil || working)
        }
    }

    /// A photo on its way has Share and Favorite in the row, as the bottom bar has them, then Copy; Delete is the bar's.
    private var moreContext: PhotoActionsContext {
        var context = PhotoActionsContext(place: .viewer)
        context.copy = true
        context.share = true
        context.favorite = true
        context.allFavorite = current?.favorite == true
        context.delete = tr("Delete from {device}", ["device": UIDevice.current.localizedModel],
                            comment: "A menu item that deletes a photo still on its way to Immich from the device; iOS asks first. {device} is the system's name for the device, as iPhone or iPad.")
        return context
    }

    // MARK: Title

    /// Its day and time, by its own clock, as the grid's viewer names a photo's.
    private var title: String {
        guard let created = current?.created else { return "" }
        let wallClock = created.addingTimeInterval(TimeInterval(TimeZone.current.secondsFromGMT(for: created)))
        return ViewerDays.name(wallClock) + " " + ImmichDate.time(wallClock)
    }

    /// Where it stands: in Immich once its upload landed, else its mark's words.
    private var standing: String {
        guard let current else { return "" }
        if let tile = center.libraryTiles.first(where: { $0.id == current.localID }), tile.arrivedAsset != nil {
            return tr("In Immich", comment: "Under the date at the top of the viewer of a photo from the device: its upload has arrived in Immich.")
        }
        return center.mark(current).words
    }

    // MARK: Actions

    /// The phone's copy on the pasteboard.
    private func copy() {
        let id = currentID
        Task {
            do {
                try await PhotoActionWork.copy([], phone: [id], client: nil)
            } catch where !error.isCancellation {
                copyError = error.localizedDescription
            } catch {}
        }
    }

    private func setFavorite(_ favorite: Bool) {
        let id = currentID
        working = true
        Task {
            if await center.setFavorite([id], favorite), let index = photos.firstIndex(where: { $0.localID == id }) {
                photos[index].favorite = favorite
            }
            working = false
        }
    }

    /// Deletes it from the phone, which iOS asks about; the next photo shows, or the viewer closes after the last.
    private func delete() {
        let id = currentID
        working = true
        Task {
            if await center.deleteFromPhone([id]), let index = photos.firstIndex(where: { $0.localID == id }) {
                photos.remove(at: index)
                if photos.isEmpty {
                    dismiss()
                } else {
                    currentID = photos[min(index, photos.count - 1)].localID
                }
            }
            working = false
        }
    }
}

extension View {
    /// The Library grid's photos on their way, opened from the phone over the grid (GridPageState.openedPhone), in the
    /// grid's reading order so a swipe goes to the tile beside it, oldest first where the grid reads up to its newest
    /// photos at the bottom; closing zooms back into the tile of the photo shown last.
    func phoneViewer(session: LibrarySession, state: GridPageState, photos: [BackupWaitingPhoto], readsUp: Bool,
                     zoomNamespace: Namespace.ID) -> some View {
        @Bindable var state = state
        return fullScreenCover(item: $state.openedPhone) { opened in
            let ordered = photos.sorted { left, right in
                let earlier = (left.created ?? .distantPast) < (right.created ?? .distantPast)
                return readsUp ? earlier : !earlier
            }
            PhoneViewer(session: session, photos: ordered,
                        startID: BackupWaitingPhoto.localID(gridID: opened.id) ?? opened.id) { localID in
                state.shownPhone = BackupWaitingPhoto.gridPrefix + localID
            }
            .navigationTransition(.zoom(sourceID: state.shownPhone ?? opened.id, in: zoomNamespace))
        }
    }
}

/// The day and time over where the photo stands, in a glass capsule of its own, as the grid's viewer titles a photo.
private struct PhoneTitleCapsule: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.headline)
                .lineLimit(1)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 22)
        .frame(minHeight: 44)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("Photo Title")
        .opacity(title.isEmpty && subtitle.isEmpty ? 0 : 1)
    }
}

/// One photo on its way, whole on black: its picture at the screen's size, or its video in the system's player.
private struct PhonePhotoPage: View {
    let photo: BackupWaitingPhoto
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                if let player {
                    VideoPlayer(player: player)
                } else if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .task(id: photo.localID) { await load(geometry.size) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(photo.isVideo
                            ? tr("Video", comment: "VoiceOver's label for a video from the device, shown whole in its viewer.")
                            : tr("Photo", comment: "VoiceOver's label for a photo from the device, shown whole in its viewer."))
        .accessibilityIdentifier("Phone Photo")
    }

    private func load(_ size: CGSize) async {
        if photo.isVideo {
            if let item = await PhoneImages.playerItem(photo.localID) { player = AVPlayer(playerItem: item) }
            return
        }
        let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
        for await picture in PhoneImages.pictures(photo.localID, size: pixels, mode: .aspectFit) {
            image = picture
        }
    }
}
