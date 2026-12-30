// The Mac's photo grid: AppKit's collection view with a layout of its own (PhotoGridLayout), as the iPhone's grid is
// UIKit's (ios/Verso/Grid/TimelineCollection.swift), rather than SwiftUI's lazy grid, which guesses the height of the
// rows it has not drawn. The layout knows every tile's place (PhotoGridGeometry), so the date scroller, the arrow keys
// and Back from the viewer land exactly in a library of any size, the grid follows the viewer's photo behind it, and
// the place holds as Info opens or the window resizes. The tiles are drawn in layers (PhotoGridTileView) and show the
// picture already in memory from their first frame. The grid works out itself what a click, a drag or a key is on:
// selecting (a click, Shift and Command, a rubber band from the space between photos), opening with a double click,
// Return or Space (or Quick Look with Space, in Settings; ⌘Y either way), menus, and dragging originals out as promised
// files (OriginalFilePromise). Every page of photos has it (AssetGridView). ARCHITECTURE.md, "The photo grid on the
// Mac".

import AppKit
import SwiftUI

/// What the grid asks of its page.
struct PhotoGridActions {
    /// ⌫ (false) or ⌘⌫ (true) on these photos.
    var delete: ([String], Bool) -> Void
    /// Space: Quick Look of the selection.
    var quickLook: () -> Void
    /// A photo's menu, made in SwiftUI, for these photos (the selection, or the photo alone).
    var menu: (AssetItem) -> AnyView
    /// The level a pinch or the keys settled on, to keep (`MacGridZoom`).
    var setLevel: (GridLevel) -> Void
    /// The Edit menu's Paste: whether the pasteboard holds something the page imports, and importing it (`PasteImport`).
    var canPaste: () -> Bool = { false }
    var paste: () -> Void = {}
    /// The Edit menu's Copy (⌘C): these photos' originals, as files (`OriginalClipboard`).
    var copy: ([String]) -> Void = { _ in }
}

/// The grid's handle for its page: where the grid is and how it lays its rows out, for the date scroller and the
/// viewer's flight, and moving it, as SwiftUI's ScrollViewProxy moves a scroll view.
@MainActor @Observable final class PhotoGridScroller {
    @ObservationIgnored fileprivate weak var controller: PhotoGridController?
    /// Photos a row, and a row's height with the space below it, as the grid lays them out.
    private(set) var columns = 1
    private(set) var pitch = 0.0
    /// The months run on in the same rows (Month Headings off, or a dense level).
    private(set) var flows = false
    /// The days of the photos in view, where the months run on without headings: what the grid's top left says.
    private(set) var days: String?

    fileprivate func publish(days: String?) {
        if self.days != days { self.days = days }
    }

    fileprivate func publish(_ geometry: PhotoGridGeometry) {
        if columns != geometry.columns { columns = geometry.columns }
        if abs(pitch - Double(geometry.pitch)) > 0.0001 { pitch = Double(geometry.pitch) }
        if flows != geometry.flows { flows = geometry.flows }
    }

    /// Puts a place, in points down the months, at the top of the view below the bars.
    func scrollTo(monthsY: Double) { controller?.scrollTo(monthsY: CGFloat(monthsY)) }

    /// Scrolls only as far as needed to show a photo, as Finder and Photos scroll with the arrow keys.
    func reveal(_ id: String) { controller?.reveal(id) }

    /// Puts a photo in the middle of the view, unless it is in view; false when the grid has no place for it.
    @discardableResult
    func center(_ id: String) -> Bool { controller?.center(id) ?? false }

    /// Keeps the viewer's photo in view behind it, so closing it flies back into its tile.
    func follow(_ id: String) { _ = controller?.center(id) }

    /// The keys go to the grid again (the viewer has closed).
    func takeFocus() { controller?.takeFocus() }
}

struct PhotoGridCollection: NSViewRepresentable {
    let model: AssetGridModel
    let pipeline: ImagePipeline
    let client: ImmichClient
    /// The zoom level kept (`MacGridZoom`): a new one zooms the grid to it a level at a time, about the photo selected
    /// in view or the middle of the view.
    let level: GridLevel
    let look: PhotoGridTileLook
    /// Read so the grid draws again as the selection changes.
    let selection: Set<String>
    /// Above the photos, scrolling with them.
    var header: AnyView?
    /// Each month starts a row of its own under its heading; without, the months run on in the same rows.
    var monthHeadings = true
    /// The page opens at its newest photos at the bottom (Newest at the Bottom): it shows its bottom first, lands
    /// there when its photos are replaced, and keeps it there as photos arrive.
    var opensAtBottom = false
    /// The page's bars over the grid, which the photos run on under and rest clear of.
    let insets: EdgeInsets
    let scroller: PhotoGridScroller
    let railPosition: TimelineRailPosition
    var cellFrames: ViewerCellFrames?
    let actions: PhotoGridActions

    func makeCoordinator() -> PhotoGridController { PhotoGridController() }

    func makeNSView(context: Context) -> PhotoGridContainerView {
        let view = context.coordinator.makeView()
        context.coordinator.update(self, environment: context.environment)
        return view
    }

    func updateNSView(_ view: PhotoGridContainerView, context: Context) {
        context.coordinator.update(self, environment: context.environment)
    }

    static func dismantleNSView(_ view: PhotoGridContainerView, coordinator: PhotoGridController) {
        coordinator.dismantle()
    }
}

/// What Space does in the grid: opens the photo selected, as in Photos (the default), or shows it in Quick Look, as
/// in Finder; ⌘Y is Quick Look either way. Settings has the switch.
enum GridSpaceKey {
    static let opensPhotoKey = "grid.spaceOpensPhoto"
    static var opensPhoto: Bool { UserDefaults.standard.object(forKey: opensPhotoKey) as? Bool ?? true }
}

/// The grid's view on the page: its scroll view, and over it, while a pinch is under way, the picture of the size
/// shown (`PhotoGridPicture`).
final class PhotoGridContainerView: NSView {
    fileprivate weak var controller: PhotoGridController?
    override var isFlipped: Bool { true }

    /// In a window at last, or another: the dense levels' counts follow its width.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        controller?.windowChanged()
    }
}

/// The grid's scroll view, which keeps the place as its width changes (Info opening, the window resizing), and
/// doesn't scroll while a pinch holds the grid.
final class PhotoGridScrollView: NSScrollView {
    fileprivate weak var controller: PhotoGridController?

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanges = abs(newSize.width - frame.width) > 0.5
        if widthChanges { controller?.abandonZoom() }
        let anchor = widthChanges ? controller?.middleAnchor() : nil
        super.setFrameSize(newSize)
        controller?.resized(keeping: anchor)
    }

    override func scrollWheel(with event: NSEvent) {
        if controller?.isZooming == true { return }
        super.scrollWheel(with: event)
    }
}

