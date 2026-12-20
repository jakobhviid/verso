// The photo grid's scroll view on iOS: UIKit's collection view, as Photos' grid is, rather than SwiftUI's lazy stack.
// Its layout (TimelineCollectionLayout) places every tile exactly where TimelineRows' arithmetic puts it, every row one
// height and every month's heading another, so the content's height is known and a scroll to any photo lands on it, in
// a library of any size, where a lazy stack reckons the rows it has not drawn at an estimate and a scroll deep into a
// large library lands far from its photo. The tiles are the grid's own SwiftUI views (TimelineGrid's TimelineTile), in
// the cells (`UIHostingConfiguration`), with their menus, their anchors for the viewer and their loading as they
// appear; with Month Headings each month's heading is a cell of its own above its rows, and the page's header a cell
// of its own above them all, as tall as it draws itself. TimelineGrid keeps everything the grid
// knows and does (landing at its newest photos, what is in view, the viewer's photo, selecting) and moves the grid
// through GridScroller, as SwiftUI's ScrollViewProxy moves a lazy stack. ARCHITECTURE.md, "The photo grid
// on the iPhone".

import SwiftUI
import UIKit

/// Moves the grid, as SwiftUI's ScrollViewProxy moves a scroll view: to a row at an anchor, exactly, the layout
/// knowing each row's place.
@MainActor final class GridScroller {
    fileprivate weak var collectionView: UICollectionView?
    /// Told as the grid starts an animated scroll of its own, which ends as the scroll view says (`.idle`).
    fileprivate var startedAnimating: (() -> Void)?

    /// The height of the page's header above the tiles, as it last drew itself.
    var headerHeight: CGFloat {
        (collectionView?.collectionViewLayout as? TimelineCollectionLayout)?.headerHeight ?? 0
    }

    /// Puts `row`'s `anchor` on the same point of the view between the bars (`.top`, `.center`, `.bottom`), as
    /// ScrollViewProxy.scrollTo does, within what the content allows.
    func scrollTo(row: Int, anchor: UnitPoint, animated: Bool = false) {
        guard let view = collectionView, let layout = view.collectionViewLayout as? TimelineCollectionLayout,
              layout.transition == nil else { return }
        view.layoutIfNeeded()
        let insets = view.adjustedContentInset
        let visible = view.bounds.height - insets.top - insets.bottom
        let top = layout.rowTop(row)
        let target = top + anchor.y * layout.metrics.side - anchor.y * visible - insets.top
        set(target, in: view, animated: animated)
    }

    /// Puts the content's `y` at the top of the view between the bars.
    func scrollTo(y: CGFloat, animated: Bool = false) {
        guard let view = collectionView, (view.collectionViewLayout as? TimelineCollectionLayout)?.transition == nil
        else { return }
        view.layoutIfNeeded()
        set(y - view.adjustedContentInset.top, in: view, animated: animated)
    }

    private func set(_ target: CGFloat, in view: UICollectionView, animated: Bool) {
        let insets = view.adjustedContentInset
        let lowest = -insets.top
        let highest = max(lowest, view.contentSize.height - view.bounds.height + insets.bottom)
        let offset = CGPoint(x: view.contentOffset.x, y: min(max(target, lowest), highest))
        guard abs(offset.y - view.contentOffset.y) > 0.5 else { return }
        if animated { startedAnimating?() }
        view.setContentOffset(offset, animated: animated)
    }
}

