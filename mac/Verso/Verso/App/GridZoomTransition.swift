// The arithmetic of a photo grid's pinch between zoom levels, on the iPhone (ios/Verso/Grid/GridPinch.swift) and the
// Mac (PhotoGridPinch) alike, as Photos' grid pinches: the grid stays one grid of squares, which scales with the fingers
// about the photo under them, and each square fades from what it shows at the level shown to what it shows at the
// next. Let go, it finishes the way or goes back from where it is, in one motion of about half a second. Each platform
// draws it with its own views. ARCHITECTURE.md, "Pinching between sizes".

import CoreGraphics
import Foundation
import QuartzCore

/// A pinch between two zoom levels under way, `progress` of the way: the grid on the screen is one grid of squares,
/// the level shown's and the next's made the same size and laid on each other at the item under the fingers, which
/// scales with the fingers about that item and slides it from its place at the level shown to its place at the next.
/// The cells are the next level's, under a picture of the level shown that fades. Points are on the screen, in the
/// view's frame; the view stays at `fromOffset` meanwhile, and the next level is at `toOffset`.
struct GridZoomTransition {
    let fromLevel: Int
    let toLevel: Int
    let fromPitch: CGFloat
    let toPitch: CGFloat
    let fromOffset: CGFloat
    let toOffset: CGFloat
    /// The middle of the item under the fingers at the level shown and at the next.
    let fromAnchor: CGPoint
    let toAnchor: CGPoint
    var progress: CGFloat

    /// How much larger the next level's squares are, from one to the next.
    var ratio: CGFloat { toPitch / fromPitch }
    /// The level shown's squares' scale, from 1 to `ratio`, as the fingers' is.
    var scale: CGFloat { 1 + progress * (ratio - 1) }
    /// Where the item under the fingers is.
    var anchor: CGPoint {
        CGPoint(x: fromAnchor.x + (toAnchor.x - fromAnchor.x) * progress,
                y: fromAnchor.y + (toAnchor.y - fromAnchor.y) * progress)
    }

    /// Where a rectangle of the next level, at its place on the screen, shows.
    func shown(next rect: CGRect) -> CGRect {
        let scale = scale / ratio
        return CGRect(x: anchor.x + (rect.minX - toAnchor.x) * scale, y: anchor.y + (rect.minY - toAnchor.y) * scale,
                      width: rect.width * scale, height: rect.height * scale)
    }

    /// Where the next level's rows show across a view `width` wide: narrower than the view while its squares are
    /// smaller than they will be (zooming in), as no squares lie beyond its edges; the picture is kept there
    /// (GridPictureMask).
    func nextSpan(width: CGFloat) -> (minX: CGFloat, maxX: CGFloat) {
        let rows = shown(next: CGRect(x: 0, y: 0, width: width, height: 1))
        return (rows.minX, rows.maxX)
    }

    /// The height on the screen at the next level of a height on the screen as it shows.
    func next(height: CGFloat) -> CGFloat {
        toAnchor.y + (height - anchor.y) * ratio / scale
    }

    /// The content's rectangle at the next level that shows in a rectangle of the content as it shows.
    func nextContent(of rect: CGRect) -> (top: CGFloat, bottom: CGFloat) {
        (next(height: rect.minY - fromOffset) + toOffset, next(height: rect.maxY - fromOffset) + toOffset)
    }

    /// Where a rectangle of the content at the next level shows, in the content as it shows.
    func shown(nextContent rect: CGRect) -> CGRect {
        shown(next: rect.offsetBy(dx: 0, dy: -toOffset)).offsetBy(dx: 0, dy: fromOffset)
    }

    /// The picture of the level shown, which is the view's size, scaled and moved so its squares lie on the next's.
    func pictureTransform(size: CGSize) -> CGAffineTransform {
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        let anchor = anchor
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                 tx: anchor.x - middle.x - scale * (fromAnchor.x - middle.x),
                                 ty: anchor.y - middle.y - scale * (fromAnchor.y - middle.y))
    }

    /// The next level as a scroll view magnified to show it where it shows: by how much, and the content's point at the
    /// view's top left (the Mac's, whose scroll view magnifies its content: `NSScrollView.magnification`).
    var nextMagnified: (magnification: CGFloat, origin: CGPoint) {
        let magnification = scale / ratio
        let anchor = anchor
        return (magnification, CGPoint(x: toAnchor.x - anchor.x / magnification, y: toOffset + toAnchor.y - anchor.y / magnification))
    }

    /// The level shown as a magnified scroll view, as `pictureTransform` moves its picture.
    var pictureMagnified: (magnification: CGFloat, origin: CGPoint) {
        let anchor = anchor
        return (scale, CGPoint(x: fromAnchor.x - anchor.x / scale, y: fromOffset + fromAnchor.y - anchor.y / scale))
    }
}

