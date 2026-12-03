// Offline checks of the Mac's photo grid layout (PhotoGridGeometry, PhotoGridLayout): the arithmetic it shares with the
// date scroller, and the layout in a real NSCollectionView in a hidden window, scrolled deep into a large grid, its
// months' headers staying at the top, and laid out again at another width. Run by check.py ('photo-grid-layout'). No
// app launch, no network.
import AppKit

private final class Tile: NSCollectionViewItem {
    override func loadView() { view = NSView() }
}

private final class Header: NSView, NSCollectionViewElement {}

/// Months of photos, as the grid's controller gives them to the collection view.
@MainActor private final class Months: NSObject, NSCollectionViewDataSource {
    let counts: [Int]

    init(counts: [Int]) { self.counts = counts }

    func numberOfSections(in collectionView: NSCollectionView) -> Int { counts.count }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { counts[section] }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        collectionView.makeItem(withIdentifier: NSUserInterfaceItemIdentifier("tile"), for: indexPath)
    }

    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
                        at indexPath: IndexPath) -> NSView {
        collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: NSUserInterfaceItemIdentifier("header"), for: indexPath)
    }
}

private func close(_ first: CGFloat, _ second: CGFloat) -> Bool { abs(first - second) < 0.01 }

private func close(_ first: CGRect, _ second: CGRect) -> Bool {
    close(first.minX, second.minX) && close(first.minY, second.minY) && close(first.width, second.width) && close(first.height, second.height)
}

/// A view's frame against the arithmetic's, within one of the screen's pixels: AppKit may put a view on whole points
/// where the screen has no Retina (GitHub's Mac runners), half a point from where a Retina screen keeps it.
private func onScreen(_ view: CGRect, _ arithmetic: CGRect, scale: CGFloat) -> Bool {
    let pixel = 1 / max(scale, 1) + 0.01
    return abs(view.minX - arithmetic.minX) < pixel && abs(view.minY - arithmetic.minY) < pixel
        && close(view.width, arithmetic.width) && close(view.height, arithmetic.height)
}

@main private struct PhotoGridLayoutChecks {
    typealias Place = PhotoGridGeometry.Place

