import AVKit
import SwiftUI
import UniformTypeIdentifiers

/// Single-asset viewer shown in place of the grid (like double-clicking in Photos). Below the photo, a two-finger scroll
/// down, are its people, its place and its details, as Photos has them; the Info panel (⌘I) shows them beside it too.
struct AssetViewer: View {
    @Environment(LibrarySession.self) private var session
    @Bindable var model: AssetGridModel
    let item: AssetItem
    @Binding var playLive: Bool
    let onDelete: ([String]) -> Void
    var onTags: ([String], Bool) -> Void = { _, _ in }
    /// ⌫ in an album: takes the photo out of it.
    var onRemove: ([String]) -> Void = { _ in }
    /// The toolbar's zoom buttons, ⌘+ and ⌘−.
    var zoomRequest: PhotoZoomRequest?
    /// Z, which the page turns into a zoom request.
    var onZoom: (PhotoZoomRequest.Zoom) -> Void = { _ in }
    /// The face boxes to draw, while the page shows face names.
    var faces: [PeopleFace] = []
    /// Pinching the photo smaller than it fits closes it, as in Photos; the page flies it back into the grid from the
    /// scale the pinch left it at.
    var onPinchClose: ((Double) -> Void)?
    /// While a pinch shrinks the photo, the page shows the grid behind it, through the fading backdrop.
    var onPinchChange: (Bool) -> Void = { _ in }
    /// The photo's zoom, for the toolbar's slider.
    var onScaleChange: (Double) -> Void = { _ in }
    /// Double-clicking the map below the photo opens it out over the photo.
    var onExpandMap: (PhotoPlace) -> Void = { _ in }
    /// Esc and Back close what the page shows over the photo, such as the opened-out map, before the photo.
    var closeOverlay: () -> Bool = { false }
    /// A trackpad swipe that the photos follow, then the step it ends in (nil to spring back). Without them a swipe
    /// steps when it ends.
    var onSwipeDrag: ((CGFloat) -> Void)?
    var onSwipeEnd: ((Int?) -> Void)?
    /// The pointer is over the photo: the side arrows show, as in Photos. Kept by the page, because each photo gets a
    /// new viewer.
    var showsSideArrows = false

    @Environment(\.viewerContext) private var viewer
    var isPresentation = false
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The LIVE badge's switch, one for every Live Photo (`LivePhotos`).
    @AppStorage(LivePhotos.stillKey) private var livePhotosStill = false
    /// A Live Photo's motion, while this viewer shows it.
    @State private var live: LivePhotoMotion?
    @State private var liveNotice: LiveNotice?
    /// This viewer, as `LivePhotos` tells a step from an opening.
    @State private var viewerToken = UUID()
    @State private var isZoomed = false
    /// The backdrop behind the photo, fading as a pinch shrinks it.
    @State private var backdrop = 1.0
    @State private var pinching = false
    /// The photo whose own HDR version is in (or that has none), so its neighbours' can load. The full-screen viewer
    /// keeps one viewer from photo to photo.
    @State private var detailLoadedID: String?
    @AppStorage(HDRPhotos.enabledKey) private var showHDR = true

