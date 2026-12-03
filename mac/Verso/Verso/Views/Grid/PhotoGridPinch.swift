// The pinch of the Mac's photo grid, as the iPhone's grid pinches (ios/Verso/Grid/GridPinch.swift) and Photos' does:
// the grid stays one grid of squares, which scales with the fingers about the photo under them, and each square fades
// from what it shows at the level shown to what it shows at the next. The two levels' squares are made the same size
// and laid on each other at the photo under the fingers (GridZoomTransition, which both apps compile). The next level's
// tiles are the grid's own, its scroll view magnified to lie where they show; over them, a picture of the level shown,
// a second collection view of the tiles in view (`PhotoGridPicture`), magnified with them and fading, so the months'
// headers keep their glass on the way. The levels go by the fingers' movement, each a step of the same movement, the
// iPhone's (`GridPinch.levelStep`), and one pinch goes on through as many levels as the fingers cover, three at the
// most. Let go, the grid
// finishes the way or goes back, from where it is and as fast as the fingers were going, as Photos for Mac's zoom
// settles (GridZoomSettle.mac). ⌘+ and ⌘− make the same motion a level at a time, about the photo selected in view or
// the middle of the view. Nothing slides and nothing fades in as it loads: the motion is the fingers', or the keys'.
// ARCHITECTURE.md, "Pinching between sizes".

import AppKit
import QuartzCore

/// What a pinch moves: the grid at the levels it goes between.
@MainActor protocol PhotoGridZoomStage: AnyObject {
    /// The level the grid shows at rest.
    var shownLevel: GridLevel { get }
    /// The level past `level` in the direction of `step` (1 smaller tiles, -1 larger) that the grid offers; nil past
    /// the last.
    func level(beyond level: GridLevel, step: Int) -> GridLevel?
    func pitch(forLevel level: GridLevel) -> CGFloat
    /// The photo at a point of the content, the nearest where the point is between photos, and how far down it the
    /// point is; none on the page's header.
    func anchor(at point: CGPoint) -> (place: PhotoGridGeometry.Place, fraction: CGFloat)?
    func frame(of place: PhotoGridGeometry.Place, forLevel level: GridLevel) -> CGRect
    func contentHeight(forLevel level: GridLevel) -> CGFloat
    /// The content's height at the view's top, the view's height and the bars over it.
    var offset: CGFloat { get }
    var viewHeight: CGFloat { get }
    var topInset: CGFloat { get }
    /// Sets out toward `level`: the grid at that level, under a picture of the level shown (taken unless kept).
    func setOut(toward level: GridLevel, _ transition: GridZoomTransition, keepingPicture: Bool)
    func show(_ transition: GridZoomTransition)
    /// The grid at the level it was on its way to, at rest.
    func arrive(at level: GridLevel, _ transition: GridZoomTransition)
    /// The grid back at the level shown, at rest.
    func goBack(to level: GridLevel, _ transition: GridZoomTransition)
    /// The pinch is over, and the grid moves as it is told again.
    func zoomEnded()
}

@MainActor final class PhotoGridPinch: NSObject {
    weak var stage: PhotoGridZoomStage?
    /// The view whose display paces the settling.
    weak var view: NSView?

    /// The level a pinch settled on, until the page shows it.
    private(set) var settledLevel: GridLevel?
    /// From the fingers' touch, or a key's step, to the end of the settling: the grid neither scrolls nor follows its
    /// page meanwhile.
    private(set) var isActive = false
    private var transition: GridZoomTransition?
    /// The level the grid is on its way to.
    private var target: GridLevel?
    /// Where the grid rests at the level shown: the content's height at the view's top.
    private var restingOffset: CGFloat?
    private var hasPicture = false
    private var baseScale: CGFloat = 1
    /// The fingers' scale since they touched.
    private var fingersScale: CGFloat = 1
    /// Recent scales, for how fast the fingers were going as they let go.
    private var samples: [(time: TimeInterval, scale: CGFloat)] = []
    /// Where the fingers are, on the view (not its content).
    private var fingers: CGPoint = .zero
    /// The photo under the fingers as the pinch began, and how far down it they were: the same photo through every
    /// level one pinch goes through.
    private(set) var held: (place: PhotoGridGeometry.Place, fraction: CGFloat)?
    /// Set when the grid was laid out anew under a pinch: the fingers are not followed until they lift.
    private var abandoned = false
    private var settle: GridZoomSettle?
    private var displayLink: CADisplayLink?
    /// A step of the keys (⌘+, ⌘−, the toolbar's − and +) is under way, rather than a pinch: its level is the page's
    /// already, kept as it asked.
    private(set) var byKeys = false
    /// The levels this pinch has gone, for `mostLevels`.
    private var levelsGone = 0