/// The grid's collection view, from SwiftUI.
struct TimelineCollection: UIViewRepresentable {
    /// The tiles and the months' headings, and what they look like: a change of `contentKey` draws the tiles in view
    /// again.
    let shape: TimelineShape
    let metrics: GridTileMetrics
    let contentKey: AnyHashable
    /// Changes when what each tile shows may have moved (the model's months, the phone's photos): every tile is asked
    /// for again.
    let layoutKey: AnyHashable
    let header: AnyView?
    let tile: (Int) -> AnyView
    /// A tile at the dense levels, drawn in a layer (TimelineLightTile), and a tap on one.
    let lightTile: (Int) -> TimelineLightTile
    let tapTile: (Int) -> Void
    /// The months' and years' labels of the dense levels (TimelineLabels).
    let labels: TimelineLabels
    /// A month's heading, by the month's index in the grid, with Month Headings.
    let heading: (Int) -> AnyView
    /// The page's safe area, the bars over the grid and its title's among them, which the photos run on under but
    /// rest clear of: the view itself ignores it, so UIKit's own insets would leave out SwiftUI's bars.
    let insets: EdgeInsets
    /// A timeline whose newest photos are at the bottom keeps its bottom where it was as its content grows or shrinks.
    let anchoredAtBottom: Bool
    let isScrollEnabled: Bool
    let scroller: GridScroller
    let onScroll: (GridViewport) -> Void
    let onPhase: (ScrollPhase) -> Void
    /// While selecting, a drag that starts sideways, with its points in the rows' coordinates (the header's height
    /// taken off).
    let sidewaysEnabled: Bool
    let onSidewaysDrag: (GridSidewaysDrag.Event) -> Void
    /// The zoom levels a pinch goes between (GridPinch).
    let zoom: TimelineZoom
    let refresh: () async -> Void
    /// The keyboard's keys while selecting; none otherwise.
    var keys: GridKeys? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UICollectionView {
        let layout = TimelineCollectionLayout()
        let view = TimelineCollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .clear
        view.contentInsetAdjustmentBehavior = .never
        view.alwaysBounceVertical = true
        view.showsHorizontalScrollIndicator = false
        // Photos' grid has none; the date scroller says where the grid is.
        view.showsVerticalScrollIndicator = false
        // iOS's soft edge effect over the header and the page's background; over photos the page's dark top stands in
        // for it, as it fades to white in the light appearance (PageTitle, `scrollViewDidScroll`). At the bottom too:
        // over photos the bars there are dark (AssetGridPage), and the fade would wash the photos white under them.
        view.topEdgeEffect.style = .soft
        view.register(TimelineTileCell.self, forCellWithReuseIdentifier: TimelineTileCell.identifier)
        view.register(TimelineHeaderCell.self, forCellWithReuseIdentifier: TimelineHeaderCell.identifier)
        view.register(TimelineHeadingCell.self, forCellWithReuseIdentifier: TimelineHeadingCell.identifier)
        view.register(TimelineLabelCell.self, forCellWithReuseIdentifier: TimelineLabelCell.identifier)
        let coordinator = context.coordinator
        coordinator.parent = self
        view.dataSource = coordinator
        view.delegate = coordinator
        let refresh = UIRefreshControl()
        refresh.addTarget(coordinator, action: #selector(Coordinator.refreshed(_:)), for: .valueChanged)
        view.refreshControl = refresh
        let sideways = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.dragged(_:)))
        sideways.maximumNumberOfTouches = 1
        sideways.delegate = coordinator
        view.addGestureRecognizer(sideways)
        coordinator.sideways = sideways
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.delegate = coordinator
        view.addGestureRecognizer(tap)
        coordinator.lightTap = tap
        coordinator.pinch.attach(to: view)
        // A level for each step of the fingers, as many as they go, as Photos' grid on iOS 27.
        coordinator.pinch.stepsBy = GridPinch.levelStep
        coordinator.pinch.actions = coordinator.zoomActions(zoom.actions, in: view)
        coordinator.pinch.scrollEnabled = isScrollEnabled
        coordinator.applied = (metrics, layoutKey, contentKey)
        layout.levelMetrics = zoom.metrics
        layout.levelFlows = zoom.isLight
        layout.levelLabels = zoom.labels
        layout.labels = labels
        layout.configure(level: zoom.level, metrics: metrics, shape: shape, hasHeader: header != nil)
        layout.drawnSide = metrics.side
        scroller.collectionView = view
        scroller.startedAnimating = { [weak coordinator] in coordinator?.parent?.onPhase(.animating) }
        view.anchoredAtBottom = anchoredAtBottom
        apply(insets, to: view)
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        scroller.collectionView = view
        let pinch = coordinator.pinch
        pinch.actions = coordinator.zoomActions(zoom.actions, in: view)
        pinch.shows(level: zoom.level)
        pinch.scrollEnabled = isScrollEnabled
        view.isScrollEnabled = isScrollEnabled && !pinch.isActive
        coordinator.sideways?.isEnabled = sidewaysEnabled
        (view as? TimelineCollectionView)?.anchoredAtBottom = anchoredAtBottom
        (view as? TimelineCollectionView)?.keys = keys
        apply(insets, to: view)
        guard let layout = view.collectionViewLayout as? TimelineCollectionLayout,
              let applied = coordinator.applied else { return }
        // A new count, months' headings, size or header lays the grid out anew, but for the level a pinch settled on,
        // at which the grid is already. A new layout of as many tiles (a month's photos loaded), a new look, or the
        // tiles drawn at another size draw the tiles in view again, the others drawing as they come into view.
        layout.levelMetrics = zoom.metrics
        layout.levelFlows = zoom.isLight
        layout.levelLabels = zoom.labels
        if layout.labels.key != labels.key {
            // Other months: their labels anew, by themselves where the tiles, headings and header stay as they are,
            // and otherwise with the grid laid out anew below.
            layout.labels = labels
            if layout.shape == shape, layout.hasHeader == (header != nil) {
                UIView.performWithoutAnimation {
                    view.reloadSections(IndexSet([TimelineCollectionLayout.monthLabelSection, TimelineCollectionLayout.yearLabelSection]))
                }
            }
        }
        if zoom.level != layout.level, layout.shape == shape, layout.hasHeader == (header != nil),
           zoom.metrics(layout.level) == layout.metrics, zoom.metrics(zoom.level) == metrics {
            // View Options' Zoom In or Zoom Out, the width as it was: the same motion as a pinch's, about the middle
            // of the view, while it lasts the grid staying at the level it goes from.
            if pinch.isActive, pinch.target == zoom.level { return }
            if !pinch.isActive, pinch.settledLevel == nil, abs(zoom.level - layout.level) == 1, view.window != nil {
                let insets = view.adjustedContentInset
                let middle = CGPoint(x: view.bounds.width / 2,
                                     y: insets.top + (view.bounds.height - insets.top - insets.bottom) / 2)
                if pinch.zoom(by: zoom.level - layout.level, about: middle) { return }
            }
        }
        let levelMetrics = pinch.settledLevel == nil ? metrics : layout.metrics
        let level = pinch.settledLevel ?? zoom.level
        let reshaped = layout.shape != shape || layout.hasHeader != (header != nil) || layout.metrics != levelMetrics
        let resized = applied.metrics != metrics
        let redrawn = resized || applied.layoutKey != layoutKey || applied.contentKey != contentKey
        coordinator.applied = (metrics, layoutKey, contentKey)
        layout.drawnSide = metrics.side
        if reshaped {
            pinch.abandon()
            // Month Headings switched on or off keep the photo in the middle of the view where it is, unless the grid
            // is at the end it is anchored at; otherwise a timeline anchored at its bottom keeps it, as a lazy stack
            // does with `.sizeChanges`.
            let held = layout.shape.flows != shape.flows ? heldPhoto(in: view, layout: layout) : nil
            let fromBottom = anchoredAtBottom && held == nil ? distanceFromBottom(view) : nil
            layout.configure(level: level, metrics: levelMetrics, shape: shape, hasHeader: header != nil)
            view.reloadData()
            view.layoutIfNeeded()
            if let held {
                let frame = layout.frame(of: held.item, atLevel: layout.level)
                let insets = view.adjustedContentInset
                let highest = max(-insets.top, view.contentSize.height + insets.bottom - view.bounds.height)
                view.contentOffset.y = min(max(frame.minY - held.screenY, -insets.top), highest)
            } else if let fromBottom {
                keep(fromBottom, in: view)
            }
        } else if redrawn {
            view.reconfigureItems(at: view.indexPathsForVisibleItems)
            // The rows in view told again, at the level the tiles are now drawn at.
            if resized { coordinator.scrollViewDidScroll(view) }
        } else if let header, let cell = view.cellForItem(at: IndexPath(item: 0, section: 0)) as? TimelineHeaderCell {
            cell.show(header) { [weak coordinator, weak view] height in
                if let view { coordinator?.headerMeasured(height, in: view) }
            }
        }
    }

    /// The safe area as the view's insets, the photos staying where they are: at the top, or as far from the bottom of
    /// a grid anchored there.
    private func apply(_ insets: EdgeInsets, to view: UICollectionView) {
        let new = UIEdgeInsets(top: insets.top, left: 0, bottom: insets.bottom, right: 0)
        let old = view.contentInset
        guard abs(new.top - old.top) > 0.5 || abs(new.bottom - old.bottom) > 0.5 else { return }
        let atTop = view.contentOffset.y <= -old.top + 0.5
        let fromBottom = anchoredAtBottom ? distanceFromBottom(view) : nil
        view.contentInset = new
        view.verticalScrollIndicatorInsets = new
        if let fromBottom {
            keep(fromBottom, in: view)
        } else if atTop {
            view.contentOffset.y = -new.top
        }
    }

    /// The photo in the middle of the view between the bars and where it is on the screen, to keep there as the grid
    /// is laid out anew; none at the end the grid is anchored at (its top, or its bottom), where it stays.
    private func heldPhoto(in view: UICollectionView, layout: TimelineCollectionLayout) -> (item: IndexPath, screenY: CGFloat)? {
        let insets = view.adjustedContentInset
        let atEnd = anchoredAtBottom ? distanceFromBottom(view) < 1 : view.contentOffset.y <= -insets.top + 0.5
        guard !atEnd else { return nil }
        let middle = view.contentOffset.y + insets.top + (view.bounds.height - insets.top - insets.bottom) / 2
        guard let anchor = layout.anchor(at: CGPoint(x: view.bounds.midX, y: middle)) else { return nil }
        return (anchor.item, layout.frame(of: anchor.item, atLevel: layout.level).minY - view.contentOffset.y)
    }

    private func distanceFromBottom(_ view: UICollectionView) -> CGFloat {
        view.contentSize.height + view.adjustedContentInset.bottom - view.contentOffset.y - view.bounds.height
    }

    private func keep(_ fromBottom: CGFloat, in view: UICollectionView) {
        let insets = view.adjustedContentInset
        let y = view.contentSize.height + insets.bottom - view.bounds.height - fromBottom
        view.contentOffset.y = max(-insets.top, y)
    }

    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate, UIGestureRecognizerDelegate {
        var parent: TimelineCollection?
        var sideways: UIPanGestureRecognizer?
        let pinch = GridPinch()
        /// What the tiles in view were last drawn for.
        var applied: (metrics: GridTileMetrics, layoutKey: AnyHashable, contentKey: AnyHashable)?

        /// The page's zoom actions, and once a zoom from View Options has arrived at the level the page already shows,
        /// the tiles in view drawn at its size: the page has nothing new to tell the grid then.
        func zoomActions(_ actions: GridZoomActions, in view: UICollectionView) -> GridZoomActions {
            var wrapped = GridZoomActions(began: actions.began, wentBack: { [weak view] in
                // Tiles made for the level the pinch went toward are drawn for the level shown.
                guard let view else { return }
                view.reconfigureItems(at: view.indexPathsForVisibleItems.filter { $0.section == TimelineCollectionLayout.tileSection })
            }) { [weak self, weak view] level in
                actions.changed(level)
                guard let self, let view, let parent, parent.zoom.level == level,
                      let layout = view.collectionViewLayout as? TimelineCollectionLayout, layout.metrics == parent.metrics
                else { return }
                pinch.shows(level: level)
                layout.drawnSide = parent.metrics.side
                applied = (parent.metrics, parent.layoutKey, parent.contentKey)
                view.reconfigureItems(at: view.indexPathsForVisibleItems)
                scrollViewDidScroll(view)
            }
            wrapped.pastLast = actions.pastLast
            return wrapped
        }

        func numberOfSections(in collectionView: UICollectionView) -> Int { 5 }

        /// The counts are the layout's, which change only as the collection view is told (a reload of the labels, or
        /// of everything after `configure`), never the newest page's, which arrives first: a batch update checks every
        /// section's count against the one before it, and stops the app at one that changed untold.
        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            guard let layout = collectionView.collectionViewLayout as? TimelineCollectionLayout else { return 0 }
            switch section {
            case TimelineCollectionLayout.headerSection: return layout.hasHeader ? 1 : 0
            case TimelineCollectionLayout.headingSection: return layout.shape.flows ? 0 : layout.shape.monthCount
            case TimelineCollectionLayout.monthLabelSection: return layout.labels.months.count
            case TimelineCollectionLayout.yearLabelSection: return layout.labels.years.count
            default: return layout.shape.tileCount
            }
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            if indexPath.section == TimelineCollectionLayout.headerSection {
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: TimelineHeaderCell.identifier,
                                                              for: indexPath) as! TimelineHeaderCell
                if let header = parent?.header {
                    cell.show(header) { [weak self, weak collectionView] height in
                        if let collectionView { self?.headerMeasured(height, in: collectionView) }
                    }
                }
                return cell
            }
            if let kind = TimelineCollectionLayout.labelKind(of: indexPath.section) {
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: TimelineLabelCell.identifier,
                                                              for: indexPath) as! TimelineLabelCell
                let labels = (collectionView.collectionViewLayout as? TimelineCollectionLayout)?.labels.labels(kind) ?? []
                if labels.indices.contains(indexPath.item) { cell.show(labels[indexPath.item].text) }
                return cell
            }
            if indexPath.section == TimelineCollectionLayout.headingSection {
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: TimelineHeadingCell.identifier,
                                                              for: indexPath)
                if let parent {
                    let month = indexPath.item
                    cell.contentConfiguration = UIHostingConfiguration { parent.heading(month) }.margins(.all, 0)
                }
                return cell
            }
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: TimelineTileCell.identifier,
                                                          for: indexPath) as! TimelineTileCell
            if let parent {
                let index = indexPath.item
                // The level the tile is drawn for: the one a pinch is on its way to, or the one shown.
                let layout = collectionView.collectionViewLayout as? TimelineCollectionLayout
                let level = layout?.transition?.toLevel ?? layout?.level ?? parent.zoom.level
                if parent.zoom.isLight(level) {
                    cell.show(light: parent.lightTile(index))
                } else {
                    cell.show(hosted: UIHostingConfiguration { parent.tile(index) }.margins(.all, 0))
                }
            }
            return cell
        }

        /// The header drew itself at a new height: the layout makes room for it, the photos staying where they are, at
        /// the top, as far from the bottom of a grid anchored there, or under the bars where the grid was scrolled.
        func headerMeasured(_ height: CGFloat, in view: UICollectionView) {
            guard let layout = view.collectionViewLayout as? TimelineCollectionLayout, layout.hasHeader,
                  abs(height - layout.headerHeight) > 0.5 else { return }
            let insets = view.adjustedContentInset
            let atTop = view.contentOffset.y <= -insets.top + 0.5
            let anchored = (view as? TimelineCollectionView)?.anchoredAtBottom == true
            let fromBottom = view.contentSize.height + insets.bottom - view.contentOffset.y - view.bounds.height
            let change = height - layout.headerHeight
            layout.setHeaderHeight(height)
            view.layoutIfNeeded()
            if anchored {
                view.contentOffset.y = max(-insets.top, view.contentSize.height + insets.bottom - view.bounds.height - fromBottom)
            } else if !atTop {
                view.contentOffset.y += change
            }
        }

        // MARK: Light tiles' taps

        /// A tap of the grid's own, which takes a tap only on a light tile: the SwiftUI tiles have theirs, and the
        /// collection view's selection never hears of a tap inside SwiftUI's view.
        var lightTap: UITapGestureRecognizer?

        /// The light tile under a point of the content, by its index.
        private func lightTile(at point: CGPoint, in view: UICollectionView) -> Int? {
            guard let indexPath = view.indexPathForItem(at: point), indexPath.section == TimelineCollectionLayout.tileSection,
                  (view.cellForItem(at: indexPath) as? TimelineTileCell)?.isLight == true else { return nil }
            return indexPath.item
        }

        @objc func tapped(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? UICollectionView,
                  let index = lightTile(at: recognizer.location(in: view), in: view) else { return }
            parent?.tapTile(index)
        }

        // MARK: Scrolling, as ScrollGeometry and ScrollPhase said it

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let parent else { return }
            let insets = scrollView.adjustedContentInset
            let layout = (scrollView as? UICollectionView)?.collectionViewLayout as? TimelineCollectionLayout
            // The first photos' top: below the page's header and the first month's heading.
            let photosTop = layout.map { $0.headerHeight + ($0.rows.flows ? 0 : $0.rows.heading) } ?? 0
            let viewport = GridViewport(offset: scrollView.contentOffset.y, insetTop: insets.top,
                                        insetBottom: insets.bottom,
                                        containerHeight: scrollView.bounds.height - insets.top - insets.bottom,
                                        contentHeight: scrollView.contentSize.height, headerHeight: photosTop)
            scrollView.topEdgeEffect.isHidden = viewport.photosUnderBars
            scrollView.bottomEdgeEffect.isHidden = viewport.photosUnderBottomBars
            (scrollView as? TimelineCollectionView)?.tabBar(viewport: viewport)
            parent.onScroll(viewport)
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            parent?.onPhase(.interacting)
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            parent?.onPhase(decelerate ? .decelerating : .idle)
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            parent?.onPhase(.idle)
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            parent?.onPhase(.idle)
        }

        /// A tap on the status bar: a scroll animation the grid did not start.
        func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
            parent?.onPhase(.animating)
            return true
        }

        func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
            parent?.onPhase(.idle)
        }

        @objc func refreshed(_ control: UIRefreshControl) {
            guard let refresh = parent?.refresh else {
                control.endRefreshing()
                return
            }
            Task { @MainActor in
                await refresh()
                control.endRefreshing()
            }
        }

        // MARK: Selecting by a sideways drag

        @objc func dragged(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view as? UICollectionView,
                  let layout = view.collectionViewLayout as? TimelineCollectionLayout else { return }
            let point = recognizer.location(in: view)
            let location = CGPoint(x: point.x, y: point.y - layout.headerHeight)
            switch recognizer.state {
            case .began:
                let moved = recognizer.translation(in: view)
                parent?.onSidewaysDrag(.began(start: CGPoint(x: location.x - moved.x, y: location.y - moved.y),
                                              location: location))
            case .changed:
                parent?.onSidewaysDrag(.moved(location))
            case .ended, .cancelled, .failed:
                parent?.onSidewaysDrag(.ended)
            default:
                break
            }
        }

        /// It begins only when the finger first moves more across than up or down.
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === lightTap, let view = gestureRecognizer.view as? UICollectionView {
                return lightTile(at: gestureRecognizer.location(in: view), in: view) != nil
            }
            guard gestureRecognizer === sideways, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            gestureRecognizer === sideways
        }
    }
}