    static func geometry() {
        let counts = [8, 0, 4, 2, 6]
        let headers = [true, true, true, false, true]
        let grid = PhotoGridGeometry(width: 616, inputs: .init(columns: 4, spacing: 2, pageHeader: 120, counts: counts,
                                                               headers: headers))
        precondition(grid.columns == 4 && close(grid.side, 152.5) && close(grid.pitch, 154.5), "\(grid.columns) \(grid.side)")

        // Each month takes its header and ceil(count / columns) rows, as the date scroller counts it (verso-core's
        // rail): an empty month none, a month without a title no header.
        var top: CGFloat = 0
        var tops: [CGFloat] = []
        for (count, header) in zip(counts, headers) {
            tops.append(top)
            top += (count > 0 && header ? 50 : 0) + CGFloat((count + 3) / 4) * grid.pitch
        }
        precondition(zip(grid.sections.map(\.top), tops).allSatisfy { close($0, $1) }, "\(grid.sections.map(\.top)) \(tops)")
        precondition(close(grid.monthsHeight, top) && close(grid.contentHeight, 120 + top + 20))

        // A tile's place: its month's top below the page's header, the month's header, then its row and column.
        let tile = grid.tileFrame(Place(section: 4, item: 5))
        precondition(close(tile, CGRect(x: grid.pitch, y: 120 + tops[4] + 50 + grid.pitch, width: 152.5, height: 152.5)), "\(tile)")
        precondition(close(grid.tileFrame(Place(section: 3, item: 1)).minY, 120 + tops[3]), "A month without a title has no header")
        precondition(close(grid.headerFrame(2)!, CGRect(x: 0, y: 120 + tops[2], width: 616, height: 50)))
        precondition(grid.headerFrame(1) == nil && grid.headerFrame(3) == nil)
        precondition(close(grid.sectionBottom(0), 120 + tops[2]))

        // A point is the tile it is on; none on a header, in the space between two tiles or past a month's last photo.
        precondition(grid.place(at: CGPoint(x: tile.midX, y: tile.midY)) == Place(section: 4, item: 5))
        precondition(grid.place(at: CGPoint(x: 10, y: 120 + tops[2] + 20)) == nil, "A header is no tile")
        precondition(grid.place(at: CGPoint(x: 153.5, y: tile.midY)) == nil, "The space between tiles is no tile")
        precondition(grid.place(at: CGPoint(x: 3 * grid.pitch + 10, y: 120 + tops[3] + 10)) == nil, "Past a month's last photo")
        precondition(grid.place(at: CGPoint(x: 10, y: 60)) == nil, "The page's header is no tile")
        // Nearest: in a header its month's first; in an empty month the next with photos; past the last, the last.
        precondition(grid.nearestPlace(to: CGPoint(x: 10, y: 120 + tops[2] + 20)) == Place(section: 2, item: 0))
        precondition(grid.nearestPlace(to: CGPoint(x: 3 * grid.pitch + 10, y: 120 + tops[3] + 10)) == Place(section: 3, item: 1))
        precondition(grid.nearestPlace(to: CGPoint(x: 10, y: 0)) == Place(section: 0, item: 0), "Above the months, the first")
        precondition(grid.section(atContentY: 120 + tops[2]) == 2, "An empty month takes no room: the next starts there")

        // The tiles a rectangle touches, in the grid's order: a rubber band from the space between two rows.
        let band = CGRect(x: grid.pitch + 10, y: 120 + tops[0] + 50 + 100, width: grid.pitch, height: grid.pitch)
        precondition(grid.places(touching: band) == [Place(section: 0, item: 1), Place(section: 0, item: 2),
                                                     Place(section: 0, item: 5), Place(section: 0, item: 6)],
                     "\(grid.places(touching: band))")
        precondition(grid.sections(from: 0, to: 100) == nil, "The page's header holds no months")
        precondition(grid.sections(from: 120 + tops[2] + 1, to: 120 + tops[4] + 1) == 2...4)
        print("Photo grid geometry checks passed")
    }

