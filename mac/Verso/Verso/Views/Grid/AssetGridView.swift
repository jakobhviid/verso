import SwiftUI
import VersoCore

enum GridMetrics {
    /// Square photos (false) or the Aspect Ratio grid (true), as Photos' toggle.
    static let aspectRatioKey = "gridAspectRatio"
}

/// Resolves the grid model for a source and hosts the grid, the viewer, toolbar and inspector.
struct AssetGridContainer<Header: View>: View {
    @Environment(LibrarySession.self) private var session
    let source: GridSource
    let title: Text
    let header: Header
    /// The header scrolls away with the photos, as an album's or a person's title does, instead of staying above them.
    var headerScrolls = false
    /// Under a header that stays, what scrolls away with the photos: a search's folders under its controls.
    var scrollingHeader: AnyView?

    init(source: GridSource, title: Text, headerScrolls: Bool = false, scrollingHeader: AnyView? = nil,
         @ViewBuilder header: () -> Header) {
        self.source = source
        self.title = title
        self.headerScrolls = headerScrolls
        self.scrollingHeader = scrollingHeader
        self.header = header()
    }

    var body: some View {
        AssetGridHost(model: session.gridModel(for: source), title: title, header: header, headerScrolls: headerScrolls,
                      scrollingHeader: scrollingHeader)
            .id(source)
    }
}

extension AssetGridContainer where Header == EmptyView {
    init(source: GridSource, title: Text) {
        self.init(source: source, title: title) { EmptyView() }
    }
}

struct AssetGridHost<Header: View>: View {
    @Environment(LibrarySession.self) private var session
    @Bindable var model: AssetGridModel
    let title: Text
    let header: Header
    var headerScrolls = false
    var scrollingHeader: AnyView?

    @Environment(\.gridPageControls) private var pageControls
    @AppStorage("showInspector") private var showInspector = false
    /// Follows `showInspector`, which menu commands also change, so the panel slides in and out as Photos' Info does.
    @State private var inspectorShown = UserDefaults.standard.bool(forKey: "showInspector")
    @AppStorage(MacGridZoom.storageKey) private var gridLevel = MacGridZoom.defaultLevel
    @AppStorage(GridMetrics.aspectRatioKey) private var aspectRatio = false
    @AppStorage(TimelineRail.shownKey) private var showsDateScroller = true
    @AppStorage(GridMonthHeadings.storageKey) private var monthHeadings = false
    @AppStorage(GridNewestEnd.storageKey) private var newestEnd = GridNewestEnd.bottom
    @AppStorage(HDRPhotos.enabledKey) private var showHDR = true
    @AppStorage(TaggedPhotos.shownKey) private var showsTags = false
    @State private var pendingDelete: [String]?
    @State private var pendingRemoval: [String]?
    @State private var photoZoom: PhotoZoomRequest?
    @State private var showingFaceList = false
    @State private var photoFaces = PhotoFaces()
    @AppStorage(PhotoFaces.shownKey) private var faceNamesShown = false
    @State private var tagRequest: ExploreTagRequest?
    @State private var playLive = false
    @State private var utilities = AssetsUtilities()
    @AppStorage("library.mode") private var libraryMode = LibraryMode.all
    /// The month Months opens at, after a year card.
    @State private var overviewStart: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cellFrames = ViewerCellFrames()
    /// The open photo's zoom out of its square, back in, or slide to the next one.
    @State private var motion: ViewerMotion?
    /// The photo the viewer last moved to, or nil for the grid: one update behind `model.viewerID` when it changes.
    @State private var settledID: String?
    /// Where the page's own views lie in its space (`ViewerCellFrames.space`): the whole page, or the part below the
    /// toolbar where the page reaches under it, as the viewer does then. The photo fits there, and the motion is drawn
    /// from there, while the grid's squares are measured in the page's space.
    @State private var contentFrame: CGRect = .zero
    /// The scale a pinch left the photo at as it closed.
    @State private var pinchedScale: Double?
    /// A pinch is shrinking the photo: the grid shows through behind it.
    @State private var revealsGrid = false
    /// The open photo's zoom, for the toolbar's slider.
    @State private var photoScale = 1.0
    /// The photo's place, opened out over it from the map below it.
    @State private var expandedMap: PhotoPlace?
    @State private var slider = ViewerSlider()
    /// The open photo's neighbours, for a swipe to uncover: those of photo `id`, so a photo the viewer has just moved to
    /// never uses its predecessor's.
    @State private var neighbors: (id: String?, previous: String?, next: String?) = (nil, nil, nil)
    /// The pointer is over the page, for the open photo's side arrows.
    @State private var pointerOverViewer = false

    /// Library's Years or Months instead of the grid.
    private var overview: LibraryMode? {
        model.source == .library && libraryMode != .all ? libraryMode : nil
    }

    private var viewerItem: AssetItem? {
        model.viewerID.flatMap { id in model.item(id) ?? (session.metadata.viewerSnapshot?.id == id ? session.metadata.viewerSnapshot : nil) }
    }

    private var inspectedID: String? {
        model.viewerID ?? (model.selection.count == 1 ? model.selection.first : nil)
    }