    var body: some View {
        Group {
            if isPresentation {
                media
            } else {
                GeometryReader { geometry in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            media.frame(height: geometry.size.height)
                            AssetInspector(assetID: item.id, layout: .belowPhoto, onExpandMap: onExpandMap, source: model.source)
                                .frame(maxWidth: 900)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                    }
                    // No scroll bar on a photo's page, as Photos has none: with scroll bars shown always (a mouse), each
                    // new page took one once its switch settled, and the photo and its details moved sideways.
                    .scrollIndicators(.never)
                    // A zoomed photo pans with two fingers instead.
                    .scrollDisabled(isZoomed)
                }
            }
        }
        .safeAreaInset(edge: .top) { if !isPresentation { AssetsStackButton(item: item, model: model).id(item.id) } }
        .deferredContextMenu {
            if let viewer {
                if !item.isVideo {
                    Button(tr("Copy Image", comment: "A menu item that copies the photo, as shown, to the clipboard.")) { viewer.copy() }
                    Button(tr("Copy Original Image", comment: "A menu item that copies the photo's original file's picture to the clipboard.")) { viewer.copy(original: true) }
                }
                Button(tr("Copy as File", comment: "A menu item that copies the photo's original file to the clipboard, to paste in Finder.")) { viewer.copyFile() }
                Divider()
            }
            if isPresentation {
                // The full-screen menu: the photo's home (`AssetGridModel.homeToShow`), Export, and the Locked Folder.
                switch model.homeToShow([item.id]) {
                case .library: Button(tr("Show in All Photos", comment: "A menu item or button that shows the photo in the library's grid of all photos.")) { viewer?.showAtHome() }
                case .archive: Button(tr("Show in Archive", comment: "A menu item that opens Immich's Archive at the chosen photo, which is archived.")) { viewer?.showAtHome() }
                case nil: EmptyView()
                }
                AssetsExportMenu(ids: [item.id])
                if model.canMoveToLockedFolder([item.id]) {
                    Button(LockedFolderQuestion.menuItem) { model.requestLock([item.id], fullScreen: true) } // asked in this window
                }
            } else {
                AssetActionsMenu(model: model, asset: item, ids: [item.id], onDelete: onDelete, onTags: onTags)
            }
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onAppear {
            isFocused = true
            showLivePhoto()
        }
        .onDisappear {
            live?.leave(viewer: viewerToken)
            LivePhotos.leave(viewer: viewerToken, place: livePlace,
                             stepping: model.viewerID != nil && model.viewerID != item.id)
        }
        .onChange(of: playLive) { _, play in
            if play { live?.play(.whole) } else { live?.stopWhole() }
        }
        .onKeyPress(action: handleKey)
        // ⌫ is the key of the Edit menu's Delete, which takes it before the viewer sees it.
        .onDeleteCommand { delete(command: false) }
        // The Edit menu's Copy (⌘C): the original as a file, and a photo's picture beside it.
        .onCommand(#selector(NSText.copy(_:)), perform: viewer.map { viewer in { viewer.copyFile(withPicture: true) } })
        // The Edit menu's Paste (⌘V) imports what the pasteboard holds, as on the page behind (`PasteImport`).
        .onPasteCommand(of: [.fileURL, .image], validator: { _ in PasteImport.canPaste() ? true : nil }) { (_: Bool) in
            model.pasteImport(session: session)
        }
        .onExitCommand {
            if isPresentation { viewer?.close() } else if !closeOverlay() { model.viewerID = nil }
        }
        .task(id: item.id) { await prefetchNeighbours() }
        .task(id: "\(item.id)-\(detailLoadedID == item.id)") {
            if detailLoadedID == item.id || item.isVideo { await prefetchNeighbourHDR() }
        }
    }

    /// As in Photos: ⌘⌫ deletes; ⌫ takes the photo out of an album, and deletes it elsewhere.
    private func delete(command: Bool) {
        if command || !model.source.removesInsteadOfDeleting { onDelete([item.id]) } else { onRemove([item.id]) }
    }

    private var media: some View {
        ZStack {
            if !isPresentation { Color(nsColor: .windowBackgroundColor).opacity(backdrop).ignoresSafeArea() }

            if viewer?.window != nil && !isPresentation {
                Color(nsColor: .windowBackgroundColor)
            } else if item.isVideo {
                VideoPlayerView(client: session.client, id: item.id,
                                playing: viewer?.slideshow != true || viewer?.paused != true,
                                onFinished: videoFinished,
                                onProgress: { viewer?.videoStalledElapsed = 0 },
                                onFailed: { if viewer?.slideshow == true && viewer?.paused != true { viewer?.step(1) } })
                    .id("\(item.id)-\(viewer?.playbackGeneration ?? 0)")
                    .modifier(ViewerVideoOptionsPlacement(visible: !isPresentation || viewer?.controlsVisible != false))
                    .draggable(OriginalTransfer(id: item.id, isVideo: true, client: session.client))
            } else {
                ZoomableImage(item: item, rotation: viewer?.rotation ?? 0, faces: faces, isZoomed: $isZoomed,
                              zoomRequest: zoomRequest, onPinchClose: isPresentation ? nil : onPinchClose,
                              onDoubleClick: isPresentation ? nil : { model.viewerID = nil },
                              onPinch: isPresentation ? nil : { scale in
                                  backdrop = scale.map(ViewerMotionLayout.backdrop(forPinch:)) ?? 1
                                  if pinching != (scale != nil) {
                                      pinching = scale != nil
                                      onPinchChange(pinching)
                                  }
                              },
                              onScaleChange: onScaleChange, onDetailLoaded: { [id = item.id] in detailLoadedID = id },
                              live: live)
                    .id(item.id)
            }

            if !isPresentation {
                HStack {
                    navButton("chevron.left", delta: -1)
                    Spacer()
                    navButton("chevron.right", delta: 1)
                }
                .padding(.horizontal, 16)
                .opacity(showsSideArrows ? 1 : 0)
                .allowsHitTesting(showsSideArrows)
                .animation(.easeInOut(duration: 0.2), value: showsSideArrows)
            }
        }
        // Under Back, as on the iPhone; the notice at the top's middle.
        .overlay(alignment: .topLeading) {
            if live != nil, !isPresentation {
                ViewerLiveBadge(motion: live, toggle: toggleLivePhotos)
                    .padding(12)
            }
        }
        .overlay(alignment: .top) {
            if let liveNotice {
                ViewerLiveNotice(notice: liveNotice) { notice in
                    guard self.liveNotice == notice else { return }
                    withAnimation(.easeIn(duration: 0.3)) { self.liveNotice = nil }
                }
                .padding(12)
                .transition(.opacity)
            }
        }
        .background(ViewerSwipeNavigation(
            isEnabled: !item.isVideo && !isZoomed && (isPresentation || viewer?.window == nil),
            isCurrent: { [model, id = item.id] in model.viewerID == id },
            onNavigate: { delta in
                if isPresentation { viewer?.stepWithoutWrapping(delta) } else { step(delta) }
            },
            onDrag: isPresentation ? nil : onSwipeDrag,
            onDragEnd: isPresentation ? nil : onSwipeEnd))
    }

    /// The place `LivePhotos` keeps this viewer's photo and motions by: the grid's window viewer, or its full-screen one.
    private var livePlace: String { LivePhotos.place(model, presentation: isPresentation) }

    /// Live Photos move as a step brings them: the LIVE badge says so, and Reduce Motion does not say otherwise.
    private var glimpsesPlay: Bool { !livePhotosStill && !reduceMotion }

    /// A Live Photo's motion, loaded where its glimpse may play (most often ahead, as a neighbour of the photo stepped
    /// from), and played as a step brings it, never as it opens. The window's viewer shows none while the full-screen
    /// one is up over it.
    private func showLivePhoto() {
        let stepped = LivePhotos.arrive(item.id, viewer: viewerToken, place: livePlace)
        // Each viewer starts without a whole play; one asked for a photo stepped from is that photo's.
        if playLive { playLive = false }
        guard isPresentation || viewer?.window == nil,
              let motion = LivePhotos.motion(for: item, place: livePlace, session: session) else { return }
        motion.viewer = viewerToken
        motion.onWholeEnded = { playLive = false }
        live = motion
        guard glimpsesPlay else { return }
        motion.load()
        if stepped { motion.glimpse() }
    }

    /// The LIVE badge: every Live Photo moves as a step brings it, or none does. It plays nothing, a motion playing
    /// stops, and a notice says which way it went.
    private func toggleLivePhotos() {
        livePhotosStill.toggle()
        if livePhotosStill { live?.stop() } else { live?.load() }
        withAnimation(.easeOut(duration: 0.2)) { liveNotice = LiveNotice(on: !livePhotosStill) }
    }

    private var videoFinished: (@MainActor @Sendable () -> Void)? {
        guard let viewer, viewer.slideshow else { return nil }
        return { viewer.step(1) }
    }

    private func navButton(_ symbol: String, delta: Int) -> some View {
        Button { step(delta) } label: {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .frame(width: 36, height: 36)
                // The whole circle takes the click, not only the arrow.
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .adaptiveGlass(in: .circle, interactive: true)
        .opacity(0.9)
    }

    private func step(_ delta: Int) {
        if isPresentation { viewer?.step(delta); return }
        Task {
            if let next = await model.neighbor(of: item.id, delta: delta) {
                model.viewerID = next.id
                model.selection = [next.id]
            }
        }
    }

    private func neighbour(_ delta: Int) async -> AssetItem? {
        await (isPresentation ? viewer?.neighbor(of: item.id, delta: delta) : model.neighbor(of: item.id, delta: delta))
    }

    /// Videos' too: the slide to a video shows its preview frame. A Live Photo's motion comes first, where its glimpse
    /// may play: downloaded, in a player and cued, so a step's glimpse starts with the step. The motions of photos no
    /// longer beside this one go.
    private func prefetchNeighbours() async {
        var neighbours: [AssetItem] = []
        for delta in [1, -1] {
            if let next = await neighbour(delta) { neighbours.append(next) }
        }
        guard !Task.isCancelled else { return }
        if glimpsesPlay {
            for next in neighbours { LivePhotos.motion(for: next, place: livePlace, session: session)?.load() }
        }
        LivePhotos.keep(Set([item.id] + neighbours.map(\.id)), place: livePlace)
        for next in neighbours { _ = await session.pipeline.thumbnail(next.id, size: .preview) }
    }

    /// The neighbours' HDR versions, after this photo's own: they slide in as bright as they'll show, and show at once.
    /// Downloads their originals, as opening them would.
    private func prefetchNeighbourHDR() async {
        guard showHDR, HDRPhotos.displaySupportsHDR else { return }
        for delta in [1, -1] {
            guard let next = await neighbour(delta), !next.isVideo, session.pipeline.cachedHDR(next.id) == nil,
                  let asset = try? await session.client.asset(next.id), !Task.isCancelled,
                  let source = HDRPhotos.source(mimeType: asset.originalMimeType) else { continue }
            _ = await session.pipeline.hdrOriginal(next.id, maxPixelSize: HDRPhotos.screenPixelSize, keeps: true, from: source)
        }
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard !(NSApp.keyWindow?.firstResponder is NSText) else { return .ignored }
        // Photos' ⌥Space plays a Live Photo; it doesn't close the photo as Space does.
        if press.key == .space, press.modifiers.contains(.option) {
            if item.livePhotoVideoID != nil { playLive.toggle() }
            return .handled
        }
        if isPresentation {
            if press.key == .escape { viewer?.close(); return .handled }
            if press.key == .return { return .handled }
            if press.key == .space {
                if viewer?.slideshow == true { viewer?.paused.toggle() }
                return .handled
            }
        }
        switch press.key {
        case .leftArrow: step(-1)
        case .rightArrow: step(1)
        case .escape where closeOverlay(): break
        case .space where !item.isVideo, .escape, .return: model.viewerID = nil
        case .delete, .deleteForward:
            guard press.modifiers.isDisjoint(with: [.shift, .option, .control]) else { return .ignored }
            delete(command: press.modifiers.contains(.command))
        default:
            if press.characters == "z", press.modifiers.isEmpty, !item.isVideo {
                onZoom(.toggle) // Photos' Z
            } else if press.characters == "." {
                Task { await model.toggleFavorite([item.id]) }
            } else {
                return .ignored
            }
        }
        return .handled
    }
}

/// Zooming the open photo, from the toolbar's buttons, ⌘+ and ⌘−, or Z; each press is a new request.
struct PhotoZoomRequest: Equatable {
    enum Zoom: Equatable {
        case zoomIn, zoomOut, toggle
        /// The toolbar's slider: this scale, 1 being fitted.
        case to(Double)
    }
    let zoom: Zoom
    let generation: Int
}

/// The page's zoom for its open photo, for the View menu's Zoom In and Zoom Out.
struct PhotoZoomAction {
    let zoom: (PhotoZoomRequest.Zoom) -> Void
}

/// Shows the cached thumbnail instantly, then the preview, and fetches the original once the
/// user zooms in past 1×. Pinch or double-click to zoom, drag or scroll to pan. On an HDR display, HDR
/// originals are drawn in extended dynamic range over the SDR preview.
private struct ZoomableImage: View {
    @Environment(LibrarySession.self) private var session
    let item: AssetItem
    let rotation: Int
    var faces: [PeopleFace] = []
    @Binding var isZoomed: Bool
    var zoomRequest: PhotoZoomRequest?
    var onPinchClose: ((Double) -> Void)?
    /// Double-clicking the photo closes it, as in Photos; the full-screen viewer zooms instead.
    var onDoubleClick: (() -> Void)?
    /// A pinch below fitted size, and nil when it ends.
    var onPinch: ((Double?) -> Void)?
    var onScaleChange: ((Double) -> Void)?
    /// The HDR version is in, or the photo has none.
    var onDetailLoaded: (() -> Void)?
    /// A Live Photo's motion, drawn over the photo while it plays.
    var live: LivePhotoMotion?
    @AppStorage(HDRPhotos.enabledKey) private var showHDR = true

    @State private var image: CGImage?
    @State private var hdrImage: CGImage?
    @State private var hdrSource: HDRSource??
    @State private var hasOriginal = false
    @State private var scale: CGFloat = 1
    @State private var gestureScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var dragStart: CGSize?
    /// Option is held: the photo then drags out as JPEG where it is HEIC, HEIF or AVIF, as the grid's photos do.
    @State private var optionHeld = false

    var body: some View {
        GeometryReader { geo in
            let swapsAxes = abs(rotation % 180) == 90
            ZStack {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .overlay {
                            if let hdrImage { HDRImageLayer(image: hdrImage).allowsHitTesting(false) }
                        }
                        .overlay {
                            if let live { LivePhotoMotionLayer(motion: live).allowsHitTesting(false) }
                        }
                        // On the photo itself, so the boxes zoom and pan with it.
                        .overlay {
                            Group {
                                if rotation % 360 == 0, !faces.isEmpty { PhotoFaceBoxes(faces: faces, zoom: scale * gestureScale) }
                            }
                            .animation(.easeInOut(duration: 0.2), value: faces.isEmpty)
                        }
                        .macOriginalDraggable(OriginalTransfer(id: item.id, client: session.client, asJPEG: optionHeld),
                                              isEnabled: scale * gestureScale <= 1)
                } else if let hash = item.thumbhash, let placeholder = ThumbHash.image(base64: hash) {
                    Image(decorative: placeholder, scale: 1)
                        .resizable()
                        .aspectRatio(item.ratio, contentMode: .fit)
                    ProgressView().controlSize(.large)
                }
            }
            // The photo fades in over its blurred placeholder. The HDR version replaces it without a fade: after a
            // slide to the photo, a fade read as the slide fading in.
            .animation(.easeOut(duration: 0.2), value: image == nil)
            .frame(width: swapsAxes ? geo.size.height : geo.size.width, height: swapsAxes ? geo.size.width : geo.size.height)
            .rotationEffect(.degrees(Double(rotation)))
            .frame(width: geo.size.width, height: geo.size.height)
            .scaleEffect(scale * gestureScale)
            .offset(offset)
            .contentShape(Rectangle())
            .gesture(magnify)
            .simultaneousGesture(pan(in: geo.size), isEnabled: scale * gestureScale > 1)
            .onTapGesture(count: 2) { if let onDoubleClick { onDoubleClick() } else { toggleZoom() } }
        }
        .clipped()
        .background(ViewerSmartZoom(onSmartZoom: toggleZoom))
        .background(ViewerScrollPan(isEnabled: scale * gestureScale > 1) { delta in
            offset.width += delta.width
            offset.height += delta.height
        })
        .task { await load() }
        .task(id: [showHDR, hasOriginal]) { await loadDetail() }
        // A drag's file is named as it starts, from the payload made last: Option makes a new one, as JPEG.
        .onModifierKeysChanged(mask: .option) { _, keys in optionHeld = keys.contains(.option) }
        .onChange(of: scale * gestureScale) { _, value in isZoomed = value > 1 }
        .onChange(of: scale) { _, newValue in
            if newValue > 1.1 { hasOriginal = true }
        }
        .onChange(of: zoomRequest) { _, request in
            if let request { zoom(request.zoom) }
        }
        .onChange(of: scale, initial: true) { _, value in onScaleChange?(value) }
    }

    /// A two-finger double-tap and Z, and double-clicking in the full-screen viewer: in, or back to fit.
    private func toggleZoom() {
        withAnimation(.snappy) {
            if scale > 1 { scale = 1; offset = .zero } else { scale = 2.5 }
        }
    }

    /// Keeps the point in the middle of the view where it is, as pinching does. Toggling zooms as double-clicking does.
    private func zoom(_ zoom: PhotoZoomRequest.Zoom) {
        let target: CGFloat = switch zoom {
        case .zoomIn: min(8, scale * 1.5)
        case .zoomOut: max(1, scale / 1.5)
        case .toggle: scale > 1 ? 1 : 2.5
        case .to(let value): min(8, max(1, value))
        }
        if case .to = zoom {
            // The toolbar's slider: follows it as it moves, without an animation trailing behind.
            offset = target <= 1 ? .zero : CGSize(width: offset.width * target / scale, height: offset.height * target / scale)
            scale = target
            return
        }
        withAnimation(.snappy) {
            offset = target <= 1 ? .zero : CGSize(width: offset.width * target / scale, height: offset.height * target / scale)
            scale = target
        }
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                gestureScale = value.magnification
                if scale <= 1 { onPinch?(min(1, value.magnification)) }
            }
            .onEnded { value in
                if scale <= 1, value.magnification < ViewerMotionLayout.pinchCloseScale, let onPinchClose {
                    onPinchClose(value.magnification)
                    return
                }
                // A pinch that didn't close springs back to fitted size, and the backdrop with it.
                let shrunk = scale * value.magnification < 1
                withAnimation(shrunk ? .snappy : nil) {
                    scale = min(8, max(1, scale * value.magnification))
                    gestureScale = 1
                    onPinch?(nil)
                }
                if scale == 1 { withAnimation(.snappy) { offset = .zero } }
            }
    }

