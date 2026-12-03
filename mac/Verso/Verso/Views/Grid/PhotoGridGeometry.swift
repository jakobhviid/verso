import CoreGraphics
import Foundation

/// Where everything in the Mac's photo grid goes (`PhotoGridLayout`), worked out from the months' photo counts alone:
/// the page's header at the top (an album's details), then the months' rows of square tiles, as many a row as the zoom
/// level shows and its gap apart (`MacGridZoom`). With Month Headings (`flows` false), each month has its header and
/// starts a row of its own; without, and at the dense levels, the months run on in the same rows with no break, as the
/// iPhone's do (`TimelineLayout`), at the dense level with a label where a month starts. A row is laid out as the
/// iPhone's is (`GridTileMetrics`, which both apps compile). It is the date scroller's arithmetic in verso-core (`rail`), so a place
/// on the scroller is a place in the grid to the point: with headings a month takes its header and `ceil(count /
/// columns)` rows, without them the rows its photos share, each row a tile's side and the space below it, whether its
/// photos have loaded or not. Nothing here walks the photos themselves, so a library of any size lays out in the time
/// its months take. ARCHITECTURE.md, "The photo grid on the Mac".
struct PhotoGridGeometry: Equatable {
    /// A month's header above its rows (`SectionHeader` in it), as the date scroller counts it.
    static let headerHeight: CGFloat = 50
    /// Below the last month.
    static let bottomPadding: CGFloat = 20

    /// A tile, by its month's index and its index there: the model's own section and item.
    struct Place: Hashable {
        let section: Int
        let item: Int
    }

    /// What the grid is laid out from.
    struct Inputs: Equatable {
        /// Photos a row, and the space between two tiles, across and down: the grid's zoom level (`MacGridZoom`).
        var columns: Int
        var spacing: CGFloat
        /// The page's header above the months, as tall as it last drew itself; 0 without one.
        var pageHeader: CGFloat
        /// How many photos each month shows, in the grid's order.
        var counts: [Int]
        /// Whether each month has a title (a timeline's months; not search results): a header where months do not run
        /// on, a label where they do and `labels` is on.
        var headers: [Bool]
        /// The months run on in the same rows, without headers (Month Headings off, or a dense level).
        var flows = false
        /// Where months run on, a label at the row where a month starts (the dense level).
        var labels = false
        /// The tiles show the photos' marks, and are the collection view's items: not at the dense levels, whose tiles
        /// are layers (`PhotoGridDenseTiles`).
        var marks = true

        static let empty = Inputs(columns: 5, spacing: 1.5, pageHeader: 0, counts: [], headers: [])
    }

    /// The labels at the dense level: their height, how far in from the grid's leading edge, and the least distance
    /// from one label's top to the next, which leaves about one every 110 to 140 points, as Photos for Mac thins them.
    static let labelHeight: CGFloat = 22
    static let labelMargin: CGFloat = 8
    static let labelWidth: CGFloat = 120
    static let labelGap: CGFloat = 110

    /// One month's room.
    struct Section: Equatable {
        /// Its top, in points down the months (below the page's header): where months run on, its first photo's row.
        let top: CGFloat
        /// Its header's height: none for a month without photos or without a title, or where months run on.
        let header: CGFloat
        let count: Int
        /// The rows its photos are in, from its first photo's: where months run on, the first and last may hold
        /// another month's photos too.
        let rows: Int
        /// How many photos come before its first, where months run on.
        let start: Int
    }

    let width: CGFloat
    /// A row's tiles: how many, their side, and the row's height with the space below it.
    let metrics: GridTileMetrics
    let pageHeader: CGFloat
    let sections: [Section]
    /// The months' height, the page's header and the padding below them left out.
    let monthsHeight: CGFloat
    /// The months run on in the same rows, without headers.
    let flows: Bool
    /// Every month's photos, where months run on.
    let tileCount: Int
    /// The months that have a label, where months run on at the dense level, in the grid's order.
    let labels: [Label]

    /// A month's label: its month, and its frame in the content.
    struct Label: Equatable {
        let section: Int
        let frame: CGRect
    }

    var columns: Int { metrics.columns }
    /// A tile's side.
    var side: CGFloat { metrics.side }
    /// From one row's top to the next.
    var pitch: CGFloat { metrics.pitch }
    var contentHeight: CGFloat { pageHeader + monthsHeight + Self.bottomPadding }
    /// Where the months start, in points down the content.
    var monthsTop: CGFloat { pageHeader }