    /// How far the fingers move, in proportion, from one level to the next: the same at every level, however far apart
    /// the levels' sizes lie (9 to 27 a row is three times the size). As a natural logarithm of their spread, which the
    /// trackpad's magnify events give as each event's change, multiplied up from the touch: 0.55 is some 73% wider or
    /// 42% closer, so a natural pinch goes about two levels. The iPhone's (`GridPinch`), as its pinch was tuned.
    static let levelStep: CGFloat = 0.55
    /// How far into a level's step the fingers lift for the grid to go on to it rather than back: a third, some 20%
    /// wider or 17% closer, so one level needs only a light pinch, as Photos' does.
    static let commitsInto: CGFloat = 0.35
    /// The most levels one pinch goes, however far the fingers go, counted from its start: past it they give a little
    /// and no more.
    static let mostLevels = 3
    /// How fast the fingers move, in proportion a second, for a flick to go to the next level however little it moved.
    static let flicksAt: CGFloat = 0.8

    /// The page shows `level`: a level the pinch settled on is no longer ahead of it.
    func shows(level: GridLevel) {
        if settledLevel == level { settledLevel = nil }
    }

    /// The grid has to be laid out anew (its width changed): a pinch under way goes back to the level shown at once,
    /// and the fingers are not followed until they lift.
    func abandon() {
        guard isActive else { return }
        stopSettling()
        if let transition, let stage { stage.goBack(to: stage.shownLevel, transition) }
        transition = nil
        target = nil
        held = nil
        hasPicture = false
        abandoned = true
        release()
    }

    /// Zooms to `level`, the next one, in the motion a pinch lets go in, as ⌘+ and ⌘− do: holding `anchor` (a photo and
    /// how far down it) at `point` of the view, or the photo at that point; false while a pinch is under way.
    @discardableResult
    func zoom(to level: GridLevel, holding anchor: (place: PhotoGridGeometry.Place, fraction: CGFloat)?, at point: CGPoint) -> Bool {
        guard !isActive, settledLevel == nil, let stage, level != stage.shownLevel else { return false }
        fingers = point
        held = anchor
        isActive = true
        byKeys = true
        restingOffset = stage.offset
        target = level
        setOut(toward: level)
        startSettling(GridZoomSettle.mac(from: 0, to: 1, velocity: 0, start: CACurrentMediaTime()))
        return true
    }

    // MARK: The fingers

    /// A magnify event at a point of the view.
    func magnify(_ event: NSEvent, at point: CGPoint) {
        guard let stage else { return }
        switch event.phase {
        case .began:
            abandoned = false
            byKeys = false
            fingers = point
            fingersScale = 1
            samples = []
            if let transition, settle != nil {
                // Caught while settling: the pinch goes on from where the grid is, the fingers' spread now standing for
                // where it is on the way, in steps of theirs.
                stopSettling()
                baseScale = exp(-transition.progress * Self.levelStep * (transition.ratio > 1 ? 1 : -1))
            } else {
                target = nil
                held = nil
                baseScale = 1
                levelsGone = 0
                restingOffset = stage.offset
            }
            isActive = true
        case .changed:
            guard isActive, !abandoned else { return }
            fingers = point
            fingersScale *= 1 + event.magnification
            samples.append((event.timestamp, fingersScale))
            samples.removeAll { event.timestamp - $0.time > 0.1 }
            follow(scale: fingersScale / baseScale)
        case .ended, .cancelled:
            guard isActive else { return }
            guard !abandoned else {
                abandoned = false
                release()
                return
            }
            letGo(scale: fingersScale / baseScale, velocity: velocity / baseScale, cancelled: event.phase == .cancelled)
        default:
            break
        }
    }

    /// How fast the fingers' scale was changing, a second, over the last moment.
    private var velocity: CGFloat {
        guard let first = samples.first, let last = samples.last, last.time - first.time > 0.008 else { return 0 }
        return (last.scale - first.scale) / CGFloat(last.time - first.time)
    }

    /// The grid as far on toward the next level as the fingers are, at `scale` of their spread since it set out: a
    /// step of theirs a level (`levelStep`), going on through as many levels as they cover, up to `mostLevels`.
    private func follow(scale: CGFloat) {
        guard let stage, scale.isFinite, scale > 0 else { return }
        // Closing the fingers zooms out: more, smaller photos.
        let step = scale < 1 ? 1 : -1
        let shown = stage.shownLevel
        guard abs(scale - 1) > 0.001, let next = stage.level(beyond: shown, step: step) else {
            if var transition {
                transition.progress = 0
                self.transition = transition
                stage.show(transition)
            }
            return
        }
        if target != next {
            target = next
            setOut(toward: next)
        }
        let toward: CGFloat = step == 1 ? -1 : 1
        let progress = log(scale) * toward / Self.levelStep
        let reached = exp(Self.levelStep * toward)
        if progress >= 1, levelsGone + 1 < Self.mostLevels, stage.level(beyond: next, step: step) != nil {
            levelsGone += 1
            // On past this level: it is the grid's now, and the grid sets out from it toward the one after.
            arrive()
            baseScale *= reached
            follow(scale: scale / reached)
            return
        }
        transition?.progress = GridZoomSettle.given(progress)
        if let transition { stage.show(transition) }
    }