/// The collection view, which tells its window's view controller it is the page's scroll view, so the bars and the tab
/// bar follow its scrolling, as they follow a SwiftUI scroll view's; and which lands at its bottom the first time it has
/// content, where it is anchored there.
private final class TimelineCollectionView: UICollectionView {
    var anchoredAtBottom = false
    private var landedFirst = false
    /// The keys of a selection, which take the keyboard while it lasts (GridKeys).
    var keys: GridKeys? {
        didSet {
            if keys != nil { takeKeyboard() } else if oldValue != nil, isFirstResponder { resignFirstResponder() }
        }
    }

    override var canBecomeFirstResponder: Bool { keys != nil }

    /// Takes the keyboard, once the update in progress is over, unless a field is being typed in.
    private func takeKeyboard() {
        guard window != nil, !isFirstResponder else { return }
        Task { @MainActor [weak self] in
            guard let self, keys != nil, window != nil, !isFirstResponder,
                  !(UIResponder.firstResponder is UITextInput) else { return }
            becomeFirstResponder()
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        guard let keys else { return [] }
        var commands: [UIKeyCommand] = []
        if let favorite = keys.favorite {
            commands.append(command(".", [], favorite.title, #selector(favoriteSelection)))
        }
        if let archive = keys.archive {
            commands.append(command("l", .command, archive.title, #selector(archiveSelection)))
        }
        if let delete = keys.delete {
            commands.append(command(UIKeyCommand.inputDelete, .command, delete.title, #selector(deleteSelection)))
        }
        commands.append(command(UIKeyCommand.inputEscape, [], tr("Cancel",
                                                                 comment: "A button in a page's bar that stops choosing photos, letting go of those chosen."),
                                #selector(cancelSelecting)))
        return commands
    }

    private func command(_ input: String, _ modifiers: UIKeyModifierFlags, _ title: String,
                         _ action: Selector) -> UIKeyCommand {
        let command = UIKeyCommand(title: title, action: action, input: input, modifierFlags: modifiers)
        // Ahead of the system's own Esc.
        command.wantsPriorityOverSystemBehavior = true
        return command
    }

    @objc private func favoriteSelection() { keys?.favorite?.perform() }
    @objc private func archiveSelection() { keys?.archive?.perform() }
    @objc private func deleteSelection() { keys?.delete?.perform() }
    @objc private func cancelSelecting() { keys?.cancel() }

    /// The bars read this grid, up to the tab bar (BarContent).
    private let barContent = BarContent()

    /// Photos are under the tab bar: at the top on an iPad in a regular width, at the bottom otherwise (a phone, a
    /// large one turned on its side included, and an iPad's narrow window).
    func tabBar(viewport: GridViewport) {
        let atTop = traitCollection.userInterfaceIdiom == .pad && traitCollection.horizontalSizeClass == .regular
        barContent.tabBar(dark: atTop ? viewport.photosUnderBars : viewport.photosUnderBottomBars)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        barContent.moved(self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !landedFirst, contentSize.height > 0, bounds.height > 0 else { return }
        landedFirst = true
        if anchoredAtBottom {
            contentOffset.y = max(-adjustedContentInset.top, contentSize.height + adjustedContentInset.bottom - bounds.height)
        }
    }
}

/// A tile's cell: always the layout's size, so it never measures its SwiftUI content. At the dense levels it draws
/// the photo's thumbnail in a layer of its own instead (TimelineLightTile), its content holding no configuration.
private final class TimelineTileCell: UICollectionViewCell {
    static let identifier = "tile"

    /// The light tile's picture, over the cell's content.
    private let picture = UIView()
    /// A light tile selected: tinted with the accent colour.
    private let selection = CALayer()
    private var loading: Task<Void, Never>?
    /// The photo the light tile shows, and where its anchor for the viewer is kept.
    private var shownID: String?
    private weak var sources: ViewerZoomSources?
    private(set) var isLight = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.isHidden = true
        picture.isUserInteractionEnabled = false
        picture.clipsToBounds = true
        picture.frame = bounds
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        selection.isHidden = true
        picture.layer.addSublayer(selection)
        addSubview(picture)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        selection.frame = picture.bounds
        CATransaction.commit()
    }

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        attributes
    }

    /// A tile drawn by SwiftUI, at the levels that show a photo's marks.
    func show(hosted configuration: UIContentConfiguration) {
        clearLight()
        contentConfiguration = configuration
    }

    /// A light tile: what is at hand at once, its ThumbHash and then its thumbnail as they come.
    func show(light tile: TimelineLightTile) {
        if contentConfiguration != nil { contentConfiguration = nil }
        isLight = true
        loading?.cancel()
        loading = nil
        if let shownID, shownID != tile.id { sources?.unregister(picture, for: shownID) }
        shownID = tile.id
        picture.isHidden = false
        draw(tile.atHand, fitsWhole: tile.fitsWhole)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        selection.backgroundColor = tintColor.withAlphaComponent(0.45).cgColor
        selection.isHidden = !(tile.isSelecting && tile.isSelected)
        CATransaction.commit()
        if let id = tile.id, let sources = tile.sources {
            sources.register(picture, for: id)
            self.sources = sources
        }
        isAccessibilityElement = tile.id != nil
        accessibilityIdentifier = tile.id.map { "photo-" + $0 }
        accessibilityLabel = tile.label
        accessibilityTraits = tile.isSelecting && tile.isSelected ? [.button, .selected] : .button
        tile.appeared()
        let hash = tile.atHand == nil ? tile.thumbhash : nil
        guard tile.load != nil || hash != nil else { return }
        let id = tile.id
        loading = Task { @MainActor [weak self] in
            if let hash, let decoded = await ThumbHash.placeholder(base64: hash) {
                guard !Task.isCancelled, let self, self.shownID == id else { return }
                draw(decoded, fitsWhole: tile.fitsWhole)
            }
            guard let load = tile.load, let image = await load(), !Task.isCancelled, let self, self.shownID == id
            else { return }
            draw(image, fitsWhole: tile.fitsWhole)
        }
    }

    private func draw(_ image: CGImage?, fitsWhole: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.layer.contents = image
        picture.layer.contentsGravity = fitsWhole ? .resizeAspect : .resizeAspectFill
        picture.backgroundColor = image == nil ? .quaternarySystemFill : .clear
        CATransaction.commit()
    }

    private func clearLight() {
        guard isLight else { return }
        isLight = false
        loading?.cancel()
        loading = nil
        if let shownID { sources?.unregister(picture, for: shownID) }
        shownID = nil
        picture.isHidden = true
        picture.layer.contents = nil
        isAccessibilityElement = false
        accessibilityIdentifier = nil
        accessibilityLabel = nil
    }
}

/// A month's heading, with Month Headings: always the layout's size, as a tile's cell is.
private final class TimelineHeadingCell: UICollectionViewCell {
    static let identifier = "heading"

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        attributes
    }
}

/// The page's header above the tiles: as tall as it draws itself at the grid's width, which it tells the layout
/// (`measured`) as it changes, its details loading, rather than UIKit measuring the cell, which misses it growing.
private final class TimelineHeaderCell: UICollectionViewCell {
    static let identifier = "header"

    func show(_ header: AnyView, measured: @escaping @MainActor (CGFloat) -> Void) {
        contentConfiguration = UIHostingConfiguration {
            header
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    // Not inside the layout pass the measuring happens in.
                    Task { @MainActor in measured(height) }
                }
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .margins(.all, 0)
    }

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        attributes
    }
}

/// The photo grid's zoom levels, for its pinch: the level shown, each level's tiles (nil past the last either way), and
/// what to tell the grid.
struct TimelineZoom {
    let level: Int
    let metrics: (Int) -> GridTileMetrics?
    /// The dense levels, whose tiles are light (TimelineLightTile) and whose months run on without Month Headings.
    let isLight: (Int) -> Bool
    /// The labels a level shows: months at the second-densest, years at the densest.
    let labels: (Int) -> TimelineLabels.Kind?
    let actions: GridZoomActions
}

/// A tile at the dense levels, which its cell draws in a layer rather than SwiftUI (TimelineTileCell), as the Mac's grid
/// draws its tiles: about 2,000 show at once at the densest. It shows the photo's thumbnail decoded at about the tile's
/// size, what is at hand until it comes, and the selection; a tap opens or chooses its photo (TimelineGrid), its
/// picture is the viewer's anchor, and to UI tests and VoiceOver it is a photo as a SwiftUI tile is. The long press's
/// menu and dragging out are the larger tiles'.
struct TimelineLightTile {
    /// The pixels of the thumbnail's longer side: a dense tile's on a 3x screen, 28 points, or an iPad's 44 at 2x.
    static let pixels = 96

    /// Immich's photo, for the viewer's flight and UI tests; none for a photo not read yet or one on its way.
    var id: String?
    var label: String?
    var isSelected = false
    var isSelecting = false
    var fitsWhole = false
    /// The picture already in memory, shown from the tile's first frame.
    var atHand: CGImage?
    /// The photo's ThumbHash, decoded while the thumbnail loads where nothing is at hand.
    var thumbhash: String?
    /// Loads the thumbnail, where what is at hand is not it.
    var load: (@MainActor () async -> CGImage?)?
    var sources: ViewerZoomSources?
    /// The tile came into view: its month's photos are read.
    var appeared: () -> Void = {}
}

/// Where everything in the grid's collection view goes: the header at the top, as tall as it draws itself, then the
/// tiles in rows of `metrics.columns`, each row `metrics.pitch` below the last, flowing on from month to month or with
/// Month Headings each month under its heading (TimelineRows); worked out for what is asked, never stored for every
/// tile. While a pinch goes between two levels, each tile and heading is on its way between its places at both.
final class TimelineCollectionLayout: UICollectionViewLayout, PinchZoomLayout {
    static let headerSection = 0
    static let tileSection = 1
    static let headingSection = 2
    static let monthLabelSection = 3
    static let yearLabelSection = 4

    static func labelKind(of section: Int) -> TimelineLabels.Kind? {
        section == monthLabelSection ? .months : section == yearLabelSection ? .years : nil
    }

    private(set) var metrics = GridTileMetrics(columns: 1, width: 1, spacing: 0)
    /// The zoom level `metrics` are, and each level's tiles.
    private(set) var level = 0
    var levelMetrics: (Int) -> GridTileMetrics? = { _ in nil }
    /// The levels whose months run on without Month Headings (the dense ones), and the labels each shows.
    var levelFlows: (Int) -> Bool = { _ in false }
    var levelLabels: (Int) -> TimelineLabels.Kind? = { _ in nil }
    var labels = TimelineLabels() {
        didSet { labelFramesByLevel = [:] }
    }
    /// Each level's labels where they show, those too near the one before left out, worked out as they are asked for.
    private var labelFramesByLevel: [Int: [(item: Int, frame: CGRect)]] = [:]
    /// The months and their tiles, whatever the level.
    private(set) var shape = TimelineShape()
    private(set) var hasHeader = false
    /// The header's height, as it last drew itself; a guess until it has.
    private(set) var headerHeight: CGFloat = 0
    /// Each level's rows, worked out as they are asked for, and again for other metrics (the grid's width changed).
    private var rowsByLevel: [Int: TimelineRows] = [:]

    var tileCount: Int { shape.tileCount }

    func setHeaderHeight(_ height: CGFloat) {
        headerHeight = height
        invalidateLayout()
    }

    /// The side the tiles' views are drawn at: a tile shown at another size (on a pinch's way, or at a level the grid
    /// has not yet drawn its tiles at) keeps it, scaled, so its view is not drawn again on the way.
    var drawnSide: CGFloat = 1 {
        didSet { if drawnSide != oldValue { invalidateLayout() } }
    }
    var transition: GridZoomTransition? {
        didSet { invalidateLayout() }
    }

    func configure(level: Int, metrics: GridTileMetrics, shape: TimelineShape, hasHeader: Bool) {
        self.level = level
        self.metrics = metrics
        self.shape = shape
        rowsByLevel = [:]
        labelFramesByLevel = [:]
        if hasHeader != self.hasHeader { headerHeight = hasHeader ? 44 : 0 }
        self.hasHeader = hasHeader
        transition = nil
    }

    func zoomed(toLevel level: Int) {
        guard let metrics = levelMetrics(level) else { return }
        self.level = level
        self.metrics = metrics
        transition = nil
    }

    func pitch(atLevel level: Int) -> CGFloat? {
        level == self.level ? metrics.pitch : levelMetrics(level)?.pitch
    }

    /// The rows at a level: the level shown's, or another's for a pinch.
    func rows(atLevel level: Int) -> TimelineRows {
        let metrics = level == self.level ? metrics : levelMetrics(level) ?? metrics
        // Month Headings' rows give way to the labels at the dense levels.
        let shape = levelFlows(level) ? TimelineShape(tileCount: shape.tileCount) : shape
        if let known = rowsByLevel[level], known.metrics == metrics, known.shape == shape { return known }
        let rows = TimelineRows(shape: shape, metrics: metrics)
        rowsByLevel[level] = rows
        labelFramesByLevel[level] = nil
        return rows
    }

    /// A level's labels where they show, in the content: at the grid's leading margin, centred on the row their month
    /// or year starts in, each at least a little below the one before, or left out.
    func labelFrames(atLevel level: Int) -> [(item: Int, frame: CGRect)] {
        let rows = rows(atLevel: level)
        if let known = labelFramesByLevel[level] { return known }
        var frames: [(item: Int, frame: CGRect)] = []
        if let kind = levelLabels(level) {
            var lowest = -CGFloat.infinity
            for (item, label) in labels.labels(kind).enumerated() where label.start < rows.shape.tileCount {
                let tile = rows.tileFrame(label.start)
                let top = headerHeight + tile.midY - label.size.height / 2
                guard top >= lowest + TimelineLabels.gap else { continue }
                frames.append((item, CGRect(origin: CGPoint(x: TimelineLabels.margin, y: top), size: label.size)))
                lowest = top + label.size.height
            }
        }
        labelFramesByLevel[level] = frames
        return frames
    }

    /// The level shown's rows.
    var rows: TimelineRows { rows(atLevel: level) }

    func frame(of item: IndexPath, atLevel level: Int) -> CGRect {
        let rows = rows(atLevel: level)
        if item.section == Self.headingSection {
            return (rows.headingFrame(item.item) ?? .zero).offsetBy(dx: 0, dy: headerHeight)
        }
        return rows.tileFrame(item.item).offsetBy(dx: 0, dy: headerHeight)
    }

    func contentHeight(atLevel level: Int) -> CGFloat {
        headerHeight + rows(atLevel: level).height
    }

    /// The level a pinch is on its way to.
    private var nextLevel: Int? {
        transition.flatMap { levelMetrics($0.toLevel) == nil ? nil : $0.toLevel }
    }

    /// The top of a row of tiles, in the content.
    func rowTop(_ row: Int) -> CGFloat { headerHeight + rows.rowTop(row) }

    /// The tile at a point of the content, the nearest where the point is between tiles, past the last or in a
    /// month's heading (its month's first row), and how far down it the point is (0 its top, 1 its bottom); none on the
    /// header.
    func anchor(at point: CGPoint) -> (item: IndexPath, fraction: CGFloat)? {
        guard point.y >= headerHeight else { return nil }
        let rows = rows
        guard let index = rows.nearestTile(at: CGPoint(x: point.x, y: point.y - headerHeight)) else { return nil }
        let frame = rows.tileFrame(index).offsetBy(dx: 0, dy: headerHeight)
        return (IndexPath(item: index, section: Self.tileSection), min(max((point.y - frame.minY) / metrics.side, 0), 1))
    }

    override var collectionViewContentSize: CGSize {
        CGSize(width: collectionView?.bounds.width ?? 0, height: contentHeight(atLevel: level))
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        var found: [UICollectionViewLayoutAttributes] = []
        if hasHeader, let header = headerAttributes(), header.frame.intersects(rect) { found.append(header) }
        guard tileCount > 0 else { return found }
        guard let transition, let next = nextLevel else {
            let rows = rows
            for label in labelFrames(atLevel: level) where label.frame.intersects(rect) {
                found.append(labelAttributes(label.item, kind: levelLabels(level), frame: label.frame))
            }
            if let headings = rows.headings(from: rect.minY - headerHeight, to: rect.maxY - headerHeight) {
                for month in headings { found.append(headingAttributes(month)) }
            }
            guard let tiles = rows.tiles(from: rect.minY - headerHeight, to: rect.maxY - headerHeight) else { return found }
            for index in tiles { found.append(tileAttributes(index)) }
            return found
        }
        // The next level's tiles, headings and labels that show in the rectangle, from where they are at the next level.
        let (top, bottom) = transition.nextContent(of: rect)
        let rows = rows(atLevel: next)
        for label in labelFrames(atLevel: next) where label.frame.maxY >= top && label.frame.minY <= bottom {
            let shown = transition.shown(nextContent: label.frame)
            if shown.intersects(rect) {
                found.append(labelAttributes(label.item, kind: levelLabels(next), frame: label.frame, shown: shown))
            }
        }
        if let headings = rows.headings(from: top - headerHeight, to: bottom - headerHeight) {
            for month in headings {
                let shown = headingAttributes(month)
                if shown.frame.intersects(rect) { found.append(shown) }
            }
        }
        guard let tiles = rows.tiles(from: top - headerHeight, to: bottom - headerHeight) else { return found }
        for index in tiles {
            let frame = shownFrame(index)
            if frame.intersects(rect) { found.append(tileAttributes(index, shown: frame)) }
        }
        return found
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        switch indexPath.section {
        case Self.headerSection:
            return hasHeader ? headerAttributes() : nil
        case Self.headingSection:
            return !shape.flows && indexPath.item < shape.monthCount ? headingAttributes(indexPath.item) : nil
        case Self.monthLabelSection, Self.yearLabelSection:
            // A label the level does not show: where it would be, hidden.
            let kind = Self.labelKind(of: indexPath.section)
            let shown = levelLabels(level) == kind ? labelFrames(atLevel: level).first(where: { $0.item == indexPath.item }) : nil
            let attributes = labelAttributes(indexPath.item, kind: kind, frame: shown?.frame ?? .zero)
            attributes.isHidden = shown == nil
            return attributes
        default:
            guard indexPath.item < tileCount else { return nil }
            return tileAttributes(indexPath.item)
        }
    }

    /// Where a tile shows: its place, or on a pinch's way, its place at the next level where the grid shows it.
    private func shownFrame(_ index: Int) -> CGRect {
        let item = IndexPath(item: index, section: Self.tileSection)
        guard let transition, let next = nextLevel else { return frame(of: item, atLevel: level) }
        return transition.shown(nextContent: frame(of: item, atLevel: next))
    }

    /// A tile shown at `frame`, at the size its view was drawn at, scaled to the size it shows.
    /// Where tiles touch (the dense levels), their edges are on the screen's pixels, so no hairline of the background
    /// shows between them where an edge falls inside a pixel.
    private func tileAttributes(_ index: Int, shown: CGRect? = nil) -> UICollectionViewLayoutAttributes {
        let natural = shown ?? shownFrame(index)
        let touching = ((nextLevel.flatMap { levelMetrics($0) }) ?? metrics).spacing == 0
        let frame = touching ? pixelAligned(natural) : natural
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: index, section: Self.tileSection))
        if touching, transition == nil {
            // Light tiles, which are not drawn at a size: a scaled one leaves a hairline at its edges.
            attributes.frame = frame
            return attributes
        }
        attributes.size = CGSize(width: drawnSide, height: drawnSide)
        attributes.center = CGPoint(x: frame.midX, y: frame.midY)
        if abs(frame.width - drawnSide) > 0.01 || abs(frame.height - drawnSide) > 0.01 {
            attributes.transform = CGAffineTransform(scaleX: frame.width / drawnSide, y: frame.height / drawnSide)
        }
        if transition != nil { attributes.zIndex = GridPinch.cellDepth }
        return attributes
    }

    private func pixelAligned(_ frame: CGRect) -> CGRect {
        let scale = max(1, collectionView?.traitCollection.displayScale ?? 1)
        let align = { (value: CGFloat) in (value * scale).rounded() / scale }
        let minX = align(frame.minX), minY = align(frame.minY)
        return CGRect(x: minX, y: minY, width: max(1 / scale, align(frame.maxX) - minX),
                      height: max(1 / scale, align(frame.maxY) - minY))
    }

    /// A month's heading at its place; on a pinch's way at its place at the next level where the grid shows it, at
    /// its own size scaled with the tiles, as the card pages' headers go, and over them.
    private func headingAttributes(_ month: Int) -> UICollectionViewLayoutAttributes {
        let item = IndexPath(item: month, section: Self.headingSection)
        let attributes = UICollectionViewLayoutAttributes(forCellWith: item)
        guard let transition, let next = nextLevel else {
            attributes.frame = frame(of: item, atLevel: level)
            return attributes
        }
        let natural = frame(of: item, atLevel: next)
        let shown = transition.shown(nextContent: natural)
        attributes.size = natural.size
        attributes.center = CGPoint(x: shown.midX, y: shown.midY)
        if natural.width > 0 {
            let scale = shown.width / natural.width
            attributes.transform = CGAffineTransform(scaleX: scale, y: scale)
        }
        attributes.zIndex = GridPinch.headerDepth
        return attributes
    }

    /// A label at its place over the tiles; on a pinch's way at its place at the next level where the grid shows it, at
    /// its own size scaled with the tiles, as the headings go.
    private func labelAttributes(_ item: Int, kind: TimelineLabels.Kind?, frame: CGRect,
                                 shown: CGRect? = nil) -> UICollectionViewLayoutAttributes {
        let section = kind == .years ? Self.yearLabelSection : Self.monthLabelSection
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: item, section: section))
        guard let shown, frame.width > 0 else {
            attributes.frame = frame
            attributes.zIndex = 1
            return attributes
        }
        attributes.size = frame.size
        attributes.center = CGPoint(x: shown.midX, y: shown.midY)
        let scale = shown.width / frame.width
        attributes.transform = CGAffineTransform(scaleX: scale, y: scale)
        attributes.zIndex = GridPinch.headerDepth
        return attributes
    }

    private func headerAttributes() -> UICollectionViewLayoutAttributes? {
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: Self.headerSection))
        // On a pinch's way, the header goes from its place to its place at the next level, at its own size, over the
        // tiles.
        let top = transition.map { $0.progress * ($0.fromOffset - $0.toOffset) } ?? 0
        attributes.frame = CGRect(x: 0, y: top, width: collectionView?.bounds.width ?? 0, height: max(1, headerHeight))
        if transition != nil { attributes.zIndex = GridPinch.headerDepth }
        return attributes
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }
}

/// A selection's keys on a hardware keyboard, as the Mac's grid has them: "." favorites or unfavorites the photos
/// selected, ⌘L archives or unarchives them, ⌘⌫ deletes them (asking first, as the bar's Delete does) and Esc ends
/// selecting, as Cancel does; ⌘A is Select All's own (AssetGridPage). Each where it applies to the photos selected.
struct GridKeys {
    struct Action {
        let title: String
        let perform: @MainActor () -> Void
    }

    var favorite: Action?
    var archive: Action?
    var delete: Action?
    let cancel: @MainActor () -> Void
}