/// Everything the grid knows and does: the collection view's data, where things are, scrolling, and what the mouse
/// and the keys do.
@MainActor final class PhotoGridController: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate {
    private var parent: PhotoGridCollection?
    private var environment = EnvironmentValues()
    let layout = PhotoGridLayout()
    private let container = PhotoGridContainerView()
    private let scrollView = PhotoGridScrollView()
    private let clipView = PhotoGridClipView()
    private let collectionView = PhotoGridCollectionView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    private let dragSource = PhotoGridDragSource()
    /// The tiles at the dense levels, layers rather than items (PhotoGridDenseTiles).
    private let denseTiles = PhotoGridDenseTiles(frame: .zero)
    private let pinch = PhotoGridPinch()
    /// The picture of the level shown over the grid while a pinch is under way, made at the first.
    private var picture: PhotoGridPicture?
    /// The level the grid shows at rest, one of those it offers (`levels`).
    private(set) var shownLevel: GridLevel = .five
    /// The level kept that the grid shows: `shownLevel`, or a densest the grid does not offer, which shows the dense
    /// level until it does. Its page's level (`PhotoGridCollection.level`) runs ahead of it while the keys' steps play.
    private var reachedLevel: GridLevel?
    /// The levels the grid offers, the largest tiles first: the dense counts follow the window's width, and the densest
    /// is offered only where the photos fill enough rows (`MacGridZoom`).
    private(set) var levels = MacGridZoom.all
    /// The page changed the months while a pinch held the grid: they are laid out once it is over.
    private var reshapeWaits = false
    /// Geometries at other levels for a pinch, at the width and months they were worked out for.
    private var sizedGeometries: [GridLevel: PhotoGridGeometry] = [:]
    /// The selection's ring is hidden while the grid zooms, and shows again a moment after.
    private var hidesSelection = false
    private var selectionReturn: Task<Void, Never>?
    /// Where the last step of the keys held the grid, so the next step from there, either way, holds the same photo at
    /// the same point and a step back undoes it exactly.
    fileprivate var keysAnchor: KeysAnchor?
    /// The point of the view the step of the keys under way holds its photo at.
    fileprivate var keysPoint: CGPoint?

    /// The photo a step of the keys held, how far down it, the point of the view it stayed at, the view's top the step
    /// left the grid at and the selection then: the next step holds them again while the view and the selection are
    /// as it left them.
    fileprivate struct KeysAnchor {
        let place: PhotoGridGeometry.Place
        let fraction: CGFloat
        let point: CGPoint
        let offset: CGFloat
        let selection: Set<String>
    }
    /// The months as the collection view was last given them, by ID: its sections are these.
    private var shownSections: [String] = []
    private var shownLook = PhotoGridTileLook()
    private var measuredPageHeader: CGFloat?
    /// The end the grid last landed at for its photos: the bottom with Newest at the Bottom.
    private var landedAtBottom = false
    private var insetsApplied = false
    /// The width the grid was last laid out at.
    private var laidOutWidth: CGFloat = 0
    /// Scrolls asked for before the grid had a width to lay out at.
    private var pending: [() -> Void] = []
    /// The months whose photos were last said to be in view.
    private var reportedSections: [String]?
    private var reportScheduled = false
    private var press: Press?
    private var band: PhotoGridBand?
    private var autoscroll: Timer?

    private var model: AssetGridModel? { parent?.model }
    private var geometry: PhotoGridGeometry { layout.geometry }
    private var clip: NSRect { scrollView.contentView.bounds }
    private var isAtTop: Bool { clip.minY <= -layout.topInset + 0.5 }
    /// At the bottom of a grid that opens there, where it stays as photos arrive; a grid that fits in view is at its top.
    private var isAtBottom: Bool {
        landedAtBottom && geometry.contentHeight > clip.height && clip.maxY >= geometry.contentHeight - 0.5
    }
    /// A pinch holds the grid.
    fileprivate var isZooming: Bool { pinch.isActive }