    /// Month Headings off: the months run on in the same rows, no headers, no break, as the date scroller counts them
    /// where months flow (verso-core's rail).
    static func flowingGeometry() {
        let counts = [6, 0, 3, 5]
        let grid = PhotoGridGeometry(width: 616, inputs: .init(columns: 4, spacing: 2, pageHeader: 120, counts: counts,
                                                               headers: [true, true, true, true], flows: true))
        precondition(grid.columns == 4 && grid.flows && grid.tileCount == 14)
        // 14 photos in rows of 4: 4 rows, whatever the months.
        precondition(close(grid.monthsHeight, 4 * grid.pitch) && close(grid.contentHeight, 120 + 4 * grid.pitch + 20))
        precondition(grid.sections.allSatisfy { $0.header == 0 } && (0..<4).allSatisfy { grid.headerFrame($0) == nil })
        // The third month starts where the first ends, in its second row: no row of its own.
        let third = grid.tileFrame(Place(section: 2, item: 0))
        precondition(close(third, CGRect(x: 2 * grid.pitch, y: 120 + grid.pitch, width: grid.side, height: grid.side)), "\(third)")
        precondition(close(grid.sections[2].top, grid.pitch) && grid.sections[2].rows == 2 && grid.sections[3].rows == 2)
        precondition(close(grid.tileFrame(Place(section: 3, item: 4)).minY, 120 + 3 * grid.pitch))
        // A point is the tile it is on, across months; none past the last photo.
        precondition(grid.place(at: CGPoint(x: third.midX, y: third.midY)) == Place(section: 2, item: 0))
        precondition(grid.place(at: CGPoint(x: 10, y: 120 + 2 * grid.pitch + 10)) == Place(section: 2, item: 2))
        precondition(grid.place(at: CGPoint(x: 2 * grid.pitch + 10, y: 120 + 3 * grid.pitch + 10)) == nil, "Past the last photo")
        precondition(grid.nearestPlace(to: CGPoint(x: 3 * grid.pitch + 10, y: 120 + 3 * grid.pitch + 10)) == Place(section: 3, item: 4))
        precondition(grid.nearestPlace(to: CGPoint(x: 10, y: 0)) == Place(section: 0, item: 0))
        // A row of two months is in both; the empty month is in none.
        precondition(grid.sections(from: 120 + grid.pitch + 1, to: 120 + grid.pitch + 2) == 0...2)
        precondition(grid.items(inSection: 0, from: 120 + grid.pitch + 1, to: 120 + grid.pitch + 2) == 4..<6)
        precondition(grid.items(inSection: 2, from: 120 + grid.pitch + 1, to: 120 + grid.pitch + 2) == 0..<2)
        precondition(grid.items(inSection: 1, from: 120, to: 120 + 4 * grid.pitch).isEmpty)
        precondition(grid.section(atContentY: 120 + 2 * grid.pitch + 1) == 2, "The row's first photo's month")
        let band = CGRect(x: grid.pitch + 10, y: 120 + grid.pitch + 10, width: grid.pitch, height: grid.pitch)
        precondition(grid.places(touching: band) == [Place(section: 0, item: 5), Place(section: 2, item: 0),
                                                     Place(section: 3, item: 0), Place(section: 3, item: 1)],
                     "\(grid.places(touching: band))")
        print("Photo grid geometry checks passed for months that run on")
    }