    /// The grid sets out from the level shown toward `level`, the next level keeping the photo under the fingers under
    /// them, and a picture of the level shown taken to lie over it, unless one is there already (the fingers turned
    /// back toward the other level).
    private func setOut(toward level: GridLevel) {
        guard let stage else { return }
        let shown = stage.shownLevel
        let from = restingOffset ?? stage.offset
        let point = CGPoint(x: fingers.x, y: fingers.y + from)
        var to = from
        var fromAnchor = fingers
        var toAnchor = fingers
        let lowest = -stage.topInset
        let highest = max(lowest, stage.contentHeight(forLevel: level) - stage.viewHeight)
        if let anchor = held ?? stage.anchor(at: point) {
            held = anchor
            let here = stage.frame(of: anchor.place, forLevel: shown)
            let there = stage.frame(of: anchor.place, forLevel: level)
            // Where the content is shorter than the view, its top stays.
            to = min(max(there.minY + anchor.fraction * there.height - fingers.y, lowest), highest)
            fromAnchor = CGPoint(x: here.midX, y: here.midY - from)
            toAnchor = CGPoint(x: there.midX, y: there.midY - to)
        } else {
            to = min(max(from, lowest), highest)
        }
        let order = MacGridZoom.all
        let transition = GridZoomTransition(fromLevel: order.firstIndex(of: shown) ?? 0, toLevel: order.firstIndex(of: level) ?? 0,
                                            fromPitch: stage.pitch(forLevel: shown), toPitch: stage.pitch(forLevel: level),
                                            fromOffset: from, toOffset: to, fromAnchor: fromAnchor, toAnchor: toAnchor,
                                            progress: 0)
        self.transition = transition
        stage.setOut(toward: level, transition, keepingPicture: hasPicture)
        hasPicture = true
    }

    /// The grid is at the level it was on its way to.
    private func arrive() {
        guard let stage, let transition, let target else { return }
        // A pinch's level is the page's to keep; a key's step is the page's already.
        if !byKeys { settledLevel = target }
        stage.arrive(at: target, transition)
        hasPicture = false
        restingOffset = transition.toOffset
        self.transition = nil
        self.target = nil
    }

    // MARK: Letting go

    /// The fingers lift at `scale` of their spread since the grid set out toward the next level: on to it a third into
    /// its step or flicked that way, else back, finishing from where it is in one motion.
    private func letGo(scale: CGFloat, velocity scaleVelocity: CGFloat, cancelled: Bool) {
        guard let transition else {
            release()
            return
        }
        let way: CGFloat = transition.ratio > 1 ? 1 : -1
        let moved = log(max(scale, 0.01)) * way
        let flick = scaleVelocity / max(scale, 0.01) * way
        let finishes = !cancelled && moved > 0
            && (transition.progress >= Self.commitsInto || flick >= Self.flicksAt)
        let velocity = min(max(flick / Self.levelStep, -8), 8)
        startSettling(GridZoomSettle.mac(from: transition.progress, to: finishes ? 1 : 0, velocity: velocity,
                                         start: CACurrentMediaTime()))
    }

    private func startSettling(_ settle: GridZoomSettle) {
        self.settle = settle
        guard let view else {
            // No display to pace it: straight to where it goes.
            finishSettling(settle)
            return
        }
        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let settle, var transition, let stage else {
            stopSettling()
            release()
            return
        }
        let now = settle.progress(at: link.targetTimestamp)
        if now.done {
            finishSettling(settle)
            return
        }
        transition.progress = now.progress
        self.transition = transition
        stage.show(transition)
    }

    private func finishSettling(_ settle: GridZoomSettle) {
        stopSettling()
        if settle.to == 1 { arrive() } else { goBack() }
        release()
    }

    /// The grid back at the level shown, as its picture shows it, and the picture gone.
    private func goBack() {
        if let transition, let stage { stage.goBack(to: stage.shownLevel, transition) }
        transition = nil
        target = nil
        hasPicture = false
    }

    private func stopSettling() {
        displayLink?.invalidate()
        displayLink = nil
        settle = nil
    }

    /// The grid follows its page again.
    private func release() {
        isActive = false
        byKeys = false
        restingOffset = nil
        stage?.zoomEnded()
    }
}

/// The scroll view's clip view, which a pinch moves to any place, past the content's edges too, while it magnifies
/// the grid.
final class PhotoGridClipView: NSClipView {
    var movesFreely = false

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        movesFreely ? proposedBounds : super.constrainBoundsRect(proposedBounds)
    }
}