    var body: some View {
        ZStack {
            // Nothing to see: where the page's own views lie, as the viewer does, measured in the page's space.
            Color.clear
                .allowsHitTesting(false)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ViewerCellFrames.space)) } action: { area in
                    contentFrame = area
                    cellFrames.content = area
                }
                // The page's space in the window, from the window's top left, where the grid finds its squares.
                .onGeometryChange(for: CGPoint.self) { proxy in
                    let page = proxy.frame(in: .named(ViewerCellFrames.space)), window = proxy.frame(in: .global)
                    return CGPoint(x: window.minX - page.minX, y: window.minY - page.minY)
                } action: { cellFrames.spaceInWindow = $0 }
            Group {
                if let overview {
                    LibraryOverviewView(model: model, mode: overview, startMonth: overviewStart, openYear: { year in
                        overviewStart = year.months.first
                        withAnimation(.smooth(duration: 0.35)) { libraryMode = .months }
                    }, openPhoto: { id in
                        model.selection = [id]
                        model.viewerScrollTarget = id
                        withAnimation(.smooth(duration: 0.35)) { libraryMode = .all }
                    }, opensAtBottom: model.source.opensAtNewest && newestEnd == .bottom)
                } else {
                    AssetGridView(model: model, onDelete: requestDelete, onTags: { ids, removing in
                        guard model.canMutate(ids) else { return }
                        tagRequest = ExploreTagRequest(ids: ids, removing: removing)
                    }, onRemove: requestRemoval, scrollHeader: headerScrolls ? AnyView(header) : scrollingHeader, cellFrames: cellFrames)
                }
            }
            // Switching between Years, Months and All Photos replaces the view with a transition, as in Photos.
            .id(overview ?? .all)
            .transition(.blurReplace)
            // Behind a photo flying out of it or back in, or pinched smaller, the grid shows, dimmed.
            .opacity(model.viewerID == nil || shownMotion?.isFlight == true || revealsGrid ? 1 : 0)
            .allowsHitTesting(model.viewerID == nil)
            if let motion = shownMotion, case .flight(_, _, let opening, let dim) = motion.kind {
                Color(nsColor: .windowBackgroundColor)
                    .opacity(opening ? (motion.done ? 1 : 0) : (motion.done ? 0 : dim))
                    .allowsHitTesting(false)
            }
            if let item = viewerItem {
                photoViewer(item)
                    .id("\(item.id)-\(session.metadata.imageRevision)") // Metadata
                    // While a motion runs, pictures of the photos stand in for it.
                    .opacity(shownMotion == nil ? 1 : 0)
                    .transition(shownMotion == nil ? AnyTransition.opacity : .identity)
            }
            if let motion = shownMotion { motionLayer(motion) }
            if viewerItem != nil { ViewerSlideLayer(slider: slider).allowsHitTesting(false) }
            if let place = expandedMap {
                ExpandedPhotoMap(place: place).transition(.opacity)
            }
        }
        .coordinateSpace(.named(ViewerCellFrames.space))
        // AI: the grid an agent's tools reach, the one shown last.
        .onAppear { AgentControl.shared.shown(grid: model, cellFrames: cellFrames) }
        .onDisappear { AgentControl.shared.hidden(cellFrames: cellFrames) }
        .background(ViewerPointerTracking { pointerOverViewer = $0 })
        // Without a motion (Reduce Motion, or a square off screen), the photo cross-fades. Stepping swaps it under the
        // slide without animating: nothing in SwiftUI animates while the slide's layers move.
        .animation(shownMotion == nil && !(isStepping && !reduceMotion) ? .easeOut(duration: 0.18) : nil, value: model.viewerID)
        .task(id: model.viewerID) {
            guard let id = model.viewerID else { neighbors = (nil, nil, nil); return }
            let previous = await model.neighbor(of: id, delta: -1)?.id
            let next = await model.neighbor(of: id, delta: 1)?.id
            if model.viewerID == id { neighbors = (id, previous, next) }
        }
        .onChange(of: model.viewerID) { old, new in
            revealsGrid = false
            if let old, let new { slide(from: old, to: new) }
            expandedMap = nil
            startMotion(from: old, to: new)
            // The HDR photos kept for sliding, here or in the full-screen viewer, which closes through this too.
            if new == nil { session.pipeline.releaseHDR() }
        }
        .onChange(of: showHDR) { _, shown in if !shown { session.pipeline.releaseHDR() } }
        .onAppear { settledID = model.viewerID }
        .modifier(MetadataHost(model: model)) // Metadata
        .navigationTitle(viewerItem?.date.map { Text(ImmichDate.day($0)) } ?? (headerNamesPage ? Text(verbatim: "") : title))
        .navigationSubtitle(headerNamesPage && viewerItem == nil ? "" : subtitle)
        // An open photo's title is in the middle of the toolbar, as in Photos (`photoTitle`).
        .toolbar(removing: viewerItem == nil ? nil : .title)
        // An open photo has its own Back, to the photos; the page's Back returns with them.
        .navigationBarBackButtonHidden(model.viewerID != nil)
        .toolbar(id: "assetGrid") { toolbar }
        .sheet(item: $tagRequest) { request in
            ExploreTagPicker(tags: session.exploreTags, removing: request.removing, apply: { tag in
                // The tag mark: photos tagged wear it at once; one tag off may leave others, which the server knows.
                let tagged = session.services.taggedPhotos
                do {
                    try await session.client.exploreTagAssets(request.ids, tag: tag.id, remove: request.removing)
                } catch {
                    session.handle(error)
                    session.invalidateGrids()
                    await model.reload()
                    Task { await tagged.refresh() }
                    throw error
                }
                if request.removing { Task { await tagged.refresh() } } else { tagged.add(request.ids) }
                session.invalidateGrids()
                await model.reload()
            }, carried: { [client = session.client, ids = request.ids] in try await client.exploreTagsOnAssets(ids) })
        }
        .sharingPresentation() // Sharing
        .modifier(AssetsGridUtilities(model: model, utilities: utilities))
        .gridHeader(header, shown: !headerScrolls)
        .inspector(isPresented: Binding(get: { inspectorShown }, set: { showInspector = $0 })) {
            AssetInspector(assetID: inspectedID, source: model.source)
                .inspectorColumnWidth(min: 260, ideal: 300, max: 420)
        }
        .task(id: session.macGridRevision) { await model.loadIfNeeded() }
        // Show Tags on Photos: the photos with tags, gathered once for the account, or let go as it is switched off.
        .task(id: showsTags) { await session.services.taggedPhotos.loadIfNeeded() }
        .gridViewOptionsReloader(model)
        .onChange(of: session.upload.revision) { Task { await model.reload(keepingUnchanged: true) } } // Upload
        .focusedSceneValue(\.gridModel, model)
        .focusedSceneValue(\.faceNamesAvailable, canShowFaces ? true : nil)
        .focusedSceneValue(\.photoZoom, viewerItem?.isVideo == false ? PhotoZoomAction(zoom: zoomPhoto) : nil)
        // The open photo's faces, while its face names are shown.
        .task(id: canShowFaces && faceNamesShown ? viewerItem?.id : nil) {
            if canShowFaces && faceNamesShown, let id = viewerItem?.id { await photoFaces.load(id, session: session) }
        }
        .modifier(PhotoFacesSheets(faces: photoFaces, assetID: canShowFaces ? viewerItem?.id : nil, showingList: $showingFaceList))
        .focusedSceneValue(\.libraryMode, model.source == .library ? $libraryMode.animation(.smooth(duration: 0.35)) : nil)
        .selectAllTarget(model, enabled: overview == nil)
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button(model.source == .trash || model.source == .locked ? tr("Delete Permanently", comment: "The button in the question before deleting photos for good (from Recently Deleted or the Locked Folder).") : tr("Delete", comment: "A button or menu item that deletes the item it belongs to, after any question the app asks first."), role: .destructive) {
                let ids = pendingDelete ?? []
                Task { await model.delete(ids, permanently: deletesPermanently) }
            }
        } message: {
            Text(deletesPermanently
                 ? tr("This can't be undone.", comment: "Under the question before deleting photos for good.")
                 : tr("Items are moved to Recently Deleted.", comment: "Under the question before deleting photos. Recently Deleted is the name of a page, Immich's Trash."))
        }
        // Photos undoes a removal with ⌘Z; without undo, ⌫ asks first. An alert, not a destructive confirmation, so
        // Return accepts, as in Photos, and ⌫ then Return works without the pointer.
        .alert(removalTitle, isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
            Button(model.source.linkID != nil ? tr("Remove from Link", comment: "The button in the question before taking photos out of a shared link.") : model.source.memoryID != nil ? tr("Remove from Memory", comment: "The button in the question before taking photos out of one of Immich's memories.") : tr("Remove from Album", comment: "The button in the question before taking photos out of an album; also a menu item.")) {
                let ids = pendingRemoval ?? []
                if model.source.linkID != nil {
                    Task { await model.removeFromLink(ids) }
                    return
                }
                if model.source.memoryID != nil {
                    Task { await model.removeFromMemory(ids) }
                    return
                }
                guard let id = model.source.albumID else { return }
                session.albumActions.perform(session: session, albumID: id) { try await model.removeFromAlbum(ids) }
            }
            .keyboardShortcut(.defaultAction)
            Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything."), role: .cancel) {}
        } message: {
            Text(tr("The photos remain in your library.", comment: "Under the question before taking photos out of an album, a link or a memory."))
        }
        .alert(tr("Something Went Wrong", comment: "The title of a message when an action failed and its reason shows under it."), isPresented: Binding(get: { model.lastError != nil }, set: { if !$0 { model.lastError = nil } })) {
            Button(tr("OK", comment: "A button that closes a message once it is read.")) {}
        } message: {
            Text(model.lastError ?? "")
        }
        .modifier(LockedFolderQuestionAlert(model: model, fullScreen: false))
        .onChange(of: model.viewerID) { _, id in
            playLive = false
            if id == nil { showInspector = false }
        }
        .onDisappear { showInspector = false }
        .onChange(of: showInspector) { _, shown in
            guard inspectorShown != shown else { return }
            withAnimation(.smooth(duration: 0.3)) { inspectorShown = shown }
        }
        .modifier(ViewerIntegration(model: model))
    }

    /// The page's header shows its name while it is in view, so the toolbar leaves it out until it scrolls away.
    private var headerNamesPage: Bool { headerScrolls && model.headerInView && model.viewerID == nil && overview == nil }

    private var subtitle: String {
        if let item = viewerItem { return item.date.map(ImmichDate.time) ?? "" }
        let count = model.totalCount
        guard model.state == .loaded, count > 0 else { return "" }
        if model.checkingLocations, model.selection.isEmpty { return tr("Looking for items without a location…", comment: "At the top of the Assign Location page while it looks through the library.") }
        if !model.selection.isEmpty { return tr("{selected} of {count} selected", ["selected": model.selection.count.formatted(), "count": count.formatted()], comment: "At the top of a photo grid while photos are selected. {selected} is how many are selected, {count} how many there are.") }
        // Without Month Headings the grid's top left says the days in view.
        guard monthHeadings else { return tr(one: "{count} item", other: "{count} items", count: count, comment: "At the top of a photo grid: how many photos and videos it has.") }
        return model.visibleMonths ?? tr(one: "{count} item", other: "{count} items", count: count, comment: "At the top of a photo grid: how many photos and videos it has.")
    }

    /// Locked items skip Recently Deleted, as in Immich.
    private var deletesPermanently: Bool {
        model.source == .trash || model.source == .locked || !session.features.trash
    }

    private var deleteTitle: String {
        let n = pendingDelete?.count ?? 0
        return model.source == .trash || model.source == .locked
            ? tr(one: "Permanently delete {count} item?", other: "Permanently delete {count} items?", count: n, comment: "The question before deleting photos for good, from Recently Deleted or the Locked Folder.")
            : tr(one: "Delete {count} item?", other: "Delete {count} items?", count: n, comment: "The question before deleting photos, which go to Recently Deleted.")
    }

    private func requestDelete(_ ids: [String]) {
        guard model.canDelete(ids) else { return }
        pendingDelete = ids
    }

    /// From one photo to another, in the update before `startMotion` has run.
    private var isStepping: Bool {
        settledID != nil && model.viewerID != nil && settledID != model.viewerID
    }

    /// The motion running, or the one about to start: for the update in which `model.viewerID` changes, before
    /// `startMotion` runs, so the first frame already shows its start.
    private var shownMotion: ViewerMotion? {
        motion ?? (model.viewerID != settledID ? makeMotion(from: settledID, to: model.viewerID, generation: 0) : nil)
    }

    private func makeMotion(from old: String?, to new: String?, generation: Int) -> ViewerMotion? {
        guard !reduceMotion, old != new else { return nil }
        let bounds = contentFrame
        switch (old, new) {
        case (nil, let id?):
            guard let flight = flight(of: id, in: bounds) else { return nil }
            return ViewerMotion(id: id, kind: .flight(from: flight.square, to: flight.fit, opening: true, dim: 0),
                                generation: generation)
        case (let id?, nil):
            guard let flight = flight(of: id, in: bounds) else { return nil }
            let from = pinchedScale.map { ViewerMotionLayout.scaled(flight.fit, by: $0) } ?? flight.fit
            let dim = pinchedScale.map(ViewerMotionLayout.backdrop(forPinch:)) ?? 1
            return ViewerMotion(id: id, kind: .flight(from: from, to: flight.square, opening: false, dim: dim), generation: generation)
        default:
            return nil
        }
    }

    /// A photo's grid square, as the grid shows it (cropped, or whole in Aspect Ratio), and its place in the viewer.
    private func flight(of id: String, in bounds: CGRect) -> (square: CGRect, fit: CGRect)? {
        guard let cell = cellFrames.frame(of: id), ViewerMotionLayout.isShown(cell, in: bounds),
              let item = model.item(id), cachedImage(id) != nil else { return nil }
        let square = aspectRatio ? ViewerMotionLayout.fitted(item.ratio, in: cell) : cell
        return (square, ViewerMotionLayout.fitted(item.ratio, in: bounds))
    }

    private func startMotion(from old: String?, to new: String?) {
        let generation = (motion?.generation ?? 0) + 1
        let next = makeMotion(from: old, to: new, generation: generation)
        // A photo closing into a square off screen fades instead; the grid scrolls to the selected photo as it shows
        // again: the one that closed, unless a face below a photo chose another (`showSelected`). The grid follows the
        // open photo behind it, so its square is in view as it closes.
        if let old, new == nil, next == nil {
            model.viewerScrollTarget = model.selection.count == 1 ? model.selection.first : old
        }
        settledID = new
        pinchedScale = nil
        motion = next
        guard let next else { return }
        // After the start has been drawn, so there's something to move from.
        Task { @MainActor in
            guard motion?.generation == generation else { return }
            withAnimation(.smooth(duration: next.isFlight ? 0.35 : 0.3)) {
                motion?.done = true
            } completion: {
                if motion?.generation == generation { motion = nil }
            }
        }
    }

    private func cachedImage(_ id: String) -> CGImage? {
        session.pipeline.cachedThumbnail(id, size: .preview) ?? session.pipeline.cachedThumbnail(id, size: .thumbnail)
    }

    /// A photo to slide as the viewer shows it: its HDR version while that's in memory, otherwise its preview.
    private func slidePicture(_ id: String) -> CGImage? {
        (showHDR ? session.pipeline.cachedHDR(id) : nil) ?? cachedImage(id)
    }

    private func photoViewer(_ item: AssetItem) -> AssetViewer {
        var viewer = AssetViewer(model: model, item: item, playLive: $playLive, onDelete: requestDelete,
                                 onTags: requestTags, onRemove: requestRemoval, zoomRequest: photoZoom, onZoom: zoomPhoto,
                                 faces: faceNamesShown ? photoFaces.boxes(for: item.id) : [])
        viewer.onPinchClose = pinchClose
        viewer.onPinchChange = { revealsGrid = $0 }
        viewer.onScaleChange = { photoScale = $0 }
        viewer.onExpandMap = expandMap
        viewer.closeOverlay = closeExpandedMap
        viewer.showsSideArrows = pointerOverViewer
        if !reduceMotion {
            viewer.onSwipeDrag = swipeDrag
            viewer.onSwipeEnd = swipeEnd
        }
        return viewer
    }

    private func requestTags(_ ids: [String], removing: Bool) {
        guard model.canMutate(ids) else { return }
        tagRequest = ExploreTagRequest(ids: ids, removing: removing)
    }

    private func pinchClose(_ scale: Double) {
        pinchedScale = scale
        model.viewerID = nil
    }

    private func expandMap(_ place: PhotoPlace) {
        withAnimation(.easeOut(duration: 0.2)) { expandedMap = place }
    }

    /// Esc and Back close the opened-out map before the photo.
    private func closeExpandedMap() -> Bool {
        guard expandedMap != nil else { return false }
        withAnimation(.easeOut(duration: 0.2)) { expandedMap = nil }
        return true
    }

    /// The flying copy of the photo.
    @ViewBuilder private func motionLayer(_ motion: ViewerMotion) -> some View {
        switch motion.kind {
        case .flight(let from, let to, _, _):
            if let image = cachedImage(motion.id) {
                let rect = motion.done ? to : from
                // Filling the rect, so a square crop opens out to the whole photo. The rect is in the page's space, and
                // this layer lies where the page's views do (`contentFrame`).
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: rect.width, height: rect.height)
                    .clipped()
                    .position(x: rect.midX - contentFrame.minX, y: rect.midY - contentFrame.minY)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Stepping slides pictures of the two photos in Core Animation (`ViewerSlider`), while the photo underneath is
    /// swapped without animating; a Live Photo's motion slides over its picture, so its glimpse shows as the step brings
    /// it.
    private func slide(from old: String, to new: String) {
        guard !reduceMotion, expandedMap == nil, let a = model.order(of: old), let b = model.order(of: new),
              let outgoing = slidePicture(old), let incoming = slidePicture(new) else { return }
        slider.slide(from: outgoing, outgoingMotion: liveMotion(old, making: false)?.slideLayer,
                     to: incoming, incomingMotion: liveMotion(new, making: true)?.slideLayer,
                     direction: ViewerMotionLayout.direction(from: a, to: b), toID: new)
    }

    /// A photo's Live Photo motion in the window's viewer (`LivePhotos`): the one made ahead, or, where `making` and
    /// glimpses play, a new one, which the viewer then takes.
    private func liveMotion(_ id: String?, making: Bool) -> LivePhotoMotion? {
        guard let id else { return nil }
        let place = LivePhotos.place(model, presentation: false)
        guard making, LivePhotos.glimpsesPlay(reduceMotion: reduceMotion), let item = model.item(id) else {
            return LivePhotos.existingMotion(of: id, place: place)
        }
        return LivePhotos.motion(for: item, place: place, session: session)
    }

    /// The open photo's neighbours, once looked up for it.
    private var openNeighbors: (previous: String?, next: String?)? {
        guard let id = model.viewerID, neighbors.id == id else { return nil }
        return (neighbors.previous, neighbors.next)
    }

    /// A swipe's neighbour on the side of `delta`, as the slide's layers show it.
    private func slideNeighbour(_ delta: Int) -> ViewerSlideNeighbour {
        guard let openNeighbors else { return .pending }
        guard let id = delta > 0 ? openNeighbors.next : openNeighbors.previous else { return .end }
        return slidePicture(id).map { .picture($0, motion: liveMotion(id, making: true)?.slideLayer) } ?? .pending
    }

    /// The photos follow a trackpad swipe: the open one, and the neighbour it uncovers, whose Live Photo moves once it
    /// is 65% across, as the iPhone's does.
    private func swipeDrag(_ width: CGFloat) {
        guard let id = model.viewerID, let current = slidePicture(id) else { return }
        let across = slider.drag(width, current: current, currentMotion: liveMotion(id, making: false)?.slideLayer,
                                 previous: slideNeighbour(-1), next: slideNeighbour(1))
        guard across >= ViewerSlider.glimpseAcross, LivePhotos.glimpsesPlay(reduceMotion: reduceMotion),
              let incoming = width > 0 ? openNeighbors?.previous : openNeighbors?.next else { return }
        liveMotion(incoming, making: true)?.glimpse()
    }

    /// The swipe ended: far enough, it moves to that photo, finishing the step on the layers when its picture was
    /// showing and at once when it wasn't; otherwise back. Before the open photo's neighbours are known, it looks the
    /// neighbour up, as the keys do. A neighbour whose Live Photo began moving stops unless the swipe goes to it.
    private func swipeEnd(_ direction: Int?) {
        for (side, neighbour) in [(-1, openNeighbors?.previous), (1, openNeighbors?.next)] where side != direction {
            liveMotion(neighbour, making: false)?.withdrawGlimpse()
        }
        guard let id = model.viewerID, let direction else {
            slider.endDrag(direction: nil, toID: nil)
            return
        }
        if let openNeighbors {
            step(to: direction > 0 ? openNeighbors.next : openNeighbors.previous, direction: direction)
        } else {
            Task {
                let target = await model.neighbor(of: id, delta: direction)?.id
                step(to: model.viewerID == id ? target : nil, direction: direction)
            }
        }
    }

    private func step(to target: String?, direction: Int) {
        guard let target else {
            slider.endDrag(direction: nil, toID: nil)
            return
        }
        slider.endDrag(direction: direction, toID: target)
        model.viewerID = target
        model.selection = [target]
    }

    /// Face names and Manage Faces, for an open photo, as Photos has them.
    private var canShowFaces: Bool {
        viewerItem?.isVideo == false && session.features.facialRecognition && photoFaces.supported
    }

    private var removalTitle: String {
        model.source.linkID != nil
            ? tr(one: "Remove {count} item from the link?", other: "Remove {count} items from the link?", count: pendingRemoval?.count ?? 0, comment: "The question before taking photos out of a shared link.")
            : model.source.memoryID != nil
            ? tr(one: "Remove {count} item from the memory?", other: "Remove {count} items from the memory?", count: pendingRemoval?.count ?? 0, comment: "The question before taking photos out of one of Immich's memories.")
            : tr(one: "Remove {count} item from the album?", other: "Remove {count} items from the album?", count: pendingRemoval?.count ?? 0, comment: "The question before taking photos out of an album.")
    }

    private func requestRemoval(_ ids: [String]) {
        if model.source.linkID != nil || model.source.memoryID != nil {
            // The links listed and the memories are the account's own, which it may change.
            pendingRemoval = ids
            return
        }
        guard let id = model.source.albumID, session.albumActions.details[id]?.canEdit(session.user?.id) == true else { return }
        pendingRemoval = ids
    }

    /// Photos' toggle between square photos and whole photos in their own shape.
    private var aspectRatioButton: some View {
        Button { aspectRatio.toggle() } label: {
            Label(aspectRatio ? tr("Show Square Photos", comment: "A toolbar button and its tooltip: shows the grid's photos as squares, cropped.") : tr("Show Aspect Ratio", comment: "A toolbar button and its tooltip: shows the grid's photos whole, in their own shapes."), systemImage: "rectangle.arrowtriangle.2.inward")
        }
        .help(aspectRatio ? tr("Show Square Photos", comment: "A toolbar button and its tooltip: shows the grid's photos as squares, cropped.") : tr("Show Aspect Ratio", comment: "A toolbar button and its tooltip: shows the grid's photos whole, in their own shapes."))
    }

    private func photoTitle(_ item: AssetItem) -> some CustomizableToolbarContent {
        ToolbarItem(id: "photoTitle", placement: .principal) {
            VStack(spacing: 1) {
                Text(item.date.map(ImmichDate.day) ?? "").font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            // A steady width, so the toolbar doesn't lay itself out again for every date.
            .frame(width: 280)
        }
        .customizationBehavior(.disabled)
    }

    private var photoZoomSlider: some CustomizableToolbarContent {
        ToolbarItem(id: "photoZoom", placement: .navigation) {
            PhotoZoomSlider(scale: photoScale) { zoomPhoto(.to($0)) }
                .disabled(viewerItem?.isVideo != false)
        }
    }

    private func zoomPhoto(_ zoom: PhotoZoomRequest.Zoom) {
        photoZoom = PhotoZoomRequest(zoom: zoom, generation: (photoZoom?.generation ?? 0) + 1)
    }

    /// One level a press (`MacGridZoom`), through the levels the grid offers, none past either end.
    private func zoomStep(_ step: Int) -> GridLevel? {
        MacGridZoom.step(from: gridLevel, by: step, in: model.zoomLevels)
    }

    private var zoomOutButton: some View {
        Button { MacGridZoom.stepKept(by: 1, in: model.zoomLevels) } label: { Label(tr("Zoom Out", comment: "In a photo grid's toolbar: shows smaller photos, more of them."), systemImage: "minus") }
    }

    private var zoomInButton: some View {
        Button { MacGridZoom.stepKept(by: -1, in: model.zoomLevels) } label: { Label(tr("Zoom In", comment: "In a photo grid's toolbar: shows larger photos, fewer of them."), systemImage: "plus") }
    }

    /// Grouped as Photos groups its toolbar: the grid's size, then its shape and what it shows, then what to do with
    /// the selection. Customize Toolbar… rearranges it; Delete is there to add, and otherwise ⌘⌫ and the context menu.
    /// Every toolbar in the window must be customizable, or none of it is.
    @ToolbarContentBuilder
    private var toolbar: some CustomizableToolbarContent {
        let ids = model.viewerID.map { [$0] } ?? Array(model.selection)
        let items = ids.compactMap(model.item)
        // Years and Months show the library, not photos to act on. Their items stay, disabled, rather than come and
        // go: the toolbar keeps its layout, and the Years, Months and All Photos control stays under the pointer.
        let grid = overview == nil

        if model.viewerID != nil {
            if let item = viewerItem {
                // Plain text in the middle, as Photos' title is, not in a capsule.
                if #available(macOS 26, *) {
                    photoTitle(item).sharedBackgroundVisibility(.hidden)
                } else {
                    photoTitle(item)
                }
            }
            ToolbarItem(id: "back", placement: .navigation) {
                Button { if !closeExpandedMap() { model.viewerID = nil } } label: { Label(tr("Back", comment: "A button that goes back to the previous page."), systemImage: "chevron.backward") }
                    .help(expandedMap == nil ? tr("Back to grid", comment: "The tooltip of the Back button while a photo is open from a grid.") : tr("Back to photo", comment: "The tooltip of the Back button while the photo's map is open over it."))
            }
            // Over the opened-out map, the photo's zoom and faces would act on the photo hidden under it.
            // The photo's items stay from one photo to the next, dimmed where they don't apply (a video has no zoom
            // or faces, most photos aren't Live), so stepping doesn't change the toolbar's layout. Over the opened-out
            // map they go: they would act on the photo hidden under it.
            if expandedMap == nil {
                // Photos' zoom slider, beside Back; it draws its own capsule, apart from Back's.
                if #available(macOS 26, *) {
                    photoZoomSlider.sharedBackgroundVisibility(.hidden)
                } else {
                    photoZoomSlider
                }
                if session.features.facialRecognition && photoFaces.supported {
                    if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
                    PeopleFaceToolbarItems(showingList: $showingFaceList, isEnabled: canShowFaces)
                }
                ToolbarItem(id: "live") {
                    Toggle(isOn: $playLive) { Label(tr("Live", comment: "In a photo grid's toolbar while a Live Photo is open: plays the Live Photo's motion. Keep it short."), systemImage: "livephoto") }
                        .help(tr("Play Live Photo", comment: "The tooltip of the Live button in the viewer."))
                        .disabled(viewerItem?.livePhotoVideoID == nil)
                }
            }
        } else {
            // Two buttons rather than a ControlGroup, which share a capsule all the same: a ControlGroup came up empty
            // on some pages, and on macOS 15 it was part of an endless toolbar layout loop on pushed pages. On every
            // page the first items on the right, in a box of their own
            // (DESIGN.md, "The toolbar's places"); the page's mode in the middle.
            if model.source == .library {
                // The Library's zoom sits left of Years, Months and All Photos, as Photos has it.
                ToolbarItem(id: "libraryZoomOut", placement: .principal) { zoomOutButton.disabled(!grid || zoomStep(1) == nil) }
                ToolbarItem(id: "libraryZoomIn", placement: .principal) { zoomInButton.disabled(!grid || zoomStep(-1) == nil) }
                ToolbarItem(id: "libraryMode", placement: .principal) {
                    ToolbarModePicker(selection: $libraryMode.animation(.smooth(duration: 0.35)), options: LibraryMode.allCases) { $0.title }
                }
            } else {
                ToolbarItem(id: "zoomOut") { zoomOutButton.disabled(!grid || zoomStep(1) == nil) }
                ToolbarItem(id: "zoomIn") { zoomInButton.disabled(!grid || zoomStep(-1) == nil) }
            }
            if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
            if let pageControls {
                ToolbarItem(id: "pageControls") { pageControls.view }
                if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
            }
            if model.source == .geolocation {
                // The page's main action, right after the zoom, in a box of its own.
                ToolbarItem(id: "assignLocationPage") { assignLocationButton(ids).disabled(!grid) }
                    .customizationBehavior(.disabled)
                if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
            }
            ToolbarItem(id: "aspectRatio") { aspectRatioButton.disabled(!grid) }
            if model.showsSectionHeaders {
                // The date scroller beside the grid: a calendar with a timeline at its trailing edge.
                ToolbarItem(id: "dateScroller") {
                    Toggle(isOn: $showsDateScroller) { Label(tr("Date Scroller", comment: "A switch that shows the strip of years beside a photo grid, to scroll by date; also its accessibility label."), systemImage: "calendar.day.timeline.trailing") }
                        .help(showsDateScroller ? tr("Hide Date Scroller", comment: "The tooltip of the Date Scroller switch while it is on.") : tr("Show Date Scroller", comment: "The tooltip of the Date Scroller switch while it is off; also a menu item in the View menu."))
                        .disabled(!grid)
                }
            }
            if let page = model.source.gridPage {
                ToolbarItem(id: "viewOptions") {
                    GridViewOptions(page: page)
                        .menuIndicator(.hidden)
                        .disabled(!grid)
                }
            }
            if AssetsUtilitiesMenu.hasItems(for: model.source) {
                ToolbarItem(id: "utilities") { AssetsUtilitiesMenu(model: model, utilities: utilities).disabled(!grid) }
            }
        }
        if #available(macOS 26, *) { ToolbarSpacer(.fixed) }

        ToolbarItem(id: "info") {
            Button { showInspector.toggle() } label: { Label(tr("Info", comment: "In a photo grid's toolbar: shows the selected photo's details. Keep it short."), systemImage: "info.circle") }
                .help(tr("Show Info (⌘I)", comment: "The tooltip of the Info button in a photo grid's toolbar."))
        }
        if model.source != .locked {
            // The selection's: dimmed with nothing selected, as in Photos. Sharing an album is in its Album menu.
            ToolbarItem(id: "share") { // Sharing
                SharingMenu(assetIDs: ids, allowPublicLinks: model.canMutate(ids))
                    .menuIndicator(.hidden)
                    .disabled(!grid)
            }
        }
        if model.source == .trash {
            ToolbarItem(id: "restore") {
                Button { Task { await model.restore(ids) } } label: { Label(tr("Restore", comment: "A button or menu item that brings photos back from Recently Deleted."), systemImage: "arrow.uturn.backward") }
                    .disabled(!model.canDelete(ids))
                    .help(tr("Restore", comment: "A button or menu item that brings photos back from Recently Deleted."))
            }
        } else if !model.source.isPartner {
            ToolbarItem(id: "favorite") {
                let allFavorite = !items.isEmpty && items.allSatisfy(\.isFavorite)
                Button { Task { await model.toggleFavorite(ids) } } label: {
                    Label(tr("Favorite", context: "verb", comment: "In a photo grid's toolbar: marks the selected photos as favorites, or unmarks them."), systemImage: allFavorite ? "heart.fill" : "heart")
                }
                .disabled(!grid || !model.canMutate(ids))
                .help(allFavorite ? tr("Unfavorite", comment: "The tooltip of the heart button when the selected photos are favorites: unmarks them.") : tr("Favorite", context: "verb", comment: "In a photo grid's toolbar: marks the selected photos as favorites, or unmarks them."))
            }
            ToolbarItem(id: "rotate") { rotateButton(ids).disabled(!grid) }
        }
        if model.source != .geolocation, AssetsUtilitiesMenu.supportsLocation(model.source) {
            ToolbarItem(id: "assignLocation", showsByDefault: false) { assignLocationButton(ids).disabled(!grid) }
        }
        ToolbarItem(id: "download") {
            Button {
                Exporter.exportOriginals(ids, session: session)
            } label: {
                Label(tr("Download", comment: "A button or menu item that downloads the original files of what is chosen to this device."), systemImage: "arrow.down.to.line")
            }
            .disabled(!grid || ids.isEmpty)
            .help(tr("Export Unmodified Original…", comment: "A menu item or tooltip: saves the selected photos' original files in a folder chosen on the Mac."))
        }
        if !model.source.isPartner {
            // Recently Deleted keeps its button: there it deletes for good.
            ToolbarItem(id: model.source == .trash ? "deletePermanently" : "delete", showsByDefault: model.source == .trash) {
                Button { requestDelete(ids) } label: { Label(tr("Delete", comment: "A button or menu item that deletes the item it belongs to, after any question the app asks first."), systemImage: "trash") }
                    .disabled(!grid || !model.canDelete(ids))
                    .help(tr("Delete", comment: "A button or menu item that deletes the item it belongs to, after any question the app asks first."))
            }
        }
        SearchToolbarItem()
    }

    /// Assign Location… for the selection, as in the Image menu and the More menu.
    /// A toolbar button is named with a plain verb, as the Mac's are; the ellipsis that says a sheet asks for more is
    /// the menu item's and the help's (DESIGN.md, "Type and words").
    private func assignLocationButton(_ ids: [String]) -> some View {
        Button { session.metadata.present(.location, ids: ids.sorted()) } label: {
            Label(tr("Assign Location", comment: "In a photo grid's toolbar: gives the selected photos a place on the map."), systemImage: "mappin.and.ellipse")
        }
        .disabled(ids.isEmpty || !model.canMutate(ids))
        .help(tr("Assign a location to the photos selected…", comment: "The tooltip of the Assign Location button in a photo grid's toolbar."))
    }

    /// Photos' Rotate: to the left, or to the right with Option.
    private func rotateButton(_ ids: [String]) -> some View {
        let id = ids.count == 1 ? ids.first : nil
        let canRotate = id.map { session.metadata.imageEligibility[$0] == true } == true
            && !session.metadata.unavailableEdits && session.version?.supportsMetadataEdits == true && model.canMutate(ids)
        return Button {
            guard let id else { return }
            let clockwise = NSEvent.modifierFlags.contains(.option)
            Task { await session.metadata.rotate(id, clockwise: clockwise, session: session) }
        } label: {
            Label(tr("Rotate", comment: "In a photo grid's toolbar: turns the selected photos a quarter to the left."), systemImage: "rotate.left")
        }
        .disabled(!canRotate)
        .help(tr("Rotate left, or right with Option", comment: "The tooltip of the Rotate button in a photo grid's toolbar. Option is the Mac's key."))
    }
}