    init(width: CGFloat, inputs: Inputs) {
        let width = max(0, width)
        let metrics = GridTileMetrics(columns: inputs.columns, width: width, spacing: inputs.spacing)
        let columns = metrics.columns
        let pitch = metrics.pitch
        self.width = width
        self.metrics = metrics
        pageHeader = max(0, inputs.pageHeader)
        flows = inputs.flows
        var sections: [Section] = []
        sections.reserveCapacity(inputs.counts.count)
        var top: CGFloat = 0
        var start = 0
        for (index, count) in inputs.counts.enumerated() {
            let count = max(0, count)
            if inputs.flows {
                let firstRow = start / columns
                let rows = count == 0 ? 0 : (start + count - 1) / columns - firstRow + 1
                sections.append(Section(top: CGFloat(firstRow) * pitch, header: 0, count: count, rows: rows, start: start))
            } else {
                let rows = (count + columns - 1) / columns
                let header = count > 0 && inputs.headers.indices.contains(index) && inputs.headers[index] ? Self.headerHeight : 0
                sections.append(Section(top: top, header: header, count: count, rows: rows, start: start))
                top += header + CGFloat(rows) * pitch
            }
            start += count
        }
        self.sections = sections
        tileCount = start
        monthsHeight = inputs.flows ? CGFloat((start + columns - 1) / columns) * pitch : top
        // A label where a titled month starts, centred on its row, left out where it would be too near the one before.
        var labels: [Label] = []
        if inputs.flows, inputs.labels {
            var lastTop = -CGFloat.infinity
            for (index, section) in sections.enumerated()
            where section.count > 0 && inputs.headers.indices.contains(index) && inputs.headers[index] {
                let top = max(0, inputs.pageHeader) + section.top + (metrics.side - Self.labelHeight) / 2
                guard top - lastTop >= Self.labelGap else { continue }
                lastTop = top
                labels.append(Label(section: index, frame: CGRect(x: Self.labelMargin, y: top, width: Self.labelWidth,
                                                                  height: Self.labelHeight)))
            }
        }
        self.labels = labels
    }

    /// The labels that touch a rectangle of the content.
    func labels(touching rect: CGRect) -> ArraySlice<Label> {
        guard !labels.isEmpty else { return [] }
        // The first whose bottom is at or below the rectangle's top, and on while their tops are above its bottom.
        var low = 0
        var high = labels.count
        while low < high {
            let middle = (low + high) / 2
            if labels[middle].frame.maxY < rect.minY { low = middle + 1 } else { high = middle }
        }
        var end = low
        while end < labels.count, labels[end].frame.minY <= rect.maxY { end += 1 }
        return labels[low..<end]
    }

    /// Where months run on: how many rows the photos fill.
    private var rowCount: Int { (tileCount + columns - 1) / columns }