    func makeView() -> PhotoGridContainerView {
        container.controller = self
        scrollView.contentView = clipView
        scrollView.minMagnification = 0.05
        scrollView.maxMagnification = 20
        scrollView.frame = container.bounds
        scrollView.autoresizingMask = [.width, .height]
        container.addSubview(scrollView)
        pinch.stage = self
        pinch.view = container
        collectionView.collectionViewLayout = layout
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.controller = self
        collectionView.isSelectable = false
        collectionView.backgroundColors = [.clear]
        collectionView.register(PhotoGridTileItem.self, forItemWithIdentifier: PhotoGridTileItem.identifier)
        collectionView.register(PhotoGridMonthHeader.self, forSupplementaryViewOfKind: PhotoGridLayout.monthHeaderKind,
                                withIdentifier: PhotoGridMonthHeader.identifier)
        collectionView.register(PhotoGridMonthLabel.self, forSupplementaryViewOfKind: PhotoGridLayout.monthLabelKind,
                                withIdentifier: PhotoGridMonthLabel.identifier)
        collectionView.register(PhotoGridPageHeader.self, forSupplementaryViewOfKind: PhotoGridLayout.pageHeaderKind,
                                withIdentifier: PhotoGridPageHeader.identifier)
        scrollView.controller = self
        scrollView.documentView = collectionView
        collectionView.addSubview(denseTiles, positioned: .below, relativeTo: nil)
        denseTiles.layer?.zPosition = -0.5
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(clipScrolled(_:)), name: NSView.boundsDidChangeNotification,
                                               object: scrollView.contentView)
        return container
    }

    func dismantle() {
        NotificationCenter.default.removeObserver(self)
        pinch.abandon()
        selectionReturn?.cancel()
        endBand()
        if let cellFrames = parent?.cellFrames { cellFrames.locate = nil }
    }

    // MARK: Following SwiftUI

    func update(_ parent: PhotoGridCollection, environment: EnvironmentValues) {
        let reshaped = parent.look.fit != shownLook.fit
        let restyled = parent.look != shownLook
        shownLook = parent.look
        self.parent = parent
        self.environment = environment
        parent.scroller.controller = self
        parent.cellFrames?.locate = { [weak self] id in self?.frameOnPage(of: id) }
        applyInsets(parent.insets)

        if reachedLevel == nil { reachedLevel = parent.level }
        reshape()
        refreshTiles(restyled: restyled, animated: reshaped)
        refreshPageHeader()
        followLevel()
        scheduleReport()
    }

    // MARK: Levels

    /// The window's width, which the dense levels' counts follow, or the grid's before it is in one.
    private var windowWidth: CGFloat { container.window?.frame.width ?? clipView.frame.width }
    private var screenScale: CGFloat { container.window?.backingScaleFactor ?? 2 }

    /// The grid laid out at `level`: its count a row and gap, and at the dense levels the months running on, with the
    /// dense level's labels, Month Headings' rows giving way to them.
    private func inputs(for level: GridLevel, from base: PhotoGridGeometry.Inputs? = nil) -> PhotoGridGeometry.Inputs {
        var inputs = base ?? layout.inputs
        inputs.columns = MacGridZoom.columns(level, windowWidth: windowWidth)
        inputs.spacing = MacGridZoom.spacing(level, scale: screenScale)
        inputs.flows = !(parent?.monthHeadings ?? false) || level.isDense
        inputs.labels = level == .dense
        inputs.marks = !level.isDense
        return inputs
    }

    /// The levels offered now, and the level shown among them for the one kept.
    private func refreshLevels(photos: Int) {
        levels = MacGridZoom.levels(windowWidth: windowWidth, photos: photos)
        shownLevel = MacGridZoom.shown(reachedLevel ?? shownLevel, in: levels)
    }

    /// The window or its width changed: the dense levels' counts with it, the grid's place kept.
    fileprivate func windowChanged() {
        guard container.window != nil, !pinch.isActive, geometry.width >= 1 else { return }
        let anchor = middleAnchor()
        let before = layout.inputs
        refreshLevels(photos: layout.inputs.counts.reduce(0, +))
        layout.inputs = inputs(for: shownLevel)
        guard layout.inputs != before else { return }
        sizedGeometries = [:]
        settle()
        restore(anchor)
        model?.columns = geometry.columns
        model?.monthsRunOn = layout.inputs.flows
        scheduleReport()
    }

    /// The model's months laid out, if they changed: the photo at the top of the view stays where it is (months loading,
    /// photos deleted). Not while a pinch holds the grid, which lays them out once it is over.
    private func reshape() {
        guard let parent else { return }
        guard !pinch.isActive else {
            reshapeWaits = true
            return
        }
        reshapeWaits = false
        let model = parent.model
        let sections = model.sections
        var inputs = layout.inputs
        inputs.counts = sections.map(model.shownCount)
        inputs.headers = sections.map { model.showsSectionHeaders && $0.title != nil }
        let hasHeader = parent.header != nil
        if hasHeader != layout.hasPageHeader {
            layout.hasPageHeader = hasHeader
            if !hasHeader { measuredPageHeader = nil }
        }
        // A guess until the header has drawn itself.
        inputs.pageHeader = hasHeader ? measuredPageHeader ?? 44 : 0
        // The levels offered for these photos, and the level shown among them.
        refreshLevels(photos: inputs.counts.reduce(0, +))
        inputs = self.inputs(for: shownLevel, from: inputs)
        let ids = sections.map(\.id)
        let opensAtBottom = parent.opensAtBottom
        guard inputs != layout.inputs || ids != shownSections || (opensAtBottom != landedAtBottom && !ids.isEmpty) else { return }
        // New photos altogether (the first, or other view options), or the other end: the grid lands where it opens.
        let replaced = !ids.isEmpty && (Set(ids).isDisjoint(with: shownSections) || opensAtBottom != landedAtBottom)
        let anchor = keptPlace(at: CGPoint(x: 0, y: layout.topInset))
        layout.inputs = inputs
        shownSections = ids
        reportedSections = nil
        sizedGeometries = [:]
        collectionView.reloadData()
        settle()
        if replaced {
            landedAtBottom = opensAtBottom
            whenLaidOut { [weak self] in self?.landAtOpeningEnd() }
        } else {
            restore(anchor)
        }
        model.columns = geometry.columns
        model.monthsRunOn = inputs.flows
    }

    /// The end the grid opens at: its bottom, where its newest photos are with Newest at the Bottom, or its top.
    private func landAtOpeningEnd() {
        if landedAtBottom { scrollToBottom() } else { scroll(toClipY: -layout.topInset) }
    }

    private func scrollToBottom() {
        scroll(toClipY: geometry.contentHeight - clip.height)
    }

    /// The level the page asks for (⌘+ and ⌘−, the toolbar's − and +, an agent): the grid zooms to it one level at a
    /// time, each step in its own motion about the photo selected in view or the middle of the view, so a press made
    /// while a step plays is played after it.
    private func followLevel() {
        guard let wanted = parent?.level, !pinch.isActive else { return }
        if let settled = pinch.settledLevel {
            // The page has yet to take the level a pinch settled on.
            if wanted == settled { pinch.shows(level: settled) }
            return
        }
        let target = MacGridZoom.shown(wanted, in: levels)
        guard target != shownLevel else {
            reachedLevel = wanted
            return
        }
        guard let from = levels.firstIndex(of: shownLevel), let to = levels.firstIndex(of: target) else {
            take(target, kept: wanted)
            return
        }
        let next = levels[from + (to > from ? 1 : -1)]
        if geometry.width >= 1, container.window != nil {
            // Once SwiftUI's update is over: the motion lays out views of its own.
            Task { @MainActor [weak self] in
                guard let self, parent?.level == wanted, !pinch.isActive, pinch.settledLevel == nil,
                      levels.contains(next), next != shownLevel else { return }
                let held = keysHold()
                if pinch.zoom(to: next, holding: held.anchor, at: held.point) {
                    keysPoint = held.point
                } else {
                    take(next, kept: next)
                }
            }
            return
        }
        take(target, kept: wanted)
    }

    /// What a step of the keys holds still: the same photo at the same point as the step before, where the view has
    /// not moved since; else the photo selected in view (the one last clicked or moved to, or the one nearest the
    /// middle), at its middle; else the photo in the middle of the view.
    private func keysHold() -> (anchor: (place: PhotoGridGeometry.Place, fraction: CGFloat)?, point: CGPoint) {
        let middle = CGPoint(x: clipView.frame.width / 2, y: layout.topInset + (clipView.frame.height - layout.topInset) / 2)
        if let kept = keysAnchor, abs(kept.offset - clip.minY) < 0.5, kept.selection == model?.selection,
           layout.inputs.counts.indices.contains(kept.place.section),
           kept.place.item < layout.inputs.counts[kept.place.section] {
            return ((kept.place, kept.fraction), kept.point)
        }
        keysAnchor = nil
        if let model, !model.selection.isEmpty {
            let visible = CGRect(x: 0, y: clip.minY + layout.topInset, width: clip.width, height: clip.height - layout.topInset)
            let inView = model.selection.compactMap { id -> (id: String, frame: CGRect, place: PhotoGridGeometry.Place)? in
                guard let place = self.place(of: id) else { return nil }
                let frame = geometry.tileFrame(place)
                return frame.intersects(visible) ? (id, frame, place) : nil
            }
            let middleY = clip.minY + middle.y
            let chosen = inView.first { $0.id == model.selectionCursor }
                ?? inView.min { abs($0.frame.midY - middleY) < abs($1.frame.midY - middleY) }
            if let chosen {
                return ((chosen.place, 0.5), CGPoint(x: chosen.frame.midX, y: chosen.frame.midY - clip.minY))
            }
        }
        return (anchor(at: CGPoint(x: middle.x, y: clip.minY + middle.y)), middle)
    }

    /// A level taken at once, the first photo in view staying where it is.
    private func take(_ level: GridLevel, kept: GridLevel) {
        let anchor = keptPlace(at: CGPoint(x: 0, y: layout.topInset))
        shownLevel = level
        reachedLevel = kept
        layout.inputs = inputs(for: level)
        sizedGeometries = [:]
        settle()
        restore(anchor)
        model?.columns = geometry.columns
        model?.monthsRunOn = layout.inputs.flows
        scheduleReport()
    }

    /// The bars over the grid as the scroll view's insets: the photos stay where they are, at the top if they were.
    private func applyInsets(_ insets: EdgeInsets) {
        let top = max(0, insets.top)
        guard !insetsApplied || abs(top - layout.topInset) > 0.5 else { return }
        let atTop = !insetsApplied || isAtTop
        insetsApplied = true
        layout.topInset = top
        scrollView.contentInsets = NSEdgeInsets(top: top, left: 0, bottom: 0, right: 0)
        if atTop { scroll(toClipY: -top) }
    }

    /// The tiles in view drawn again: all of them for a new look, else those whose photo changed (a month loaded, a
    /// favorite), and the selection.
    private func refreshTiles(restyled: Bool, animated: Bool) {
        guard let parent else { return }
        showDenseTiles(refresh: true)
        let selection = hidesSelection ? [] : parent.model.selection
        let look = tileLook(for: collectionView)
        for indexPath in collectionView.indexPathsForVisibleItems() {
            guard let item = collectionView.item(at: indexPath) as? PhotoGridTileItem else { continue }
            let asset = asset(at: PhotoGridGeometry.Place(section: indexPath.section, item: indexPath.item))
            let selected = asset.map { selection.contains($0.id) } ?? false
            if !restyled, item.tile.asset == asset, item.tile.showsMarks == look.marks, item.tile.tilePixels == look.tilePixels {
                item.tile.setSelected(selected)
            } else {
                item.tile.show(asset, look: look, selected: selected, pipeline: parent.pipeline, animated: animated)
            }
            // A whole reload drops every month's photos: a tile in view left without one asks for its month again.
            if asset == nil { tileInView(section: indexPath.section, item: indexPath.item, redrawn: true) }
        }
    }

    private func refreshPageHeader() {
        guard layout.hasPageHeader,
              let view = collectionView.supplementaryView(forElementKind: PhotoGridLayout.pageHeaderKind,
                                                          at: IndexPath(item: 0, section: 0)) as? PhotoGridPageHeader else { return }
        showPageHeader(in: view)
    }

    private func showPageHeader(in view: PhotoGridPageHeader) {
        guard let header = parent?.header else { return }
        view.show(header, environment: environment) { [weak self] height in self?.pageHeaderMeasured(height) }
    }

    /// The page's header drew itself at a new height: the layout makes room for it, the photos staying where they are,
    /// at the top if they were.
    private func pageHeaderMeasured(_ height: CGFloat) {
        guard layout.hasPageHeader, height > 0, abs(height - layout.inputs.pageHeader) > 0.5 else { return }
        guard !pinch.isActive else {
            // Laid out once the pinch is over.
            measuredPageHeader = height
            reshapeWaits = true
            return
        }
        let atTop = isAtTop
        let change = height - layout.inputs.pageHeader
        let top = clip.minY
        measuredPageHeader = height
        layout.inputs.pageHeader = height
        sizedGeometries = [:]
        settle()
        scroll(toClipY: atTop ? -layout.topInset : top + change)
        scheduleReport()
    }

    // MARK: The collection view's data

    /// The model's photo at a tile, while the model's months are those the collection view was given.
    private func asset(at place: PhotoGridGeometry.Place) -> AssetItem? {
        guard let model, shownSections.indices.contains(place.section), model.sections.indices.contains(place.section),
              model.sections[place.section].id == shownSections[place.section] else { return nil }
        return model.asset(place.section, place.item)
    }

    /// The grid's own layout, or the picture's while a pinch is under way: the controller tells both collection views
    /// their months.
    private func gridLayout(_ collectionView: NSCollectionView) -> PhotoGridLayout {
        collectionView.collectionViewLayout as? PhotoGridLayout ?? layout
    }

    /// The page's look for the tiles of a collection view, with or without the photos' marks as its level has them.
    private func tileLook(for collectionView: NSCollectionView) -> PhotoGridTileLook {
        var look = shownLook
        let layout = gridLayout(collectionView)
        look.marks = layout.inputs.marks
        if !layout.inputs.marks {
            // Decoded at the tile's size, in steps of 32 pixels so a window's width does not make a size of its own.
            let pixels = layout.geometry.side * screenScale
            look.tilePixels = max(32, Int((pixels / 32).rounded(.up)) * 32)
        }
        return look
    }

    func numberOfSections(in collectionView: NSCollectionView) -> Int { gridLayout(collectionView).inputs.counts.count }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        let counts = gridLayout(collectionView).inputs.counts
        return counts.indices.contains(section) ? counts[section] : 0
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: PhotoGridTileItem.identifier, for: indexPath) as! PhotoGridTileItem
        guard let parent else { return item }
        let asset = asset(at: PhotoGridGeometry.Place(section: indexPath.section, item: indexPath.item))
        let selected = !hidesSelection && asset.map { parent.model.selection.contains($0.id) } ?? false
        item.tile.show(asset, look: tileLook(for: collectionView), selected: selected, pipeline: parent.pipeline)
        // A month's photos load as its tiles come into view.
        if collectionView === self.collectionView {
            tileInView(section: indexPath.section, item: indexPath.item)
        }
        return item
    }

    /// A tile of the month shown at `section` is in view: its photos load, where the month is still the one laid out.
    /// New tiles say so as AppKit makes them; tiles already in view that a reload left without a photo as they are drawn
    /// again (`redrawn`, `refreshTiles`), as a reload whose months and counts are unchanged makes no new tiles.
    private func tileInView(section: Int, item: Int, redrawn: Bool = false) {
        guard let model, shownSections.indices.contains(section), model.sections.indices.contains(section),
              model.sections[section].id == shownSections[section] else { return }
        if redrawn {
            model.tileRedrawnEmpty(section: section, item: item)
        } else {
            model.cellAppeared(section: section, item: item)
        }
    }

    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
                        at indexPath: IndexPath) -> NSView {
        if kind == PhotoGridLayout.pageHeaderKind {
            let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: PhotoGridPageHeader.identifier,
                                                            for: indexPath) as! PhotoGridPageHeader
            showPageHeader(in: view)
            return view
        }
        let sections = model?.sections ?? []
        if kind == PhotoGridLayout.monthLabelKind {
            let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: PhotoGridMonthLabel.identifier,
                                                            for: indexPath) as! PhotoGridMonthLabel
            view.show(month: sections.indices.contains(indexPath.section) ? sections[indexPath.section].id : "")
            return view
        }
        let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: PhotoGridMonthHeader.identifier,
                                                        for: indexPath) as! PhotoGridMonthHeader
        view.show(title: sections.indices.contains(indexPath.section) ? sections[indexPath.section].title ?? "" : "")
        return view
    }

    func collectionView(_ collectionView: NSCollectionView, didEndDisplaying item: NSCollectionViewItem,
                        forRepresentedObjectAt indexPath: IndexPath) {
        (item as? PhotoGridTileItem)?.tile.stopLoading()
    }

    // MARK: Where things are

    /// The layout at the scroll view's width now, the collection view as tall as its content.
    private func settle() {
        // The clip view's frame: its bounds are magnified while a pinch is under way.
        let shown = clipView.frame
        laidOutWidth = shown.width
        layout.invalidateLayout()
        let size = NSSize(width: shown.width, height: max(geometry.contentHeight, shown.height - layout.topInset))
        if collectionView.frame.size != size { collectionView.setFrameSize(size) }
        showDenseTiles()
    }

    /// The dense levels' tiles in view, or none at the other levels.
    private func showDenseTiles(refresh: Bool = false) {
        if denseTiles.frame != collectionView.bounds { denseTiles.frame = collectionView.bounds }
        denseTiles.show(denseContent(for: layout, in: collectionView), in: clip, refresh: refresh)
    }

    /// What a collection view's dense tiles show, at the dense levels; nil at the others.
    private func denseContent(for layout: PhotoGridLayout, in collectionView: NSCollectionView) -> PhotoGridDenseTiles.Content? {
        guard !layout.inputs.marks, let parent else { return nil }
        var content = PhotoGridDenseTiles.Content(
            geometry: layout.geometry, look: tileLook(for: collectionView),
            selection: hidesSelection ? [] : parent.model.selection, pipeline: parent.pipeline,
            asset: { [weak self] place in self?.asset(at: place) })
        if collectionView === self.collectionView {
            content.appeared = { [weak self] place, redrawn in self?.tileInView(section: place.section, item: place.item, redrawn: redrawn) }
        }
        return content
    }

    /// A photo's square on the page, for the viewer's flight; nil where the grid has no place for it. Where the square
    /// is in the window, as AppKit has it, less where the page's space is there: the grid's own place on the page, as
    /// SwiftUI measured it, put the square the toolbar's height too low where the grid reached under the toolbar and the
    /// page did not (#15).
    private func frameOnPage(of id: String) -> CGRect? {
        guard let place = place(of: id), let space = parent?.cellFrames?.spaceInWindow,
              let content = collectionView.window?.contentView else { return nil }
        var square = content.convert(geometry.tileFrame(place), from: collectionView)
        if !content.isFlipped { square.origin.y = content.bounds.height - square.maxY }
        return square.offsetBy(dx: -space.x, dy: -space.y)
    }

    private func place(of id: String) -> PhotoGridGeometry.Place? {
        guard let order = model?.order(of: id), layout.inputs.counts.indices.contains(order.section),
              shownSections[order.section] == model?.sections[order.section].id,
              order.item < layout.inputs.counts[order.section] else { return nil }
        return PhotoGridGeometry.Place(section: order.section, item: order.item)
    }

    /// The place to keep through a change of the grid: the photo at a point of the view (from its top), how far down it
    /// the point is, and whether the grid was at its top, where it stays.
    fileprivate struct Anchor {
        let id: String?
        let section: String
        let item: Int
        let fraction: CGFloat
        let viewY: CGFloat
        let atTop: Bool
        var atBottom = false
    }

    private func keptPlace(at point: CGPoint) -> Anchor? {
        let geometry = geometry
        guard geometry.width > 0 else { return nil }
        let contentPoint = CGPoint(x: point.x, y: clip.minY + point.y)
        guard let place = geometry.nearestPlace(to: contentPoint), shownSections.indices.contains(place.section) else {
            return isAtTop ? Anchor(id: nil, section: "", item: 0, fraction: 0, viewY: 0, atTop: true) : nil
        }
        let frame = geometry.tileFrame(place)
        let fraction = min(max((contentPoint.y - frame.minY) / max(1, frame.height), 0), 1)
        return Anchor(id: asset(at: place)?.id, section: shownSections[place.section], item: place.item, fraction: fraction,
                      viewY: point.y, atTop: isAtTop && !isAtBottom, atBottom: isAtBottom)
    }

    /// The photo in the middle of the view, kept there as the width changes; the top, where the grid is at it.
    fileprivate func middleAnchor() -> Anchor? {
        keptPlace(at: CGPoint(x: clip.width / 2, y: layout.topInset + (clip.height - layout.topInset) / 2))
    }

    private func restore(_ anchor: Anchor?) {
        guard let anchor else { return }
        if anchor.atBottom {
            scrollToBottom()
            return
        }
        if anchor.atTop {
            scroll(toClipY: -layout.topInset)
            return
        }
        var place = anchor.id.flatMap { self.place(of: $0) }
        if place == nil, let section = shownSections.firstIndex(of: anchor.section), layout.inputs.counts[section] > 0 {
            place = PhotoGridGeometry.Place(section: section, item: min(anchor.item, layout.inputs.counts[section] - 1))
        }
        guard let place else { return }
        let frame = geometry.tileFrame(place)
        scroll(toClipY: frame.minY + anchor.fraction * frame.height - anchor.viewY)
    }

    /// The scroll view's width changed: the grid lays out at the new one, keeping its place.
    fileprivate func resized(keeping anchor: Anchor?) {
        scrollView.tile()
        let width = clip.width
        guard width >= 1 else { return }
        if abs(width - laidOutWidth) > 0.5 || collectionView.frame.width != width {
            refreshLevels(photos: layout.inputs.counts.reduce(0, +))
            layout.inputs = inputs(for: shownLevel)
            sizedGeometries = [:]
            settle()
            restore(anchor)
            model?.columns = geometry.columns
            model?.monthsRunOn = layout.inputs.flows
        }
        if !pending.isEmpty {
            let actions = pending
            pending = []
            actions.forEach { $0() }
        }
        scheduleReport()
    }

    private func whenLaidOut(_ action: @escaping () -> Void) {
        if geometry.width >= 1 { action() } else { pending.append(action) }
    }

    // MARK: Scrolling

    private func scroll(toClipY y: CGFloat) {
        let clipView = scrollView.contentView
        let lowest = -layout.topInset
        let highest = max(lowest, geometry.contentHeight - clipView.bounds.height)
        let target = min(max(y, lowest), highest)
        // Across too: a pinch moves the view sideways on its way.
        guard abs(target - clipView.bounds.minY) > 0.01 || abs(clipView.bounds.minX) > 0.01 else { return }
        clipView.scroll(to: NSPoint(x: 0, y: target))
        scrollView.reflectScrolledClipView(clipView)
    }

    fileprivate func scrollTo(monthsY: CGFloat) {
        whenLaidOut { [weak self] in
            guard let self else { return }
            scroll(toClipY: geometry.monthsTop + monthsY - layout.topInset)
        }
    }

    /// Only as far as needed: below the bars and below the month's header, which stays at the top over its photos.
    fileprivate func reveal(_ id: String) {
        whenLaidOut { [weak self] in
            guard let self, let place = place(of: id) else { return }
            let frame = geometry.tileFrame(place)
            let header = geometry.sections[place.section].header
            let top = clip.minY + layout.topInset + header
            if frame.minY < top {
                scroll(toClipY: frame.minY - layout.topInset - header)
            } else if frame.maxY > clip.maxY {
                scroll(toClipY: frame.maxY - clip.height)
            }
        }
    }

    fileprivate func center(_ id: String) -> Bool {
        guard model?.order(of: id) != nil else { return false }
        whenLaidOut { [weak self] in
            guard let self, let place = place(of: id) else { return }
            let frame = geometry.tileFrame(place)
            let visibleTop = clip.minY + layout.topInset
            if frame.minY >= visibleTop, frame.maxY <= clip.maxY { return }
            scroll(toClipY: frame.midY - layout.topInset - (clip.height - layout.topInset) / 2)
        }
        return true
    }

    fileprivate func takeFocus() {
        Task { @MainActor [weak self] in
            guard let self, let window = collectionView.window, !(window.firstResponder is NSText) else { return }
            window.makeFirstResponder(collectionView)
        }
    }

    @objc private func clipScrolled(_ notification: Notification) {
        showDenseTiles()
        scheduleReport()
    }

    /// Reports once the layout pass at hand is over: what the reports change is observed, and changing it while
    /// SwiftUI or AppKit lays the page out made AppKit's layout loop before (`startMotion` in AssetGridView).
    private func scheduleReport() {
        guard !reportScheduled else { return }
        reportScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            reportScheduled = false
            reportPosition()
        }
    }

    /// Tells the date scroller where the grid is and how it lays its rows out, the window's title the months in view,
    /// and the page whether its header names it.
    private func reportPosition() {
        // A pinch magnifies the grid on its way: it reports once at rest.
        guard let parent, geometry.width > 0, !pinch.isActive else { return }
        let geometry = geometry
        parent.scroller.publish(geometry)
        let top = clip.minY + layout.topInset
        let offset = Double(top - geometry.monthsTop)
        if parent.railPosition.offset != offset { parent.railPosition.offset = offset }
        if parent.model.zoomLevels != levels { parent.model.zoomLevels = levels }
        let months = geometry.sections(from: top, to: clip.maxY).map { range in
            range.filter { geometry.sections[$0].count > 0 && shownSections.indices.contains($0) }.map { shownSections[$0] }
        } ?? []
        if months != reportedSections {
            reportedSections = months
            parent.model.showing(sections: months)
        }
        parent.scroller.publish(days: layout.inputs.flows ? daysInView(from: top) : nil)
        if layout.hasPageHeader {
            // As SwiftUI said it: a quarter of the header in view.
            let header = geometry.pageHeader
            let shown = max(0, min(header, clip.maxY) - max(0, top))
            let inView = header > 0 && shown >= header * 0.25
            if parent.model.headerInView != inView { parent.model.headerInView = inView }
        }
    }

    /// The days from the earliest to the latest photo in view, of those loaded, as Photos says them; none for photos
    /// that are not a timeline's.
    private func daysInView(from top: CGFloat) -> String? {
        guard let model, model.showsSectionHeaders else { return nil }
        let rect = CGRect(x: 0, y: top, width: geometry.width, height: max(0, clip.maxY - top))
        var earliest: Date?
        var latest: Date?
        for place in geometry.places(touching: rect) {
            guard let date = asset(at: place)?.date else { continue }
            earliest = min(earliest ?? date, date)
            latest = max(latest ?? date, date)
        }
        guard let earliest, let latest else { return nil }
        return GridDates.range(from: earliest, to: latest)
    }

    // MARK: The mouse

    private enum Press {
        /// On a photo: a click selects it, unless it was selected already and nothing is held, when the click selects it
        /// alone on the way up, so the selection can be dragged.
        case photo(id: String, place: PhotoGridGeometry.Place, start: NSPoint, selectsOnRelease: Bool)
        /// Between photos or on a header: a rubber band selects what it touches.
        case space(start: NSPoint, base: Set<String>, mode: BandMode, banding: Bool)
        case dragging
    }

    private enum BandMode {
        case replace, add, toggle
    }

    fileprivate func mouseDown(_ event: NSEvent) {
        guard let model, !pinch.isActive else { return }
        collectionView.window?.makeFirstResponder(collectionView)
        let point = collectionView.convert(event.locationInWindow, from: nil)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.control), let menu = menu(at: point) {
            press = nil
            NSMenu.popUpContextMenu(menu, with: event, for: collectionView)
            return
        }
        if let place = geometry.place(at: point), let asset = asset(at: place) {
            if event.clickCount >= 2 {
                press = nil
                model.open(asset.id)
                return
            }
            let held = flags.contains(.command) || flags.contains(.shift)
            if !held, model.selection.contains(asset.id) {
                press = .photo(id: asset.id, place: place, start: point, selectsOnRelease: true)
            } else {
                model.click(asset.id)
                refreshSelection()
                press = .photo(id: asset.id, place: place, start: point, selectsOnRelease: false)
            }
        } else {
            let mode: BandMode = flags.contains(.command) ? .toggle : flags.contains(.shift) ? .add : .replace
            press = .space(start: point, base: model.selection, mode: mode, banding: false)
        }
    }

    fileprivate func mouseDragged(_ event: NSEvent) {
        let point = collectionView.convert(event.locationInWindow, from: nil)
        switch press {
        case .photo(_, let place, let start, _):
            guard hypot(point.x - start.x, point.y - start.y) > 3 else { return }
            // Not once the viewer has opened over the grid: a double-click's second press, moved a little, would drag
            // the photo out under it, and a Quit during that drag waited for its promised file for ever (issue #2).
            guard model?.viewerID == nil else { press = nil; return }
            press = .dragging
            beginDrag(from: place, event: event)
        case .space(let start, let base, let mode, _):
            press = .space(start: start, base: base, mode: mode, banding: true)
            stretchBand(to: point)
            startAutoscroll()
        default:
            break
        }
    }

    fileprivate func mouseUp(_ event: NSEvent) {
        switch press {
        case .photo(let id, _, _, true):
            model?.click(id)
            refreshSelection()
        case .space(_, _, .replace, false):
            // Clicking the space between photos clears the selection, as in Photos.
            model?.selection = []
            refreshSelection()
        case .space(_, _, _, true):
            endBand()
        default:
            break
        }
        press = nil
    }

    private func refreshSelection() {
        guard let selection = model?.selection else { return }
        for item in collectionView.visibleItems() {
            guard let tile = (item as? PhotoGridTileItem)?.tile else { continue }
            tile.setSelected(tile.asset.map { selection.contains($0.id) } ?? false)
        }
    }

    // MARK: The rubber band

    /// The band from where the press began to `point`, both in the content, and the photos it touches selected.
    private func stretchBand(to point: NSPoint) {
        guard case .space(let start, let base, let mode, _) = press, let model else { return }
        let rect = NSRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x), height: abs(point.y - start.y))
        let view = band ?? {
            let view = PhotoGridBand()
            collectionView.addSubview(view)
            band = view
            return view
        }()
        view.frame = rect
        let touched = Set(geometry.places(touching: rect).compactMap { asset(at: $0)?.id })
        let selection: Set<String> = switch mode {
        case .replace: touched
        case .add: base.union(touched)
        case .toggle: base.symmetricDifference(touched)
        }
        if selection != model.selection {
            model.selection = selection
            refreshSelection()
        }
    }

    /// While the band is held beyond the top or the foot of the view, the grid scrolls on under it, the faster the
    /// further.
    private func startAutoscroll() {
        guard autoscroll == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.autoscrollTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoscroll = timer
    }

    private func autoscrollTick() {
        guard case .space(_, _, _, true) = press, let window = collectionView.window else { return }
        let point = collectionView.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let top = clip.minY + layout.topInset
        let distance = point.y < top ? point.y - top : point.y > clip.maxY ? point.y - clip.maxY : 0
        guard distance != 0 else { return }
        let step = (distance > 0 ? 1 : -1) * min(60, abs(distance) / 3 + 4)
        scroll(toClipY: clip.minY + step)
        stretchBand(to: collectionView.convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    private func endBand() {
        autoscroll?.invalidate()
        autoscroll = nil
        band?.removeFromSuperview()
        band = nil
    }

    // MARK: Paste

    fileprivate func canPaste() -> Bool { parent?.actions.canPaste() == true }

    fileprivate func paste() {
        guard canPaste() else { return }
        parent?.actions.paste()
    }

    // MARK: Copy

    fileprivate func canCopy() -> Bool {
        guard let model, !isCovered else { return false }
        return (1...OriginalClipboard.limit).contains(model.selection.count)
    }

    fileprivate func copySelection() {
        guard canCopy(), let model else { return }
        parent?.actions.copy(model.macDragSelection)
    }

    // MARK: Dragging out

    /// The photos dragged out as their originals, promised (OriginalFilePromise): the selection in the grid's order when
    /// the photo is in it, else the photo alone, as Photos drags. With Option held as the drag starts, HEIC, HEIF and
    /// AVIF photos go as JPEG (`JPEGConversion`); Option at the press selects as a plain click does.
    private func beginDrag(from place: PhotoGridGeometry.Place, event: NSEvent) {
        guard let model, let parent, let dragged = asset(at: place) else { return }
        let ids = model.selection.contains(dragged.id) ? model.macDragSelection : [dragged.id]
        let asJPEG = event.modifierFlags.contains(.option)
        let drag = OriginalDrag(ids: ids, client: parent.client, asJPEG: asJPEG)
        drag.start()
        // The same photos dragged again, as after files that came too late: those files.
        var files: OriginalDragFiles?
        if let last = dragSource.files, last.serves(ids, asJPEG: asJPEG) {
            last.dragAgain()
            files = last
        } else if ids.count <= OriginalDragFiles.limit {
            files = OriginalDragFiles(ids: ids, drag: drag, client: parent.client, asJPEG: asJPEG)
        }
        // The tiles in view, each at its place with its picture; the others gather at the dragged one.
        var shown: [String: (frame: NSRect, image: NSImage?)] = [:]
        for item in collectionView.visibleItems() {
            guard let tile = (item as? PhotoGridTileItem)?.tile, let id = tile.asset?.id else { continue }
            shown[id] = (item.view.frame, tile.image.map { NSImage(cgImage: $0, size: item.view.frame.size) })
        }
        let start: (frame: NSRect, image: NSImage?) = shown[dragged.id] ?? (geometry.tileFrame(place), nil)
        let lockedFolder = model.source == .locked
        var writers: [OriginalDragItem] = []
        let items = ids.enumerated().map { position, id in
            let promise = OriginalFilePromise(id: id, file: drag.file(at: position), client: parent.client,
                                              albumIDs: lockedFolder ? nil : [id], files: files)
            let writer = OriginalDragItem(promise: promise, files: files)
            writers.append(writer)
            let item = NSDraggingItem(pasteboardWriter: writer)
            let place: (frame: NSRect, image: NSImage?) = shown[id] ?? (start.frame, nil)
            item.setDraggingFrame(place.frame, contents: place.image ?? (id == dragged.id ? start.image : nil))
            return item
        }
        // Kept until the next drag: a receiver may ask for the files after the drag has ended.
        dragSource.items = writers
        dragSource.files = files
        dragSource.window = collectionView.window
        _ = collectionView.beginDraggingSession(with: items, event: event, source: dragSource)
    }

    // MARK: Menus

    fileprivate func menu(at point: NSPoint) -> NSMenu? {
        guard let parent, let place = geometry.place(at: point), let asset = asset(at: place) else { return nil }
        return NSHostingMenu(rootView: parent.actions.menu(asset).environment(\.self, environment))
    }

    // MARK: Keys

    /// The grid is hidden behind an open photo, whose keys they are.
    fileprivate var isCovered: Bool { model?.viewerID != nil }

    /// The grid's keys: Space, ⌘Y, Return, ⌫ and ⌘⌫, the arrows (with Shift), Esc and ".".
    fileprivate func keyDown(_ event: NSEvent) -> Bool {
        guard let model, let parent, model.viewerID == nil, !pinch.isActive else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let ids = Array(model.selection)
        switch event.keyCode {
        case 49: // Space: the photo opens, as in Photos, or Quick Look, as in Finder (Settings)
            guard !ids.isEmpty, flags.isDisjoint(with: [.command, .control, .option]) else { return false }
            if GridSpaceKey.opensPhoto, let first = model.selectedItems.first {
                model.open(first.id)
            } else {
                parent.actions.quickLook()
            }
        case 16 where flags.intersection([.command, .control, .option, .shift]) == .command: // ⌘Y, Quick Look as in Finder
            guard !ids.isEmpty else { return false }
            parent.actions.quickLook()
        case 36, 76: // Return, Enter
            guard let first = model.selectedItems.first else { return false }
            model.open(first.id)
        case 51, 117: // ⌫, ⌦
            guard !ids.isEmpty, flags.isDisjoint(with: [.shift, .option, .control]) else { return false }
            parent.actions.delete(ids, flags.contains(.command))
        case 123, 124, 125, 126:
            // Command with an arrow is left to the menus and the system.
            guard !flags.contains(.command) else { return false }
            let direction: AssetGridModel.Move = switch event.keyCode {
            case 123: .left
            case 124: .right
            case 126: .up
            default: .down
            }
            let extending = flags.contains(.shift)
            Task { await model.move(direction, extending: extending) }
        case 53: // Esc
            model.selection = []
        default:
            guard event.characters == ".", !ids.isEmpty else { return false }
            Task { await model.toggleFavorite(ids) }
        }
        return true
    }

    /// The Edit menu's Delete, whose key ⌫ is.
    fileprivate func deleteSelection() {
        guard let model, let parent, !model.selection.isEmpty else { return }
        parent.actions.delete(Array(model.selection), false)
    }

    // MARK: Pinching

    /// A pinch on the trackpad, at the point of the view under the pointer (PhotoGridPinch).
    fileprivate func magnify(_ event: NSEvent) {
        guard geometry.width >= 1, model?.viewerID == nil else { return }
        pinch.magnify(event, at: container.convert(event.locationInWindow, from: nil))
    }

    /// The width changes under a pinch: it lets go of the grid.
    fileprivate func abandonZoom() {
        pinch.abandon()
    }
}

extension PhotoGridController: PhotoGridZoomStage {
    /// The grid at another level, at its width now, with its months.
    private func geometry(forLevel level: GridLevel) -> PhotoGridGeometry {
        let inputs = inputs(for: level)
        if inputs == layout.inputs { return geometry }
        let width = clipView.frame.width
        if let known = sizedGeometries[level], known.width == width { return known }
        let sized = PhotoGridGeometry(width: width, inputs: inputs)
        sizedGeometries[level] = sized
        return sized
    }

    func level(beyond level: GridLevel, step: Int) -> GridLevel? {
        MacGridZoom.step(from: level, by: step, in: levels)
    }

    func pitch(forLevel level: GridLevel) -> CGFloat { geometry(forLevel: level).pitch }

    func anchor(at point: CGPoint) -> (place: PhotoGridGeometry.Place, fraction: CGFloat)? {
        let shown = geometry(forLevel: shownLevel)
        guard point.y >= shown.monthsTop, let place = shown.nearestPlace(to: point) else { return nil }
        let frame = shown.tileFrame(place)
        return (place, min(max((point.y - frame.minY) / max(1, frame.height), 0), 1))
    }

    func frame(of place: PhotoGridGeometry.Place, forLevel level: GridLevel) -> CGRect {
        geometry(forLevel: level).tileFrame(place)
    }

    func contentHeight(forLevel level: GridLevel) -> CGFloat { geometry(forLevel: level).contentHeight }

    var offset: CGFloat { clip.minY }
    var viewHeight: CGFloat { clipView.frame.height }
    var topInset: CGFloat { layout.topInset }

    func setOut(toward level: GridLevel, _ transition: GridZoomTransition, keepingPicture: Bool) {
        endBand()
        press = nil
        if !pinch.byKeys { keysAnchor = nil }
        // The selection's ring is hidden while the grid moves, as Photos hides it.
        selectionReturn?.cancel()
        if !hidesSelection {
            hidesSelection = true
            refreshTiles(restyled: false, animated: false)
        }
        if !keepingPicture { takePicture(offset: transition.fromOffset) }
        // The grid at the next level under the picture, its headers where they rest there.
        layout.frozenTop = transition.toOffset + layout.topInset
        layout.inputs = inputs(for: level)
        clipView.movesFreely = true
        settle()
        show(transition)
    }

    /// The picture of the grid as it shows at rest, over the grid while the pinch is under way.
    private func takePicture(offset: CGFloat) {
        let picture = self.picture ?? {
            let picture = PhotoGridPicture(source: self)
            picture.scrollView.frame = container.bounds
            picture.scrollView.autoresizingMask = [.width, .height]
            container.addSubview(picture.scrollView, positioned: .above, relativeTo: scrollView)
            self.picture = picture
            return picture
        }()
        picture.take(inputs(for: shownLevel), hasPageHeader: layout.hasPageHeader, width: clipView.frame.width,
                     topInset: layout.topInset, offset: offset, viewHeight: clipView.frame.height)
        picture.showDense(denseContent(for: picture.layout, in: picture.collectionView))
    }

    func show(_ transition: GridZoomTransition) {
        let next = transition.nextMagnified
        scrollView.magnification = next.magnification
        clipView.setBoundsOrigin(next.origin)
        scrollView.reflectScrolledClipView(clipView)
        picture?.place(transition.pictureMagnified, alpha: 1 - min(max(transition.progress, 0), 1),
                       span: transition.nextSpan(width: clipView.frame.width))
    }

    func arrive(at level: GridLevel, _ transition: GridZoomTransition) {
        rest(at: level, offset: transition.toOffset)
        shownLevel = level
        reachedLevel = level
        if pinch.byKeys {
            // The next step of the keys from here holds the same photo at the same point.
            if let held = pinch.held, let point = keysPoint {
                keysAnchor = KeysAnchor(place: held.place, fraction: held.fraction, point: point, offset: clip.minY,
                                        selection: model?.selection ?? [])
            }
        } else {
            parent?.actions.setLevel(level)
        }
    }

    func goBack(to level: GridLevel, _ transition: GridZoomTransition) {
        rest(at: level, offset: transition.fromOffset)
    }

    /// The grid at a level, unmagnified, the view's top at `offset`, and the picture gone.
    private func rest(at level: GridLevel, offset: CGFloat) {
        layout.frozenTop = nil
        layout.inputs = inputs(for: level)
        scrollView.magnification = 1
        clipView.movesFreely = false
        settle()
        scroll(toClipY: offset)
        picture?.drop()
        model?.columns = geometry.columns
        model?.monthsRunOn = layout.inputs.flows
    }

    func zoomEnded() {
        keysPoint = nil
        if reshapeWaits { reshape() }
        refreshTiles(restyled: false, animated: false)
        scheduleReport()
        // The selection's ring back a moment after the grid comes to rest.
        selectionReturn?.cancel()
        selectionReturn = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard let self, !Task.isCancelled, !pinch.isActive, hidesSelection else { return }
            hidesSelection = false
            refreshTiles(restyled: false, animated: false)
        }
        // A level the page asked for meanwhile (⌘+ or ⌘−): the next step.
        Task { @MainActor [weak self] in self?.followLevel() }
    }
}