/// The mask of the picture of the level shown while a pinch is under way: the picture fades only where the next
/// level's squares lie under it, and stays whole at the sides they do not reach yet, as larger squares come in from the
/// item under the fingers, so the page's bare background never shows there and no squares appear there at the end.
/// Its edges are where the squares' are, hard as theirs: a soft edge would let the background show through beyond them,
/// or leave a strip of the picture to go at once at the end. The layer is the picture's mask, the picture itself at full
/// opacity.
final class GridPictureMask: CAGradientLayer {
    override init() {
        super.init()
        startPoint = CGPoint(x: 0, y: 0.5)
        endPoint = CGPoint(x: 1, y: 0.5)
    }

    override init(layer: Any) { super.init(layer: layer) }

    required init?(coder: NSCoder) { nil }

    /// Over a picture `bounds` wide, the next level's squares lying between `minX` and `maxX` of it (in its own
    /// points), the picture `alpha` there.
    func show(in bounds: CGRect, minX: CGFloat, maxX: CGFloat, alpha: CGFloat) {
        let width = max(bounds.width, 1)
        var stops: [(location: CGFloat, alpha: CGFloat)] = []
        if minX > 0 {
            stops += [(0, 1), (minX, 1), (minX, alpha)]
        } else {
            stops += [(0, alpha)]
        }
        if maxX < width {
            stops += [(maxX, alpha), (maxX, 1), (width, 1)]
        } else {
            stops += [(width, alpha)]
        }
        // In order and within the picture, however narrow the squares are yet.
        var last: CGFloat = 0
        let ordered = stops.map { stop -> (CGFloat, CGFloat) in
            last = min(max(stop.location, last), width)
            return (last / width, stop.alpha)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frame = bounds
        colors = ordered.map { CGColor(gray: 0, alpha: $0.1) }
        locations = ordered.map { NSNumber(value: Double($0.0)) }
        CATransaction.commit()
    }
}

/// Settling once the fingers let go: from where the grid is to the next level (1) or back (0), as fast as the fingers
/// were going, a critically damped spring done in about half a second, as Photos' grid settles.
struct GridZoomSettle {
    /// How quickly it settles: the spring's natural frequency, a second.
    static let stiffness: CGFloat = 14
    /// How quickly the Mac's settles, as Photos for Mac's zoom on macOS 27: half the way in 0.15 s, 95% in 0.40 s, at
    /// rest in about 0.56 s.
    static let macStiffness: CGFloat = 11.5
    /// How far beyond the last level the squares give way, as a fraction of a level.
    static let giveBeyond: CGFloat = 0.08

    let from: CGFloat
    let to: CGFloat
    /// In levels a second.
    let velocity: CGFloat
    let start: TimeInterval
    var stiffness = GridZoomSettle.stiffness
    /// How near its end, as a fraction of a level, the motion is over: a sliver on the iPhone, within 1% on the Mac,
    /// where Photos' zoom stops about there.
    var doneWithin: CGFloat = 0.002

    init(from: CGFloat, to: CGFloat, velocity: CGFloat, start: TimeInterval) {
        self.from = from
        self.to = to
        self.velocity = velocity
        self.start = start
    }

    /// The Mac's settling, as Photos for Mac's zoom settles.
    static func mac(from: CGFloat, to: CGFloat, velocity: CGFloat, start: TimeInterval) -> GridZoomSettle {
        var settle = GridZoomSettle(from: from, to: to, velocity: velocity, start: start)
        settle.stiffness = macStiffness
        settle.doneWithin = 0.01
        return settle
    }

    /// Where the fingers let go and how fast they were going (scale a second): whether the grid goes on to the next
    /// level, as a flick goes on, once past half of the way; and the settling from there.
    static func letGo(progress: CGFloat, scaleVelocity: CGFloat, ratio: CGFloat, cancelled: Bool,
                      at time: TimeInterval) -> GridZoomSettle {
        let velocity = min(max(scaleVelocity / (ratio - 1), -8), 8)
        let finishes = !cancelled && progress + velocity * 0.12 > 0.5
        return GridZoomSettle(from: progress, to: finishes ? 1 : 0, velocity: velocity, start: time)
    }

    /// The progress past the next level as the fingers go on beyond the last: a little give, no further.
    static func given(_ progress: CGFloat) -> CGFloat {
        progress > 1 ? 1 + min(giveBeyond, (progress - 1) / 4) : progress
    }

    /// The progress at `time`, and whether the settling is over.
    func progress(at time: TimeInterval) -> (progress: CGFloat, done: Bool) {
        let elapsed = CGFloat(time - start)
        let away = from - to
        let remaining = (away + (velocity + stiffness * away) * elapsed) * exp(-stiffness * elapsed)
        if elapsed > 0.8 || (elapsed > 0.05 && abs(remaining) < doneWithin) { return (to, true) }
        return (min(max(to + remaining, 0), max(1, from)), false)
    }
}