    /// Where months run on: the month a photo is in, by how many photos come before it, which is one with photos (the
    /// last whose first photo is at or before it; a month without photos starts where the next one does).
    private func section(ofTile tile: Int) -> Int? {
        guard !sections.isEmpty, tile >= 0, tile < tileCount else { return nil }
        var low = 0
        var high = sections.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if sections[middle].start <= tile { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// Where months run on: the row at a height of the content, within the rows.
    private func row(atContentY y: CGFloat) -> Int {
        min(max(0, Int(floor((y - pageHeader) / pitch))), max(0, rowCount - 1))
    }

    static let empty = PhotoGridGeometry(width: 0, inputs: .empty)

    // MARK: Places

    /// A month's top in the content.
    func sectionTop(_ section: Int) -> CGFloat { pageHeader + sections[section].top }

    /// Where a month's rows end in the content, the space below its last row included.
    func sectionBottom(_ section: Int) -> CGFloat {
        let room = sections[section]
        return sectionTop(section) + room.header + CGFloat(room.rows) * pitch
    }

    /// A month's header where it sits among the photos; nil for a month without one.
    func headerFrame(_ section: Int) -> CGRect? {
        guard sections.indices.contains(section), sections[section].header > 0 else { return nil }
        return CGRect(x: 0, y: sectionTop(section), width: width, height: sections[section].header)
    }

    /// The top of a row of a month's tiles in the content.
    func rowTop(section: Int, row: Int) -> CGFloat {
        sectionTop(section) + sections[section].header + CGFloat(row) * pitch
    }

    /// Where a tile is in the content.
    func tileFrame(_ place: Place) -> CGRect {
        if flows {
            let tile = sections[place.section].start + place.item
            return CGRect(x: CGFloat(tile % columns) * pitch, y: pageHeader + CGFloat(tile / columns) * pitch,
                          width: side, height: side)
        }
        let row = place.item / columns
        let column = place.item % columns
        return CGRect(x: CGFloat(column) * pitch, y: rowTop(section: place.section, row: row), width: side, height: side)
    }

    /// The month at a height of the content: the last one that starts at or above it; nil above the months or
    /// without any.
    func section(atContentY y: CGFloat) -> Int? {
        let monthsY = y - pageHeader
        guard !sections.isEmpty, monthsY >= 0 else { return nil }
        if flows {
            // The month of the row's first photo, or the last month's below the rows.
            guard tileCount > 0 else { return sections.count - 1 }
            return section(ofTile: min(row(atContentY: y) * columns, tileCount - 1))
        }
        var low = 0
        var high = sections.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if sections[middle].top <= monthsY { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// The months with room between two heights of the content.
    func sections(from top: CGFloat, to bottom: CGFloat) -> ClosedRange<Int>? {
        guard !sections.isEmpty, bottom >= pageHeader, top <= pageHeader + monthsHeight else { return nil }
        if flows {
            guard tileCount > 0 else { return nil }
            let firstTile = min(row(atContentY: max(top, pageHeader)) * columns, tileCount - 1)
            let lastTile = min(row(atContentY: bottom) * columns + columns - 1, tileCount - 1)
            guard let first = section(ofTile: firstTile), let last = section(ofTile: lastTile) else { return nil }
            return first...max(first, last)
        }
        let first = section(atContentY: max(top, pageHeader)) ?? 0
        let last = section(atContentY: min(bottom, pageHeader + monthsHeight)) ?? first
        return first...max(first, last)
    }

    /// A month's tiles in the rows between two heights of the content, whole rows.
    func items(inSection section: Int, from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
        let room = sections[section]
        guard room.rows > 0 else { return 0..<0 }
        if flows {
            guard bottom >= pageHeader else { return 0..<0 }
            let firstTile = row(atContentY: top) * columns
            let endTile = (row(atContentY: bottom) + 1) * columns
            let first = max(firstTile, room.start)
            let end = min(endTile, room.start + room.count)
            return first < end ? (first - room.start)..<(end - room.start) : 0..<0
        }
        let rowsTop = sectionTop(section) + room.header
        let first = max(0, Int(floor((top - rowsTop) / pitch)))
        let last = min(room.rows - 1, Int(floor((bottom - rowsTop) / pitch)))
        guard first <= last else { return 0..<0 }
        return (first * columns)..<min(room.count, (last + 1) * columns)
    }

    /// Every tile that a rectangle of the content touches, in the grid's order.
    func places(touching rect: CGRect) -> [Place] {
        guard let sections = sections(from: rect.minY, to: rect.maxY), columns > 0 else { return [] }
        let firstColumn = max(0, Int(floor(rect.minX / pitch)))
        let lastColumn = min(columns - 1, Int(floor(rect.maxX / pitch)))
        guard firstColumn <= lastColumn else { return [] }
        var places: [Place] = []
        for section in sections {
            // Where months run on, a month's first photo need not start a row.
            let offset = flows ? self.sections[section].start : 0
            for item in items(inSection: section, from: rect.minY, to: rect.maxY) {
                let column = (offset + item) % columns
                guard column >= firstColumn, column <= lastColumn else { continue }
                let place = Place(section: section, item: item)
                if tileFrame(place).intersects(rect) { places.append(place) }
            }
        }
        return places
    }

    /// The tile at a point of the content; none on a header, in the space between tiles or past a month's last photo.
    func place(at point: CGPoint) -> Place? {
        if flows {
            let rowsY = point.y - pageHeader
            guard point.x >= 0, point.x < width, rowsY >= 0 else { return nil }
            let row = Int(floor(rowsY / pitch))
            let column = Int(floor(point.x / pitch))
            guard column < columns, rowsY - CGFloat(row) * pitch <= side, point.x - CGFloat(column) * pitch <= side,
                  let section = section(ofTile: row * columns + column) else { return nil }
            return Place(section: section, item: row * columns + column - sections[section].start)
        }
        guard point.x >= 0, point.x < width, let section = section(atContentY: point.y) else { return nil }
        let room = sections[section]
        let rowsTop = sectionTop(section) + room.header
        guard point.y >= rowsTop, room.rows > 0 else { return nil }
        let row = Int(floor((point.y - rowsTop) / pitch))
        let column = Int(floor(point.x / pitch))
        guard row < room.rows, column < columns,
              point.y - (rowsTop + CGFloat(row) * pitch) <= side, point.x - CGFloat(column) * pitch <= side else { return nil }
        let item = row * columns + column
        return item < room.count ? Place(section: section, item: item) : nil
    }

    /// The tile nearest a point of the content, for keeping a photo where it is as the grid changes: in a header, its
    /// month's first; between tiles or past the last, the one before. None without photos.
    func nearestPlace(to point: CGPoint) -> Place? {
        if flows {
            guard tileCount > 0 else { return nil }
            let column = min(max(0, Int(floor(point.x / pitch))), columns - 1)
            let tile = min(row(atContentY: point.y) * columns + column, tileCount - 1)
            guard let section = section(ofTile: tile) else { return nil }
            return Place(section: section, item: tile - sections[section].start)
        }
        guard let start = section(atContentY: max(point.y, pageHeader)) else { return nil }
        // A month without photos has no tiles: the next one with some, or the last before it.
        let section = sections.indices[start...].first { sections[$0].count > 0 }
            ?? sections.indices[..<start].last { sections[$0].count > 0 }
        guard let section else { return nil }
        let room = sections[section]
        let rowsTop = sectionTop(section) + room.header
        let row = min(max(0, Int(floor((point.y - rowsTop) / pitch))), room.rows - 1)
        let column = min(max(0, Int(floor(point.x / pitch))), columns - 1)
        return Place(section: section, item: min(row * columns + column, room.count - 1))
    }
}