/// The collection view, which tells the grid what the mouse and the keys do, rather than selecting by itself.
final class PhotoGridCollectionView: NSCollectionView {
    fileprivate weak var controller: PhotoGridController?

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) { controller?.mouseDown(event) }
    override func mouseDragged(with event: NSEvent) { controller?.mouseDragged(event) }
    override func mouseUp(with event: NSEvent) { controller?.mouseUp(event) }

    override func menu(for event: NSEvent) -> NSMenu? {
        controller?.menu(at: convert(event.locationInWindow, from: nil))
    }

    override func keyDown(with event: NSEvent) {
        if controller?.keyDown(event) == true { return }
        // Behind an open photo, up to the page, whose viewer takes them.
        if controller?.isCovered == true { nextResponder?.keyDown(with: event) } else { super.keyDown(with: event) }
    }

    /// The Edit menu's Delete.
    @objc func delete(_ sender: Any?) {
        controller?.deleteSelection()
    }

    /// The Edit menu's Copy (⌘C): the selection's originals, as files.
    @objc func copy(_ sender: Any?) {
        controller?.copySelection()
    }

    /// The Edit menu's Paste (⌘V): what the pasteboard holds is imported, as a drop on the page is.
    @objc func paste(_ sender: Any?) {
        controller?.paste()
    }

    /// Copy only with photos selected, and Paste only while the pasteboard holds something to import; the grid's other items as AppKit has them.
    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(copy(_:)) { return controller?.canCopy() == true }
        if menuItem.action == #selector(paste(_:)) { return controller?.canPaste() == true }
        return true
    }

    override func magnify(with event: NSEvent) {
        controller?.magnify(event)
    }
}