/// The picture of the size shown, while a pinch is under way: a collection view of the tiles in view at the size
/// shown, the months' headers and the page's with them, on the page's background, magnified as the grid's squares go
/// and fading. It takes no clicks.
@MainActor final class PhotoGridPicture {
    let scrollView = PhotoGridPictureScrollView()
    private let clipView = PhotoGridClipView()
    let collectionView = NSCollectionView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    let layout = PhotoGridLayout()
    private let backdrop = PhotoGridBackdrop()
    /// The tiles in view at the dense levels, which are layers rather than items.
    private let denseTiles = PhotoGridDenseTiles(frame: .zero)

    init(source: NSCollectionViewDataSource & NSCollectionViewDelegate) {
        clipView.movesFreely = true
        scrollView.contentView = clipView
        collectionView.collectionViewLayout = layout
        collectionView.dataSource = source
        collectionView.delegate = source
        collectionView.isSelectable = false
        collectionView.backgroundColors = [.clear]
        collectionView.register(PhotoGridTileItem.self, forItemWithIdentifier: PhotoGridTileItem.identifier)
        collectionView.register(PhotoGridMonthHeader.self, forSupplementaryViewOfKind: PhotoGridLayout.monthHeaderKind,
                                withIdentifier: PhotoGridMonthHeader.identifier)
        collectionView.register(PhotoGridMonthLabel.self, forSupplementaryViewOfKind: PhotoGridLayout.monthLabelKind,
                                withIdentifier: PhotoGridMonthLabel.identifier)
        collectionView.register(PhotoGridPageHeader.self, forSupplementaryViewOfKind: PhotoGridLayout.pageHeaderKind,
                                withIdentifier: PhotoGridPageHeader.identifier)
        scrollView.documentView = collectionView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.minMagnification = 0.05
        scrollView.maxMagnification = 20
        scrollView.isHidden = true
        collectionView.addSubview(backdrop)
        collectionView.addSubview(denseTiles)
    }

    /// The dense levels' tiles of the view taken, or none at the other levels.
    func showDense(_ content: PhotoGridDenseTiles.Content?) {
        denseTiles.frame = collectionView.bounds
        denseTiles.layer?.zPosition = -0.5
        denseTiles.show(content, in: layout.limit ?? collectionView.bounds)
    }

    /// The grid as it shows at rest: these months at this size and width, the view's top at `offset`.
    func take(_ inputs: PhotoGridGeometry.Inputs, hasPageHeader: Bool, width: CGFloat, topInset: CGFloat, offset: CGFloat,
              viewHeight: CGFloat) {
        layout.fixedWidth = width
        layout.hasPageHeader = hasPageHeader
        layout.inputs = inputs
        layout.topInset = topInset
        layout.frozenTop = offset + topInset
        let rect = CGRect(x: 0, y: offset, width: width, height: viewHeight)
        layout.limit = rect
        layout.invalidateLayout()
        collectionView.setFrameSize(NSSize(width: width, height: max(layout.geometry.contentHeight, offset + viewHeight)))
        backdrop.frame = rect
        collectionView.reloadData()
        scrollView.magnification = 1
        clipView.setBoundsOrigin(CGPoint(x: 0, y: offset))
        scrollView.alphaValue = 1
        scrollView.layer?.mask = nil
        scrollView.isHidden = false
        // Its tiles made now, so it shows in the same frame as the grid goes to the next size under it.
        scrollView.layoutSubtreeIfNeeded()
        collectionView.layoutSubtreeIfNeeded()
    }

    /// Magnified as the grid's squares go, and `alpha` faded where the next size's rows lie under it, between `span`'s
    /// two sides; whole beyond them, where they do not reach yet (GridPictureMask).
    func place(_ magnified: (magnification: CGFloat, origin: CGPoint), alpha: CGFloat, span: (minX: CGFloat, maxX: CGFloat)) {
        scrollView.magnification = magnified.magnification
        clipView.setBoundsOrigin(magnified.origin)
        scrollView.reflectScrolledClipView(clipView)
        scrollView.wantsLayer = true
        let mask = scrollView.layer?.mask as? GridPictureMask ?? GridPictureMask()
        scrollView.layer?.mask = mask
        mask.show(in: scrollView.bounds, minX: span.minX, maxX: span.maxX, alpha: alpha)
    }

    func drop() {
        scrollView.isHidden = true
        scrollView.layer?.mask = nil
        denseTiles.show(nil, in: .zero)
    }
}

final class PhotoGridPictureScrollView: NSScrollView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func scrollWheel(with event: NSEvent) {}
}

/// The page's background behind the picture's tiles, so the next size shows only where the picture has shrunk away.
private final class PhotoGridBackdrop: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.zPosition = -1
        needsDisplay = true
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