struct AssetGridView: View {
    @Environment(LibrarySession.self) private var session
    @Bindable var model: AssetGridModel
    let onDelete: ([String]) -> Void
    let onTags: ([String], Bool) -> Void
    /// ⌫ in an album: takes the photos out of it.
    var onRemove: ([String]) -> Void = { _ in }
    /// Above the photos, scrolling with them.
    var scrollHeader: AnyView?
    /// A quieter message for a page whose header already holds what there is, such as a folder of subfolders.
    @Environment(\.gridEmptyNote) private var emptyNote
    @Environment(\.gridEmptyAddPhotos) private var emptyAddPhotos
    /// Where the squares are, for an open photo to fly out of and back into.
    var cellFrames: ViewerCellFrames?

    @AppStorage(MacGridZoom.storageKey) private var gridLevel = MacGridZoom.defaultLevel
    /// Whole photos in their own shape, rather than cropped to squares, as Photos' Aspect Ratio grid.
    @AppStorage(GridMetrics.aspectRatioKey) private var aspectRatio = false
    @State private var emptyHeaderHeight: CGFloat = 0
    @AppStorage(TimelineRail.shownKey) private var showsDateScroller = true
    @AppStorage(TaggedPhotos.shownKey) private var showsTags = false
    @AppStorage(GridMonthHeadings.storageKey) private var monthHeadings = false
    @AppStorage(GridNewestEnd.storageKey) private var newestEnd = GridNewestEnd.bottom
    @State private var railPosition = TimelineRailPosition()
    @State private var gridScroller = PhotoGridScroller()
    /// The bars over the grid.
    @State private var gridInsets = EdgeInsets()