/// What the grid's drags out are: copies of the originals.
@MainActor private final class PhotoGridDragSource: NSObject, NSDraggingSource {
    var items: [OriginalDragItem] = []
    var files: OriginalDragFiles?
    weak var window: NSWindow?

    /// Out of Verso's window the files start to come, so an app that takes no promises waits less for them; a drag onto an
    /// album in the sidebar downloads nothing.
    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        if let window, !window.frame.contains(screenPoint) { files?.start() }
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        // Let go over nothing. An app that waited in vain may be given the same photos again: theirs still come.
        if operation.isEmpty, let files, !files.wasAsked { files.cancel() }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}

/// The rubber band, as Finder draws one.
private final class PhotoGridBand: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.zPosition = 100
        layer?.borderWidth = 1
        needsDisplay = true
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.15).cgColor
        layer?.borderColor = NSColor.secondaryLabelColor.withAlphaComponent(0.5).cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A month's header (`SectionHeader`): its name on glass at the leading edge.
final class PhotoGridMonthHeader: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("PhotoGridMonthHeader")
    private var host: NSHostingView<SectionHeader>?
    private var title: String?

    func show(title: String) {
        guard title != self.title else { return }
        self.title = title
        if let host {
            host.rootView = SectionHeader(title: title)
        } else {
            let host = NSHostingView(rootView: SectionHeader(title: title))
            host.sizingOptions = []
            host.frame = bounds
            host.autoresizingMask = [.width, .height]
            addSubview(host)
            self.host = host
        }
    }

    /// Clicks on a header go to the grid.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A month's label at the dense level, as the iPhone's (`TimelineLabels`): the month's short name and its year, the