    /// The zoom levels, as Photos for Mac's on macOS 27: 3 to 9 a row, then two dense levels whose odd counts follow
    /// the window's width as measured there, the densest only where the photos fill 25 rows; gaps of whole pixels.
    static func levels() {
        let measured: [(width: CGFloat, dense: Int, densest: Int?)] = [
            (800, 19, 51), (900, 23, 63), (1000, 23, 63), (1100, 27, 75), (1200, 27, 75), (1300, 33, 89), (1400, 33, 89),
            (1500, 37, nil), (1600, 37, nil), (1700, 41, nil), (1800, 41, nil), (1900, 45, nil), (2000, 45, nil),
            (2300, 55, nil),
        ]
        for row in measured {
            let dense = MacGridZoom.columns(.dense, windowWidth: row.width)
            precondition(dense == row.dense, "Dense at \(row.width): \(dense), Photos \(row.dense)")
            if let densest = row.densest {
                let ours = MacGridZoom.columns(.densest, windowWidth: row.width)
                precondition(ours == densest, "Densest at \(row.width): \(ours), Photos \(densest)")
            }
        }
        precondition([GridLevel.three, .five, .seven, .nine].map { MacGridZoom.columns($0, windowWidth: 1200) } == [3, 5, 7, 9])
        // The densest is offered where it fills 25 rows: 75 a row at 1200 needs 1801 photos.
        precondition(MacGridZoom.levels(windowWidth: 1200, photos: 1801) == MacGridZoom.all)
        precondition(MacGridZoom.levels(windowWidth: 1200, photos: 1800).last == .dense)
        // A densest kept shows as the dense level where it is not offered; the ends stop a step.
        let few: [GridLevel] = [.three, .five, .seven, .nine, .dense]
        precondition(MacGridZoom.shown(.densest, in: few) == .dense)
        precondition(MacGridZoom.step(from: .densest, by: 1, in: few) == nil && MacGridZoom.step(from: .densest, by: -1, in: few) == .nine)
        precondition(MacGridZoom.step(from: .three, by: -1, in: MacGridZoom.all) == nil)
        precondition(MacGridZoom.step(from: .five, by: 1, in: MacGridZoom.all) == .seven)
        // 1.5 points apart, 3 pixels on a Retina screen and 2 on one without, and none at the dense levels.
        precondition(MacGridZoom.spacing(.five, scale: 2) == 1.5 && MacGridZoom.spacing(.five, scale: 1) == 2)
        precondition(MacGridZoom.spacing(.dense, scale: 2) == 0 && MacGridZoom.spacing(.densest, scale: 2) == 0)
        // The Mac's settling, as Photos': half the way in 0.15 s, 95% in 0.40 s, at rest in about 0.56 s.
        let settle = GridZoomSettle.mac(from: 0, to: 1, velocity: 0, start: 0)
        let half = settle.progress(at: 0.15).progress
        let most = settle.progress(at: 0.40).progress
        precondition(abs(half - 0.5) < 0.04 && abs(most - 0.95) < 0.02, "\(half) \(most)")
        precondition(!settle.progress(at: 0.5).done && settle.progress(at: 0.6).done)

        // Month labels where the months run on at the dense level: at the row a titled month starts in, one at least
        // 110 points below the last.
        let counts = Array(repeating: 30, count: 12)
        let labelled = PhotoGridGeometry(width: 900, inputs: .init(columns: 30, spacing: 0, pageHeader: 0, counts: counts,
                                                                   headers: Array(repeating: true, count: 12), flows: true,
                                                                   labels: true))
        precondition(close(labelled.side, 30) && labelled.labels.first?.section == 0)
        let tops = labelled.labels.map(\.frame.minY)
        precondition(zip(tops, tops.dropFirst()).allSatisfy { $1 - $0 >= 110 && $1 - $0 <= 140 }, "\(tops)")
        precondition(labelled.labels.map(\.section) == [0, 4, 8], "\(labelled.labels.map(\.section))")
        precondition(labelled.labels(touching: CGRect(x: 0, y: 100, width: 900, height: 100)).map(\.section) == [4])
        let unlabelled = PhotoGridGeometry(width: 900, inputs: .init(columns: 30, spacing: 0, pageHeader: 0, counts: counts,
                                                                 headers: Array(repeating: true, count: 12), flows: true))
        precondition(unlabelled.labels.isEmpty)
        print("Photo grid level checks passed: Photos for Mac's counts, the densest's rows, gaps, settling and labels")
    }