    var body: some View {
        Group {
            // Months a filter emptied still count as empty (Assign Location).
            if model.sections.allSatisfy({ model.shownCount($0) == 0 }) {
                if let scrollHeader {
                    // The header stays at the top and scrolls when it is taller than the window (a folder with many
                    // subfolders); the message fills the space left below it.
                    ScrollView {
                        VStack(spacing: 0) {
                            scrollHeader
                                .onScrollVisibilityChange(threshold: 0.25) { model.headerInView = $0 }
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { emptyHeaderHeight = $0 }
                            emptyContent.containerRelativeFrame(.vertical) { height, _ in max(160, height - emptyHeaderHeight) }
                        }
                    }
                } else {
                    emptyContent
                }
            } else {
                grid
            }
        }
    }

    /// Loading, a failure or why there are no photos, filling the space it is given.
    private var emptyContent: some View {
        Group {
                switch model.state {
                case .idle, .loading:
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        if model.searchResultsLoaded > 0 {
                            Text(tr(one: "Loaded {count} search result", other: "Loaded {count} search results", count: model.searchResultsLoaded, comment: "Under a search's results while more load."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let message):
                    ContentUnavailableView {
                        Label(tr("Couldn't Load Photos", comment: "Shown in a photo grid when its photos could not be loaded from the server."), systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button(tr("Try Again", comment: "A button that tries a failed action again.")) { Task { await model.reload() } }
                    }
                case .loaded where model.checkingLocations:
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        Text(tr("Looking for items without a location…", comment: "At the top of the Assign Location page while it looks through the library.")).font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                case .loaded where model.uncheckedLocationMonths > 0:
                    // Months that failed weren't checked, so this can't say every item has a location.
                    ContentUnavailableView {
                        Label(tr("Couldn't Check Every Month", comment: "On the Assign Location page when some months could not be read from the server."), systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(tr(one: "{count} month couldn't be loaded, so items without a location may be missing.", other: "{count} months couldn't be loaded, so items without a location may be missing.", count: model.uncheckedLocationMonths, comment: "On the Assign Location page when some months could not be read from the server."))
                    } actions: {
                        Button(tr("Try Again", comment: "A button that tries a failed action again.")) { model.retryLocationCheck() }
                    }
                case .loaded:
                    if let page = model.source.gridPage, model.arrangement?.hidesLocated == true {
                        ContentUnavailableView {
                            Label(tr("All Items Have a Location", comment: "On the Assign Location page when every photo has a place."), systemImage: "mappin.circle")
                        } description: {
                            Text(tr("Every photo and video you own has GPS coordinates, so it shows on the map.", comment: "Under All Items Have a Location."))
                        } actions: {
                            Button(tr("Show All Items", comment: "A button that clears the view options that hide some photos of a grid.")) { page.showAllItems() }
                        }
                    } else if let page = model.source.gridPage, model.arrangement?.isFiltered == true {
                        ContentUnavailableView {
                            Label(tr("No Matching Photos", comment: "Shown in a photo grid with no photos, because its view options hide them all."), systemImage: "line.3.horizontal.decrease.circle")
                        } description: {
                            Text(tr("No photos match the selected view options.", comment: "Under No Matching Photos. View options are the choices in the View Options menu."))
                        } actions: {
                            Button(tr("Show All Items", comment: "A button that clears the view options that hide some photos of a grid.")) { page.showAllItems() }
                        }
                    } else {
                        emptyState
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var emptyState: some View {
        if let note = emptyNote {
            Text(note).foregroundStyle(.secondary).padding()
        } else if let emptyAddPhotos, model.source.removesInsteadOfDeleting {
            ContentUnavailableView {
                Label(tr("No Photos", comment: "Shown in a photo grid with no photos."), systemImage: "photo.on.rectangle")
            } description: {
                Text(model.source.linkID != nil ? tr("This link shares no photos yet.", comment: "Shown in a photo grid with no photos, a shared link's.") : tr("This album has no photos yet.", comment: "Shown in a photo grid with no photos, an album's."))
            } actions: {
                Button(tr("Add Photos…", comment: "A button or menu item that opens a picker to add photos from the library to the album or link."), action: emptyAddPhotos.perform)
            }
        } else {
            defaultEmptyState
        }
    }

    private var defaultEmptyState: some View {
        let (title, symbol): (String, String) = switch model.source {
        case .favorites: (tr("No Favorites", comment: "Shown in a photo grid with no photos: the Favorites page."), "heart")
        case .videos: (tr("No Videos", comment: "Shown in a photo grid with no photos: the Videos page."), "video")
        case .archive: (tr("Archive Is Empty", comment: "Shown in a photo grid with no photos: the Archive page."), "archivebox")
        case .trash: (tr("No Recently Deleted Items", comment: "Shown in a photo grid with no photos: the Recently Deleted page."), "trash")
        case .locked: (tr("Locked Folder Is Empty", comment: "Shown in a photo grid with no photos: the Locked Folder."), "lock")
        case .search, .filteredSearch: (tr("No Results", comment: "Shown in a photo grid with no photos: a search that found nothing."), "magnifyingglass")
        case .partner: (tr("No Partner Photos", comment: "Shown in a photo grid with no photos: a partner's shared library."), "person.2")
        case .largeFiles: (tr("No Large Files", comment: "Shown in a photo grid with no photos: the Large Files page."), "externaldrive")
        case .geolocation: (tr("No Photos to Locate", comment: "Shown in a photo grid with no photos: the Assign Location page."), "mappin.and.ellipse")
        case .explore(.folder): (tr("No Photos", comment: "Shown in a photo grid with no photos."), "folder")
        case .explore: (tr("No Photos to Explore", comment: "Shown in a photo grid with no photos: an Explore page."), "globe")
        default: (tr("No Photos", comment: "Shown in a photo grid with no photos."), "photo.on.rectangle")
        }
        return ContentUnavailableView(title, systemImage: symbol)
    }

    private var thumbnailRequestSize: ImmichClient.ThumbnailSize {
        // The thumbnail (250 pixels) up to tiles of 160 points, the preview past them.
        gridScroller.pitch * 2 > 320 ? .preview : .thumbnail
    }

    /// The photos in AppKit's collection view (`PhotoGridCollection`), which knows every tile's place: the date
    /// scroller, the arrow keys and Back from the viewer land exactly, and it follows the viewer's photo behind it.
    private var grid: some View {
        PhotoGridCollection(
            model: model, pipeline: session.pipeline, client: session.client, level: gridLevel,
            look: PhotoGridTileLook(size: thumbnailRequestSize, fit: aspectRatio, revision: session.metadata.imageRevision,
                                    showsFileSize: model.source == .largeFiles, showsLocation: model.source == .geolocation,
                                    tagged: showsTags ? session.services.taggedPhotos.snapshot : nil),
            selection: model.selection, header: scrollHeader, monthHeadings: monthHeadings,
            opensAtBottom: model.source.opensAtNewest && newestEnd == .bottom && scrollHeader == nil,
            insets: gridInsets, scroller: gridScroller,
            railPosition: railPosition, cellFrames: cellFrames,
            actions: PhotoGridActions(
                delete: { ids, command in delete(ids, command: command) },
                quickLook: quickLook,
                menu: { asset in AnyView(contextMenu(for: asset)) },
                setLevel: { level in gridLevel = level },
                canPaste: { PasteImport.canPaste() },
                paste: { pasteImport() },
                copy: { OriginalClipboard.copy($0, model: model, session: session) }))
        // The photos run on under the bars, which the scroll view's insets keep them clear of at rest.
        .ignoresSafeArea(.container, edges: .top)
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { gridInsets = $0 }
        .overlay(alignment: .topLeading) { daysInView }
        .safeAreaInset(edge: .trailing, spacing: 0) {
            if let months = railMonths, gridScroller.pitch > 0 {
                // Where everything is on it from the grid's own rows, and a click or a drag lands to the point.
                TimelineRail(sections: months, columns: gridScroller.columns, rowHeight: gridScroller.pitch,
                             flows: gridScroller.flows, position: railPosition,
                             scrollTo: { gridScroller.scrollTo(monthsY: $0) })
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { uncheckedMonthsBanner }
        .onAppear { centerViewerTarget() }
        .onChange(of: model.viewerScrollTarget) { centerViewerTarget() }
        .onChange(of: model.keyboardScrollTarget) { _, id in
            guard let id else { return }
            gridScroller.reveal(id)
            model.keyboardScrollTarget = nil
        }
        // The photo open in the viewer stays in view behind it, so closing it flies back into its tile; closed, the keys
        // are the grid's again.
        .onChange(of: model.viewerID) { _, id in
            if let id { gridScroller.follow(id) } else { gridScroller.takeFocus() }
        }
        .onChange(of: model.selection) {
            MacQuickLook.shared.follow(model.macOrderedSelection, ahead: model.quickLookAhead)
        }
        .fastWheelScrolling()
    }

    /// Where the months run on (Month Headings off, or a dense level), the days of the photos in view at the grid's top
    /// left, where a month's heading stays with them, as Photos for Mac shows the date there; not over the page's header.
    @ViewBuilder
    private var daysInView: some View {
        if gridScroller.flows, let days = gridScroller.days, !(scrollHeader != nil && model.headerInView) {
            SectionHeader(title: days)
                .padding(.top, gridInsets.top)
                .allowsHitTesting(false)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func centerViewerTarget() {
        guard let id = model.viewerScrollTarget, gridScroller.center(id) else { return }
        model.viewerScrollTarget = nil
    }

    /// Assign Location: the list leaves out months whose check failed.
    @ViewBuilder
    private var uncheckedMonthsBanner: some View {
        if model.uncheckedLocationMonths > 0 {
            HStack {
                Label(tr(one: "{count} month couldn't be loaded, so items without a location may be missing.", other: "{count} months couldn't be loaded, so items without a location may be missing.", count: model.uncheckedLocationMonths, comment: "On the Assign Location page when some months could not be read from the server."),
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                Spacer()
                Button(tr("Try Again", comment: "A button that tries a failed action again.")) { model.retryLocationCheck() }
            }
            .font(.callout)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.bar)
        }
    }

    private func quickLook() {
        MacQuickLook.shared.toggle(model.macOrderedSelection, ahead: model.quickLookAhead, session: session,
                                   onError: { model.lastError = $0 }, onArrow: quickLookArrow)
    }

    /// The months the date scroller shows: a timeline's, as months with headers, and enough of them to scroll through.
    private var railMonths: [GridSection]? {
        guard showsDateScroller, model.showsSectionHeaders else { return nil }
        let months = model.sections.filter { model.shownCount($0) > 0 }
        guard months.count >= 3, monthsAreDated(buckets: months.map(\.id)) else { return nil }
        return months
    }

    /// As in Photos: ⌘⌫ deletes; ⌫ takes the photos out of an album, and deletes them elsewhere.
    private func delete(_ ids: [String], command: Bool) {
        guard !ids.isEmpty else { return }
        if command || !model.source.removesInsteadOfDeleting { onDelete(ids) } else { onRemove(ids) }
    }

    /// Paste on the page imports what the pasteboard holds (`PasteImport`), as a drop on it does.
    private func pasteImport() {
        model.pasteImport(session: session)
    }

    @ViewBuilder
    private func contextMenu(for asset: AssetItem) -> some View {
        let ids = model.selection.contains(asset.id) ? Array(model.selection) : [asset.id]
        Button(tr("Open", comment: "A button or menu item that opens the chosen item.")) { model.open(asset.id) }
        AssetActionsMenu(model: model, asset: asset, ids: ids, onDelete: onDelete, onTags: onTags)
    }
}

extension AssetGridView {
    /// Quick Look: an arrow key pressed in the panel moves the grid, which the panel then follows.
    private func quickLookArrow(_ event: NSEvent) -> Bool {
        let direction: AssetGridModel.Move
        switch event.keyCode {
        case 123: direction = .left
        case 124: direction = .right
        case 125: direction = .down
        case 126: direction = .up
        default: return false
        }
        let extending = event.modifierFlags.contains(.shift)
        Task { await model.move(direction, extending: extending) }
        return true
    }
}

struct SectionHeader: View {
    /// Albums: a chevron for groups that collapse.
    enum Disclosure { case expanded, collapsed }

    let title: String
    var disclosure: Disclosure?
    /// Albums and Places: how many items the group holds.
    var count: Int?

    var body: some View {
        HStack {
            HStack(spacing: 6) {
                if let disclosure {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(disclosure == .expanded ? 90 : 0))
                        .foregroundStyle(.secondary)
                }
                Text(title)
                if let count { Text(count, format: .number).foregroundStyle(.secondary).monospacedDigit() }
            }
                .font(.headline)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .adaptiveGlass(in: .capsule)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }
}

struct ThumbnailCell: View {
    @Environment(LibrarySession.self) private var session
    let asset: AssetItem?
    let isSelected: Bool
    let size: ImmichClient.ThumbnailSize

    @State private var image: CGImage?
    @State private var placeholder: CGImage?
    @State private var imageID: String?
    @State private var failed = false
    @State private var isVisible = false

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { picture }
            .contentShape(Rectangle())
            .onScrollVisibilityChange(threshold: 0.01) { isVisible = $0 }
            .task(id: TaskKey(id: asset?.id, size: size, revision: session.metadata.imageRevision, visible: isVisible)) { await load() }
    }

    /// The photo with its badges and selection, cropped to its square.
    private var picture: some View {
        Rectangle()
            .fill(.quaternary.opacity(0.5))
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else if let placeholder {
                    Image(decorative: placeholder, scale: 1).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: asset?.isVideo == true ? "video.slash" : "photo")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                }
            }
            .overlay(alignment: .bottom) { badges }
            .clipped()
            .overlay {
                if isSelected {
                    // A frame and a tint.
                    Rectangle().strokeBorder(Color.accentColor, lineWidth: 3)
                    Color.accentColor.opacity(0.12)
                }
            }
    }

    private struct TaskKey: Equatable { let id: String?; let size: ImmichClient.ThumbnailSize; let revision: Int; let visible: Bool }

    private func load() async {
        failed = false
        if imageID != asset?.id {
            image = nil
            placeholder = nil
            imageID = asset?.id
        }
        guard isVisible, !Task.isCancelled, let id = asset?.id else { return }
        let pipeline = session.pipeline
        if let cached = pipeline.cachedThumbnail(id, size: size) { image = cached; return }
        image = pipeline.cachedThumbnail(id, size: .thumbnail) ?? pipeline.cachedThumbnail(id, size: .preview) ?? image
        if image == nil, let hash = asset?.thumbhash {
            placeholder = ThumbHash.cachedImage(base64: hash)
            if placeholder == nil {
                let decoded = await ThumbHash.placeholder(base64: hash)
                guard !Task.isCancelled else { return }
                placeholder = decoded
            }
        }
        let loaded = await pipeline.gridThumbnail(id, size: size)
        guard !Task.isCancelled else { return }
        // Fades in over its placeholder when it arrives; from the cache it is just there.
        if let loaded { withAnimation(.easeOut(duration: 0.2)) { image = loaded; placeholder = nil } }
        else if !Task.isCancelled && image == nil { failed = true }
    }

    @ViewBuilder
    private var badges: some View {
        if let asset, asset.isFavorite || asset.isVideo || asset.livePhotoVideoID != nil || asset.stackCount != nil {
            HStack(spacing: 4) {
                if asset.isFavorite {
                    // On a dark plate, so it shows on snow and sky too.
                    Image(systemName: "heart.fill")
                        .padding(3)
                        .background(.black.opacity(0.45), in: .rect(cornerRadius: 4))
                }
                Spacer(minLength: 0)
                if let count = asset.stackCount {
                    Label("\(count)", systemImage: "square.stack.3d.up.fill").labelStyle(.titleAndIcon)
                }
                if asset.livePhotoVideoID != nil { Image(systemName: "livephoto") }
                if asset.isVideo {
                    Text(asset.durationMS.map(Duration.formatMilliseconds) ?? "")
                        .monospacedDigit()
                    Image(systemName: "video.fill")
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 2)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

/// Move to Locked Folder…'s question, in the window it was chosen in (`AssetGridModel.pendingLock`): the main window's
/// grid and viewer, or the full-screen viewer. An alert, its button the default as Remove from Album's is; Verso has no
/// undo, and only the PIN code brings the photos back out.
struct LockedFolderQuestionAlert: ViewModifier {
    let model: AssetGridModel
    let fullScreen: Bool

    func body(content: Content) -> some View {
        content.alert(LockedFolderQuestion.title(model.pendingLock?.ids.count ?? 0), isPresented: Binding(
            get: { model.pendingLock?.fullScreen == fullScreen },
            set: { if !$0 { model.pendingLock = nil } })) {
            Button(LockedFolderQuestion.confirm) {
                let ids = model.pendingLock?.ids ?? []
                Task { await model.moveToLockedFolder(ids) }
            }
            .keyboardShortcut(.defaultAction)
            Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything."), role: .cancel) {}
        } message: {
            Text(LockedFolderQuestion.message)
        }
    }
}

/// Shared by the grid and the opened photo; callers choose the target IDs. Three groups, as Apple's guidelines keep a
/// context menu, and the same items in the same order as Linux's photo menu: where the photo is seen (Open, which the
/// grid adds above, Show in All Photos or Show in Archive, Show In, Copy Immich Link); what is kept, shared and done
/// with it; then where it goes out of the library's view, Delete… last. Edits are in Image, as in the menu bar. What it
/// offers follows the photos chosen, as the iPhone's does (`AssetGridModel`'s rules): changes for the account's own
/// alone, Add to Album also for its partners', Favorite or Unfavorite and Archive or Unarchive by the photos rather
/// than the page, and nothing that does not apply. Move to Locked Folder… asks first (`LockedFolderQuestionAlert`).
struct AssetActionsMenu: View {
    @Environment(LibrarySession.self) private var session
    let model: AssetGridModel
    let asset: AssetItem
    let ids: [String]
    let onDelete: ([String]) -> Void
    let onTags: ([String], Bool) -> Void

    var body: some View {
        if model.source != .locked {
            ViewerContextMenu(model: model, asset: asset, ids: ids)
            if model.source != .trash { // Crosslink and the widget, in Show In
                CrosslinkMenuItems(item: ids.count <= 1 ? .asset(asset.id, model.source.crosslinkContext) : nil, widgetIDs: ids)
            }
        }
        Divider()
        if model.source == .locked {
            // Like Immich: no albums, sharing, tags, stacks or archive for locked items. Moving out stays where moving in
            // is on other pages, away from Delete Permanently….
            favorite
            Button(LockedFolderQuestion.moveOut) { Task { await model.removeFromLockedFolder(ids) } }
            image
            AssetsExportMenu(ids: ids)
            Divider()
            Button(tr("Delete Permanently…", comment: "A menu item that deletes photos for good, after asking."), role: .destructive) { onDelete(ids) }
        } else if model.source == .trash {
            if model.canDelete(ids) {
                Button(tr("Restore", comment: "A button or menu item that brings photos back from Recently Deleted.")) { Task { await model.restore(ids) } }
                Button(tr("Delete Permanently…", comment: "A menu item that deletes photos for good, after asking."), role: .destructive) { onDelete(ids) }
            }
        } else if !model.canMutate(ids) {
            // Someone else's photos, or some of each: Add to Album for the account's partners', an album's own items
            // for its owner or an editor, Share… without public links, and Export.
            AlbumSelectionMenu(session: session, model: model, ids: ids, offersNewAlbum: false, hidesUnavailable: true)
            SharingMenuItems(assetIDs: ids, allowPublicLinks: false)
            AssetsExportMenu(ids: ids)
        } else {
            favorite
            // New Album with Selection… stays in the menu bar's Image menu and the album chooser.
            AlbumSelectionMenu(session: session, model: model, ids: ids, offersNewAlbum: false, hidesUnavailable: true) // Albums
            // The Locked Folder beside the albums, a place photos are put, as in the menu bar's Image menu and Immich's
            // own Add to; away from archiving and Delete…, which take photos out of sight. It asks first.
            if model.canMoveToLockedFolder(ids) {
                Button(LockedFolderQuestion.menuItem) { model.requestLock(ids) }
            }
            SharingMenu(assetIDs: ids) // Sharing
            AssetsContextMenu(model: model, ids: [asset.id] + ids.filter { $0 != asset.id })
            image
            if session.exploreTagsEnabled { ExploreAssetActions(ids: ids, onTags: { onTags(ids, $0) }) } // Tags
            AssetsExportMenu(ids: ids)
            Divider()
            // By the photos: an archived photo in an album or a search comes out of the Archive; some of each, both.
            let archived = model.archivedCount(ids)
            if archived < ids.count {
                Button(tr("Archive", context: "verb", comment: "A menu item that moves the chosen photos into Immich's Archive, out of the timeline.")) { Task { await model.setArchived(ids, true) } }
            }
            if archived > 0 {
                Button(tr("Unarchive", comment: "A menu item that takes photos out of Immich's Archive, back into the library.")) { Task { await model.setArchived(ids, false) } }
            }
            // A shared link's photos are the library's: its page takes them out of the link, never to the trash.
            if model.source.linkID == nil {
                Button(tr("Delete…", comment: "A menu item that deletes the chosen photos, after asking."), role: .destructive) { onDelete(ids) }
            }
        }
    }

    /// One item by every photo chosen, as the period key and Linux's ticked Favorite: Unfavorite only when all of them
    /// are favorites already.
    private var favorite: some View {
        let favorites = ids.compactMap(model.item).allSatisfy(\.isFavorite)
        return Button(favorites ? tr("Unfavorite", comment: "A menu item or tooltip: unmarks the photos as favorites.") : tr("Favorite", context: "verb", comment: "In a photo grid's toolbar: marks the selected photos as favorites, or unmarks them.")) { Task { await model.toggleFavorite(ids) } }
    }

    /// The date, the place, and for one still photo the turns and the crop, in a submenu named as the menu bar's menu.
    private var image: some View {
        Menu(tr("Image", comment: "A submenu of a photo's right-click menu with what changes the photos themselves: their date and place, and for one photo Rotate and Crop. Named as the menu bar's Image menu, which holds the same.")) {
            MetadataMenuItems(ids: ids, canEditImage: !asset.isVideo && asset.livePhotoVideoID == nil) // Metadata
        }
        .disabled(session.metadata.busy)
    }
}