/// year paler, in the system's words, on a light rounded plate at the grid's leading edge, over the photos. Its frame
/// is wider than the plate, which hugs its text at the frame's left.
final class PhotoGridMonthLabel: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("PhotoGridMonthLabel")
    private static let font = NSFont.systemFont(ofSize: 12, weight: .bold)
    private static let padding: CGFloat = 8
    private let plate = NSVisualEffectView()
    private let text = NSTextField(labelWithString: "")
    private var month: String?

    override init(frame: NSRect) {
        super.init(frame: frame)
        plate.material = .menu
        plate.blendingMode = .withinWindow
        plate.state = .active
        plate.wantsLayer = true
        plate.layer?.cornerRadius = PhotoGridGeometry.labelHeight / 2
        plate.layer?.cornerCurve = .continuous
        plate.layer?.masksToBounds = true
        addSubview(plate)
        text.isBezeled = false
        text.drawsBackground = false
        text.alignment = .center
        plate.addSubview(text)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    /// Shows the month of a timeline's bucket (its ID begins with the month's first day).
    func show(month id: String) {
        guard id != month else { return }
        month = id
        text.attributedStringValue = Self.text(of: id)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let size = text.attributedStringValue.size()
        let width = min(bounds.width, ceil(size.width) + 2 * Self.padding)
        plate.frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        text.frame = CGRect(x: 0, y: (bounds.height - ceil(size.height)) / 2, width: width, height: ceil(size.height))
    }

    /// "Dec 2025", the year paler, in the month's own time (Immich's buckets are the photos' wall-clock months).
    private static func text(of id: String) -> NSAttributedString {
        guard id.count >= 10, let date = ImmichDate.parse(String(id.prefix(10))) else { return NSAttributedString() }
        let utc = TimeZone(identifier: "UTC") ?? .gmt
        let formatted = date.formatted(Date.FormatStyle(timeZone: utc).month(.abbreviated).year().attributedStyle)
        let text = NSMutableAttributedString()
        for run in formatted.runs {
            let isYear = run.foundation.dateField == .year
            text.append(NSAttributedString(string: String(formatted[run.range].characters),
                                           attributes: [.font: font,
                                                        .foregroundColor: isYear ? NSColor.secondaryLabelColor : NSColor.labelColor]))
        }
        return text
    }

    /// Clicks on a label go to the grid.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The page's header above the months (an album's details), as tall as it draws itself at the grid's width, which it
/// tells the layout as it changes, its details loading.
final class PhotoGridPageHeader: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("PhotoGridPageHeader")
    private var host: NSHostingView<AnyView>?

    func show(_ header: AnyView, environment: EnvironmentValues, measured: @escaping @MainActor (CGFloat) -> Void) {
        let content = AnyView(
            header
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    // Not inside the layout pass the measuring happens in.
                    Task { @MainActor in measured(height) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .environment(\.self, environment)
        )
        if let host {
            host.rootView = content
        } else {
            let host = NSHostingView(rootView: content)
            host.sizingOptions = []
            host.frame = bounds
            host.autoresizingMask = [.width, .height]
            addSubview(host)
            self.host = host
        }
    }
}