    @MainActor static func collectionView() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let counts = Array(repeating: 300, count: 40)
        let layout = PhotoGridLayout()
        layout.inputs = .init(columns: 6, spacing: 2, pageHeader: 0, counts: counts, headers: Array(repeating: true, count: counts.count))
        layout.topInset = 52
        let months = Months(counts: counts)
        let collection = NSCollectionView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        collection.collectionViewLayout = layout
        collection.dataSource = months
        collection.register(Tile.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("tile"))
        collection.register(Header.self, forSupplementaryViewOfKind: PhotoGridLayout.monthHeaderKind,
                            withIdentifier: NSUserInterfaceItemIdentifier("header"))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        scroll.documentView = collection
        scroll.hasVerticalScroller = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 52, left: 0, bottom: 0, right: 0)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.contentView = scroll

        func settle() {
            collection.setFrameSize(NSSize(width: scroll.contentView.bounds.width, height: layout.geometry.contentHeight))
            layout.invalidateLayout()
            for _ in 0..<3 {
                scroll.layoutSubtreeIfNeeded()
                collection.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
        }

        func scrollTo(_ y: CGFloat) {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(scroll.contentView)
            settle()
        }

        func header(_ section: Int) -> NSView? {
            collection.supplementaryView(forElementKind: PhotoGridLayout.monthHeaderKind, at: IndexPath(item: 0, section: section))
        }

        settle()
        let width = scroll.contentView.bounds.width
        precondition(close(layout.geometry.width, width), "The grid is as wide as the part of the scroll view it shows in")
        precondition(close(collection.collectionViewLayout!.collectionViewContentSize.height, layout.geometry.contentHeight))

        // Deep into the grid: the row of a month's 150th photo at the top below the bars and its month's header.
        let deep = Place(section: 35, item: 150)
        let frame = layout.geometry.tileFrame(deep)
        scrollTo(frame.minY - 52 - 50)
        guard let item = collection.item(at: IndexPath(item: deep.item, section: deep.section)) else {
            preconditionFailure("The tile scrolled to is laid out")
        }
        let scale = collection.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
        precondition(onScreen(item.view.frame, frame, scale: scale), "The tile is where the arithmetic puts it: \(item.view.frame) \(frame)")
        let visibleTop = scroll.contentView.bounds.minY + 52
        precondition(close(visibleTop, frame.minY - 50), "Scrolled to the point")
        // Its month's header stays at the top of the view over its photos.
        guard let pinned = header(35) else { preconditionFailure("The month's header is shown") }
        precondition(close(pinned.frame.minY, visibleTop), "The header stays at the top: \(pinned.frame.minY) \(visibleTop)")
        precondition(header(34).map { $0.frame.maxY <= visibleTop + 0.01 } ?? true, "The month before's header has gone up")

        // Scrolling on moves it with the view; the month's end pushes it up as the next month comes.
        scrollTo(scroll.contentView.bounds.minY + 333)
        precondition(close(header(35)!.frame.minY, scroll.contentView.bounds.minY + 52), "The header follows the scroll")
        let end = layout.geometry.sectionBottom(35)
        scrollTo(end - 20 - 52)
        precondition(close(header(35)!.frame.minY, end - 50), "The next month pushes the header up: \(header(35)!.frame.minY) \(end - 50)")
        precondition(close(header(36)!.frame.minY, end), "The next month's header is at its place")

        // Another width lays the grid out anew: as many a row (the level's), smaller tiles, every tile where the
        // arithmetic puts it.
        let sideBefore = layout.geometry.side
        scroll.setFrameSize(NSSize(width: 520, height: 600))
        settle()
        precondition(close(layout.geometry.width, scroll.contentView.bounds.width) && layout.geometry.columns == 6
                     && layout.geometry.side < sideBefore)
        let after = layout.geometry.tileFrame(deep)
        scrollTo(after.minY - 52 - 50)
        guard let moved = collection.item(at: IndexPath(item: deep.item, section: deep.section)) else {
            preconditionFailure("The tile is laid out at the new width")
        }
        precondition(close(moved.view.frame, after), "At the new width: \(moved.view.frame) \(after)")

        // A pinch's picture: a second collection view of the tiles in view, limited to the view as the pinch began, its
        // headers where they rest. Its tiles are there as soon as it is laid out, with no turn of the run loop, so it
        // shows in the frame the grid goes to the next size under it.
        let pictureLayout = PhotoGridLayout()
        pictureLayout.fixedWidth = layout.geometry.width
        pictureLayout.inputs = layout.inputs
        pictureLayout.topInset = 52
        let top = scroll.contentView.bounds.minY
        pictureLayout.frozenTop = top + 52
        pictureLayout.limit = CGRect(x: 0, y: top, width: layout.geometry.width, height: 600)
        let picture = NSCollectionView(frame: NSRect(x: 0, y: 0, width: 520, height: 600))
        picture.collectionViewLayout = pictureLayout
        picture.dataSource = months
        picture.register(Tile.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("tile"))
        picture.register(Header.self, forSupplementaryViewOfKind: PhotoGridLayout.monthHeaderKind,
                         withIdentifier: NSUserInterfaceItemIdentifier("header"))
        let pictureScroll = NSScrollView(frame: scroll.frame)
        pictureScroll.documentView = picture
        scroll.superview?.addSubview(pictureScroll)
        picture.setFrameSize(NSSize(width: layout.geometry.width, height: pictureLayout.geometry.contentHeight))
        picture.reloadData()
        pictureScroll.contentView.scroll(to: NSPoint(x: 0, y: top))
        pictureScroll.layoutSubtreeIfNeeded()
        picture.layoutSubtreeIfNeeded()
        guard let pictured = picture.item(at: IndexPath(item: deep.item, section: deep.section)) else {
            preconditionFailure("The picture's tiles are there once it is laid out")
        }
        precondition(close(pictured.view.frame, after), "The picture's tile is where the grid's is")
        let outside = picture.visibleItems().filter { !$0.view.frame.intersects(pictureLayout.limit!) }
        precondition(outside.isEmpty, "The picture holds only what was in view")
        precondition(picture.supplementaryView(forElementKind: PhotoGridLayout.monthHeaderKind,
                                               at: IndexPath(item: 0, section: deep.section)).map { close($0.frame.minY, top + 52) } == true,
                     "The picture's header rests below the bars")
        window.close()
        print("Photo grid collection view checks passed: deep scroll to the point, headers staying at the top and pushed up, another width")
    }

    /// A pinch shows each size through a scroll view's magnification, its clip view moved past the content's edges
    /// (PhotoGridPinch): a point of the content shows where the transition puts it, the next size's and the picture's.
    @MainActor static func magnified() {
        final class FreeClip: NSClipView {
            override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect { proposedBounds }
        }
        final class Content: NSView {
            override var isFlipped: Bool { true }
        }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let clip = FreeClip()
        scroll.contentView = clip
        let content = Content(frame: NSRect(x: 0, y: 0, width: 800, height: 20_000))
        scroll.documentView = content
        scroll.minMagnification = 0.05
        scroll.maxMagnification = 20
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = scroll
        precondition(!scroll.allowsMagnification, "Magnified by the grid alone, never by the scroll view's own gestures")

        /// Where a point of the content shows, from the view's top left.
        func onScreen(_ point: CGPoint) -> CGPoint {
            let shown = scroll.convert(point, from: content)
            return CGPoint(x: shown.x, y: scroll.isFlipped ? shown.y : scroll.bounds.height - shown.y)
        }

        for (fromPitch, toPitch) in [(CGFloat(100), CGFloat(150)), (150, 100)] {
            for progress in [CGFloat(0), 0.3, 0.75, 1] {
                let transition = GridZoomTransition(fromLevel: 0, toLevel: 1, fromPitch: fromPitch, toPitch: toPitch, fromOffset: 1_200,
                                                    toOffset: 1_830, fromAnchor: CGPoint(x: 220, y: 260),
                                                    toAnchor: CGPoint(x: 330, y: 240), progress: progress)
                let next = transition.nextMagnified
                scroll.magnification = next.magnification
                clip.setBoundsOrigin(next.origin)
                scroll.reflectScrolledClipView(clip)
                precondition(close(scroll.magnification, next.magnification), "The scroll view magnifies as asked")
                for point in [CGPoint(x: 0, y: 1_830), CGPoint(x: 330, y: 2_070), CGPoint(x: 777, y: 2_400)] {
                    let expected = transition.shown(next: CGRect(x: point.x, y: point.y - 1_830, width: 0, height: 0)).origin
                    let shown = onScreen(point)
                    precondition(close(shown.x, expected.x) && close(shown.y, expected.y),
                                 "The next size shows where the transition puts it: \(shown) \(expected), progress \(progress)")
                }
                let picture = transition.pictureMagnified
                scroll.magnification = picture.magnification
                clip.setBoundsOrigin(picture.origin)
                scroll.reflectScrolledClipView(clip)
                for point in [CGPoint(x: 0, y: 1_200), CGPoint(x: 220, y: 1_460), CGPoint(x: 700, y: 1_700)] {
                    let old = CGPoint(x: point.x, y: point.y - 1_200)
                    let anchor = transition.anchor
                    let expected = CGPoint(x: anchor.x + transition.scale * (old.x - 220), y: anchor.y + transition.scale * (old.y - 260))
                    let shown = onScreen(point)
                    precondition(close(shown.x, expected.x) && close(shown.y, expected.y),
                                 "The picture shows where the transition puts it: \(shown) \(expected), progress \(progress)")
                }
            }
        }
        window.close()
        print("Photo grid pinch checks passed: the next size and the picture magnified where the transition puts them")
    }

    /// The picture fades only where the next size's rows lie under it: zooming in, they start narrower than the view, and
    /// the picture stays whole at the sides until they reach them, at the end of the way.
    static func pictureMask() {
        let width: CGFloat = 800
        for (fromPitch, toPitch) in [(CGFloat(100), CGFloat(150)), (150, 100)] {
            for progress in [CGFloat(0), 0.3, 0.75, 1] {
                let transition = GridZoomTransition(fromLevel: 0, toLevel: 1, fromPitch: fromPitch, toPitch: toPitch, fromOffset: 1_200,
                                                    toOffset: 1_830, fromAnchor: CGPoint(x: 220, y: 260),
                                                    toAnchor: CGPoint(x: 330, y: 240), progress: progress)
                let span = transition.nextSpan(width: width)
                let zoomingIn = toPitch > fromPitch
                if progress == 1 {
                    precondition(close(span.minX, 0) && close(span.maxX, width), "At the end the next size's rows fill the view: \(span)")
                } else if zoomingIn {
                    precondition(span.minX > -0.01 && span.maxX < width - 1, "Zooming in, the next size's rows start narrower: \(span)")
                } else {
                    precondition(span.minX < 0 && span.maxX > width, "Zooming out, they reach past the view: \(span)")
                }
                let mask = GridPictureMask()
                let faded = 1 - progress
                mask.show(in: CGRect(x: 0, y: 0, width: width, height: 600), minX: span.minX, maxX: span.maxX, alpha: faded)
                let locations = (mask.locations ?? []).map { CGFloat($0.doubleValue) }
                let alphas = (mask.colors as? [CGColor] ?? []).map { $0.alpha }
                precondition(locations.count == alphas.count && locations.first == 0 && locations.last == 1
                             && zip(locations, locations.dropFirst()).allSatisfy { $0 <= $1 }, "The mask's stops are in order: \(locations)")
                // Where the rows lie the picture is as faded as the way is far; beyond them, whole.
                func alpha(at x: CGFloat) -> CGFloat {
                    let place = x / width
                    guard let after = locations.firstIndex(where: { $0 >= place }) else { return alphas.last ?? 0 }
                    guard after > 0, locations[after] > locations[after - 1] else { return alphas[after] }
                    let share = (place - locations[after - 1]) / (locations[after] - locations[after - 1])
                    return alphas[after - 1] + (alphas[after] - alphas[after - 1]) * share
                }
                precondition(close(alpha(at: (max(span.minX, 0) + min(span.maxX, width)) / 2), faded), "Faded where the rows lie")
                if zoomingIn && progress < 1 {
                    precondition(span.minX < 1 || close(alpha(at: span.minX / 2), 1), "Whole at the left the rows do not reach")
                    precondition(close(alpha(at: (span.maxX + width) / 2), 1), "Whole at the right the rows do not reach")
                } else {
                    precondition(close(alpha(at: 1), faded) && close(alpha(at: width - 1), faded), "Faded across where the rows reach")
                }
            }
        }
        print("Photo grid pinch checks passed: the picture stays whole at the sides the next size has not reached")
    }

    static func main() {
        geometry()
        flowingGeometry()
        levels()
        pictureMask()
        MainActor.assumeIsolated {
            collectionView()
            magnified()
        }
    }
}
