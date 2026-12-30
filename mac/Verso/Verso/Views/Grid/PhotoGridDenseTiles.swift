// The Mac's photo grid's tiles at its two dense levels, drawn as layers of one view rather than as the collection
// view's items, as the iPhone draws its dense levels' light tiles in layers (TimelineLightTile). The densest level
// shows thousands of tiles at once in a wide window (151 a row in one 2385 points wide), and AppKit's collection view
// takes time for every item it has as each one comes and goes, which held the grid for seconds at a zoom; a layer
// comes and goes at once. A tile is the photo alone, as at those levels on the iPhone and in Photos: its thumbnail
// decoded at the tile's size, its ThumbHash until it comes, and the selection's ring. ARCHITECTURE.md, "The photo
// grid on the Mac".

import AppKit
import QuartzCore

@MainActor final class PhotoGridDenseTiles: NSView {
    /// What the tiles show: the grid's places, the page's look, the selection, and where each photo comes from.
    struct Content {
        let geometry: PhotoGridGeometry
        let look: PhotoGridTileLook
        let selection: Set<String>
        let pipeline: ImagePipeline
        let asset: (PhotoGridGeometry.Place) -> AssetItem?
        /// A tile came into view, so its month loads (the grid's own tiles; not the picture's), or one in view that a
        /// reload left without its photo was drawn again (`redrawn`).
        var appeared: ((PhotoGridGeometry.Place, _ redrawn: Bool) -> Void)?
    }

    @MainActor private final class Tile {
        let layer = CALayer()
        var place: PhotoGridGeometry.Place?
        /// The photo and the picture shown, and whether it is the thumbnail rather than a stand-in.
        var key: String?
        var final = false
        var loading: Task<Void, Never>?
    }

    private var content: Content?
    private var shown: [PhotoGridGeometry.Place: Tile] = [:]
    private var spare: [Tile] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}
    /// Clicks go to the grid, which knows its places.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Shows the tiles of `content` that touch `rect` of the content; none without content. `refresh` draws the tiles
    /// in view again (a month loaded, the selection or the look changed).
    func show(_ content: Content?, in rect: CGRect, refresh: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let content, content.geometry.width >= 1, !rect.isEmpty else {
            self.content = nil
            for tile in shown.values { recycle(tile) }
            shown = [:]
            return
        }
        let relaid = self.content.map { $0.geometry != content.geometry || $0.look != content.look } ?? true
        self.content = content
        let places = content.geometry.places(touching: rect.insetBy(dx: 0, dy: -content.geometry.pitch))
        let wanted = Set(places)
        for (place, tile) in shown where relaid || !wanted.contains(place) {
            recycle(tile)
            shown[place] = nil
        }
        for place in places {
            if let tile = shown[place] {
                if refresh {
                    configure(tile, at: place, with: content)
                    // A reload left it without a photo: its month loads again, as for a tile just shown.
                    if content.asset(place) == nil { content.appeared?(place, true) }
                }
                continue
            }
            let tile = spare.popLast() ?? makeTile()
            tile.place = place
            tile.layer.isHidden = false
            tile.layer.frame = content.geometry.tileFrame(place)
            configure(tile, at: place, with: content)
            shown[place] = tile
            content.appeared?(place, false)
        }
    }

    private func makeTile() -> Tile {
        let tile = Tile()
        tile.layer.masksToBounds = true
        tile.layer.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        tile.layer.borderColor = NSColor.controlAccentColor.cgColor
        layer?.addSublayer(tile.layer)
        return tile
    }

    private func recycle(_ tile: Tile) {
        tile.loading?.cancel()
        tile.loading = nil
        tile.place = nil
        tile.layer.isHidden = true
        spare.append(tile)
    }

    /// The tile's photo: its thumbnail at the tile's size if at hand, else what stands in for it (the full thumbnail,
    /// the ThumbHash) while it loads; and the selection's ring.
    private func configure(_ tile: Tile, at place: PhotoGridGeometry.Place, with content: Content) {
        let look = content.look
        tile.layer.contentsGravity = look.fit ? .resizeAspect : .resizeAspectFill
        guard let asset = content.asset(place) else {
            tile.loading?.cancel()
            tile.loading = nil
            tile.key = nil
            tile.final = false
            tile.layer.contents = nil
            tile.layer.borderWidth = 0
            return
        }
        tile.layer.borderWidth = content.selection.contains(asset.id) ? 2 : 0
        let pixels = look.tilePixels ?? 64
        let key = "\(asset.id)-\(look.size.rawValue)-\(pixels)-\(look.revision)"
        guard key != tile.key || !tile.final && tile.loading == nil else { return }
        tile.key = key
        tile.loading?.cancel()
        tile.loading = nil
        let pipeline = content.pipeline
        if let atHand = pipeline.cachedTile(asset.id, size: look.size, pixels: pixels) {
            tile.layer.contents = atHand
            tile.final = true
            return
        }
        tile.final = false
        let standIn = pipeline.cachedThumbnail(asset.id, size: look.size)
            ?? pipeline.standIn(asset.id)
            ?? asset.thumbhash.flatMap { ThumbHash.cachedImage(base64: $0) }
        tile.layer.contents = standIn
        let hash = standIn == nil ? asset.thumbhash : nil
        let id = asset.id
        let size = look.size
        tile.loading = Task { [weak tile] in
            if let hash, let decoded = await ThumbHash.placeholder(base64: hash) {
                guard !Task.isCancelled, let tile, tile.key == key else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                if tile.layer.contents == nil { tile.layer.contents = decoded }
                CATransaction.commit()
            }
            let loaded = await pipeline.tileThumbnail(id, size: size, pixels: pixels)
            guard !Task.isCancelled, let tile, tile.key == key else { return }
            tile.loading = nil
            guard let loaded else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            tile.layer.contents = loaded
            CATransaction.commit()
            tile.final = true
        }
    }
}