    private func pan(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard scale > 1 else { return }
                let start = dragStart ?? offset
                dragStart = start
                offset = CGSize(width: start.width + value.translation.width, height: start.height + value.translation.height)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func load() async {
        let pipeline = session.pipeline
        image = pipeline.cachedThumbnail(item.id, size: .preview) ?? pipeline.cachedThumbnail(item.id, size: .thumbnail)
        if let preview = await pipeline.thumbnail(item.id, size: .preview) { image = preview }
    }

    /// Caps a zoomed HDR bitmap (8 bytes per pixel) at about 230 MB.
    private static let zoomedHDRPixelSize = 6144

    /// HDR original when the setting, display and photo allow it (re-decoded larger once zoomed), or the server's HDR
    /// image while fitted (a RAW original's: zoomed, its sharper SDR original shows instead), otherwise the SDR original
    /// once zoomed. One task, restarted when either input changes, so a zoom during the HDR load doesn't download the
    /// original twice.
    private func loadDetail() async {
        var hdr: CGImage?
        if showHDR, HDRPhotos.displaySupportsHDR, !hasOriginal, let cached = session.pipeline.cachedHDR(item.id) {
            hdr = cached
        } else if showHDR, HDRPhotos.displaySupportsHDR, let source = await hdrSourceOfItem(), source == .original || !hasOriginal {
            let size = hasOriginal ? Self.zoomedHDRPixelSize : HDRPhotos.screenPixelSize
            hdr = await session.pipeline.hdrOriginal(item.id, maxPixelSize: size, keeps: !hasOriginal, from: source)
        }
        guard !Task.isCancelled else { return }
        hdrImage = hdr
        onDetailLoaded?()
        if hdr == nil, hasOriginal, let original = await session.pipeline.original(item.id, edited: true), !Task.isCancelled {
            image = original
        }
    }

    /// Immich doesn't flag HDR photos; skip formats that can't be HDR before downloading.
    private func hdrSourceOfItem() async -> HDRSource? {
        if let hdrSource { return hdrSource }
        guard let asset = try? await session.client.asset(item.id), !Task.isCancelled else { return nil }
        let source = HDRPhotos.source(mimeType: asset.originalMimeType)
        hdrSource = .some(source)
        return source
    }
}

/// Authenticated range playback (`ImmichClient.videoAsset`). Sound settings persist across assets and app launches.
struct VideoPlayerView: NSViewRepresentable {
    let client: ImmichClient
    let id: String
    var showsControls = true
    var playing = true
    var onFinished: (@MainActor @Sendable () -> Void)?
    var onProgress: (@MainActor @Sendable () -> Void)?
    var onFailed: (@MainActor @Sendable () -> Void)?
    @AppStorage("viewer.videoLoop") private var loop = false
    @AppStorage("viewer.videoSpeed") private var speed = 1.0

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = showsControls ? .floating : .none
        view.allowsPictureInPicturePlayback = showsControls
        view.showsFullScreenToggleButton = false
        view.videoGravity = .resizeAspect
        let item = AVPlayerItem(asset: client.videoAsset(id))
        let player = AVPlayer(playerItem: item)
        player.isMuted = UserDefaults.standard.bool(forKey: "viewer.videoMuted")
        player.volume = UserDefaults.standard.object(forKey: "viewer.videoVolume") as? Float ?? 1
        view.player = player
        context.coordinator.onFailed = onFailed
        context.coordinator.observe(player, item: item)
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onFinished = onFinished
        coordinator.onProgress = onProgress
        coordinator.onFailed = onFailed
        coordinator.loop = loop && showsControls
        if coordinator.playing != playing || coordinator.speed != speed {
            coordinator.playing = playing
            coordinator.speed = speed
            if playing { view.player?.playImmediately(atRate: Float(speed)) } else { view.player?.pause() }
        }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: Coordinator) {
        view.player?.pause()
        coordinator.stop()
        view.player = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor final class Coordinator {
        var onFinished: (@MainActor @Sendable () -> Void)?
        var onProgress: (@MainActor @Sendable () -> Void)?
        var onFailed: (@MainActor @Sendable () -> Void)?
        private weak var player: AVPlayer?
        private var progressToken: Any?
        private var lastTime = CMTime.zero
        var loop = false
        var playing: Bool?
        var speed = 0.0
        private var token: NSObjectProtocol?
        private var observations: [NSKeyValueObservation] = []

        func observe(_ player: AVPlayer, item: AVPlayerItem) {
            self.player = player
            progressToken = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] time in
                MainActor.assumeIsolated {
                    guard let self, time != self.lastTime else { return }
                    self.lastTime = time
                    self.onProgress?()
                }
            }
            observations = [
                item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                    if item.status == .failed {
                        Task { @MainActor [weak self] in self?.onFailed?() }
                    }
                },
                player.observe(\.volume, options: [.new]) { player, _ in UserDefaults.standard.set(player.volume, forKey: "viewer.videoVolume") },
                player.observe(\.isMuted, options: [.new]) { player, _ in UserDefaults.standard.set(player.isMuted, forKey: "viewer.videoMuted") }
            ]
            token = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self, weak player] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let onFinished = self.onFinished { onFinished() }
                    else if self.loop {
                        player?.seek(to: .zero)
                        player?.playImmediately(atRate: Float(self.speed))
                    }
                }
            }
        }

        func stop() {
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            observations = []
            if let progressToken { player?.removeTimeObserver(progressToken) }
            progressToken = nil
            player = nil
        }
    }
}

/// macOS 26 floats the video options over the player. On macOS 15 the AVPlayerView draws
/// above SwiftUI overlays, hiding them, so the options sit in a strip above the video there.
private struct ViewerVideoOptionsPlacement: ViewModifier {
    let visible: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.overlay(alignment: .topTrailing) { options.padding() }
        } else {
            content.safeAreaInset(edge: .top, spacing: 0) {
                HStack { Spacer(); options }.padding(.horizontal, 12).padding(.vertical, 4)
            }
        }
    }

    private var options: some View {
        ViewerVideoOptions()
            .opacity(visible ? 1 : 0)
            .allowsHitTesting(visible)
    }
}
