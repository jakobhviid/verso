// Where each tile of a photo grid sits, worked out from the model's months alone. By default the grid flows its photos
// in rows with no break between months, as Photos' All Photos does, so a tile's place follows from how many photos
// come before it; with Month Headings each month starts a row of its own under its heading, so a tile's place follows
// from its month's place and how many of the month's photos come before it (TimelineRows). Nothing here walks the
// photos themselves, and a library of any size lays out in the time its months take. The Library's photos on their way
// to Immich, from the phone, are placed among the model's months by TimelinePhoneMerge; only a month that has some
// keeps a list of its tiles.

import Observation
import SwiftUI

/// The model's place for one tile: its month's index in `sections`, the photo's index in the month (the model's own
/// order, newest first on a timeline), and the month's index in the layout. A photo on its way from the phone has its
/// index in the grid's list of them instead, and no section or item of the model's (-1).
struct TilePlace: Equatable {
    let section: Int
    let item: Int
    let month: Int
    var phone: Int? = nil
}

struct TimelineLayout: Equatable {
    /// One of the model's months that has tiles, in the grid's order.
    struct Month: Equatable {
        /// The month's index in the model's `sections`, or -1 for a month only the phone has photos of.
        let section: Int
        /// The model's ID for it: a timeline bucket ("2024-03-01T00:00:00.000Z"), or a paged source's own.
        let id: String
        /// How many tiles come before it in the grid.
        let start: Int
        let count: Int
        /// Its tiles in the model's order where photos on their way are among them (TimelinePhoneMerge); nil where
        /// each tile is the model's photo at its own index.
        var slots: [TimelinePhoneMerge.Slot]? = nil
    }

    let months: [Month]
    let tileCount: Int
    /// The grid reads the model backwards, the oldest month first and the newest photo last, as Photos' library does.
    let reversed: Bool
    /// The photos on their way it was laid out with, as the merge placed them.
    let phone: [TimelinePhoneMerge.Phone]
    /// Each month's place in `months`, by its index in the model's `sections`.
    private let monthBySection: [Int: Int]

    /// The model's months, with the photos on their way from the phone among them where the grid shows them (the
    /// Library's own timeline): by when each was taken (`phoneByDate`), or at the newest end.
    @MainActor
    init(model: AssetGridModel, reversed: Bool, phone: [TimelinePhoneMerge.Phone] = [], phoneByDate: Bool = true) {
        let sections = model.sections
        let phoneMonths = Set(phone.map(\.month))
        let modelMonths = sections.indices.map { index in
            // A month the phone has photos on their way in, with when each of its photos was taken, where they are
            // read.
            let dates = phoneMonths.contains(String(sections[index].id.prefix(7))) ? sections[index].assets?.map(\.date) : nil
            return TimelinePhoneMerge.ModelMonth(section: index, id: sections[index].id,
                                                 count: model.shownCount(sections[index]), dates: dates)
        }
        let merged = TimelinePhoneMerge.merge(modelMonths, phone: phone, byDate: phoneByDate)
        let order = reversed ? Array(merged.reversed()) : merged
        var months: [Month] = []
        var monthBySection: [Int: Int] = [:]
        months.reserveCapacity(order.count)
        var start = 0
        for month in order where month.count > 0 {
            if let section = month.section { monthBySection[section] = months.count }
            months.append(Month(section: month.section ?? -1, id: month.id, start: start, count: month.count, slots: month.slots))
            start += month.count
        }
        self.months = months
        self.monthBySection = monthBySection
        self.tileCount = start
        self.reversed = reversed
        self.phone = phone
    }

    /// The grid's months as its rows are laid out: with a heading of `heading` points above each month, or flowing on
    /// in the same rows (0).
    func shape(heading: CGFloat) -> TimelineShape {
        heading > 0 ? TimelineShape(tileCount: tileCount, starts: months.map(\.start), heading: heading)
            : TimelineShape(tileCount: tileCount, starts: [], heading: 0)
    }

    /// The month a tile belongs to, by its index in `months`: the last one that starts at or before it.
    func monthIndex(ofTile index: Int) -> Int? {
        guard index >= 0, index < tileCount, !months.isEmpty else { return nil }
        var low = 0
        var high = months.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if months[middle].start <= index { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// The model's place for the tile at `index` in the grid's order.
    func place(ofTile index: Int) -> TilePlace? {
        guard let monthIndex = monthIndex(ofTile: index) else { return nil }
        let month = months[monthIndex]
        let offset = index - month.start
        let position = reversed ? month.count - 1 - offset : offset
        guard let slots = month.slots else { return TilePlace(section: month.section, item: position, month: monthIndex) }
        switch slots[position] {
        case .model(let item): return TilePlace(section: month.section, item: item, month: monthIndex)
        case .phone(let phone): return TilePlace(section: month.section, item: -1, month: monthIndex, phone: phone)
        }
    }

    /// The tile that shows the model's photo `item` of month `section`.
    func tileIndex(section: Int, item: Int) -> Int? {
        guard let monthIndex = monthBySection[section] else { return nil }
        let month = months[monthIndex]
        let position: Int
        if let slots = month.slots {
            guard let found = slots.firstIndex(of: .model(item)) else { return nil }
            position = found
        } else {
            guard item >= 0, item < month.count else { return nil }
            position = item
        }
        return month.start + (reversed ? month.count - 1 - position : position)
    }
}

/// What the grid's rows are laid out from, whatever the zoom level: how many tiles, and with Month Headings where each
/// month starts and its heading's height. Where months flow on (`heading` 0) the months do not matter to the rows, and
/// `starts` is empty, so a month's photos loading or moving lays nothing out anew.
struct TimelineShape: Equatable {
    var tileCount = 0
    /// Each month's first tile, in the grid's order, with Month Headings.
    var starts: [Int] = []
    /// A month's heading above its rows, as tall at every zoom level; 0 where months flow on.
    var heading: CGFloat = 0

    var flows: Bool { heading <= 0 }
    var monthCount: Int { starts.count }

    /// How many tiles a month has, with Month Headings.
    func count(ofMonth month: Int) -> Int {
        (month + 1 < starts.count ? starts[month + 1] : tileCount) - starts[month]
    }
}

/// The rows of one zoom level, in the rows' own coordinates (0 at the first row's top or the first month's heading's,
/// below the page's header): where months flow on, a tile's row is its index over the columns; with Month Headings each
/// month takes its heading and `ceil(count / columns)` rows, so it is the date scroller's arithmetic in the core
/// (`verso_core::rail`) to the point. Rows are numbered down the whole grid, across months. Worked out from the months'
/// tile counts alone, in the time the months take.
struct TimelineRows: Equatable {
    let shape: TimelineShape
    let metrics: GridTileMetrics
    /// With Month Headings, each month's top (its heading's) and its first row's number.
    private let tops: [CGFloat]
    private let firstRows: [Int]
    let rowCount: Int
    /// The rows' height, the space below the last row left out.
    let height: CGFloat

    init(shape: TimelineShape, metrics: GridTileMetrics) {
        self.shape = shape
        self.metrics = metrics
        let columns = metrics.columns
        if shape.flows {
            tops = []
            firstRows = []
            rowCount = (shape.tileCount + columns - 1) / columns
            height = rowCount > 0 ? CGFloat(rowCount) * metrics.pitch - metrics.spacing : 0
            return
        }
        var tops: [CGFloat] = []
        var firstRows: [Int] = []
        tops.reserveCapacity(shape.monthCount)
        firstRows.reserveCapacity(shape.monthCount)
        var top: CGFloat = 0
        var row = 0
        for month in 0..<shape.monthCount {
            let rows = (shape.count(ofMonth: month) + columns - 1) / columns
            tops.append(top)
            firstRows.append(row)
            top += shape.heading + CGFloat(rows) * metrics.pitch
            row += rows
        }
        self.tops = tops
        self.firstRows = firstRows
        rowCount = row
        height = shape.monthCount > 0 ? top - metrics.spacing : 0
    }

    var flows: Bool { shape.flows }
    var heading: CGFloat { shape.heading }

    // MARK: Months

    /// The month a tile belongs to, with Month Headings: the last that starts at or before it.
    func month(ofTile index: Int) -> Int {
        Self.last(in: shape.starts, atMost: index)
    }

    /// The month a row belongs to, with Month Headings.
    func month(ofRow row: Int) -> Int {
        Self.last(in: firstRows, atMost: row)
    }

    /// The month at a height of the rows, with Month Headings: the last whose heading's top is at or above it.
    func month(atY y: CGFloat) -> Int {
        Self.last(in: tops, atMost: y)
    }

    /// The index of the last of ascending `values` at most `value`; the first where none is.
    private static func last<Value: Comparable>(in values: [Value], atMost value: Value) -> Int {
        guard !values.isEmpty else { return 0 }
        var low = 0
        var high = values.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if values[middle] <= value { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// A month's heading, in the rows' coordinates; none where months flow on.
    func headingFrame(_ month: Int) -> CGRect? {
        guard !flows, tops.indices.contains(month) else { return nil }
        return CGRect(x: 0, y: tops[month], width: rowWidth, height: shape.heading)
    }

    /// The months whose headings lie between two heights of the rows.
    func headings(from top: CGFloat, to bottom: CGFloat) -> ClosedRange<Int>? {
        guard !flows, !tops.isEmpty, bottom >= 0 else { return nil }
        var first = month(atY: top)
        // A month whose heading is above the top, its rows reaching down past it, is not among them.
        if tops[first] + shape.heading <= top { first += 1 }
        let last = month(atY: bottom)
        guard first < tops.count, first <= last, tops[first] <= bottom else { return nil }
        return first...last
    }

    private var rowWidth: CGFloat { CGFloat(metrics.columns) * metrics.pitch - metrics.spacing }

    // MARK: Rows and tiles

    /// The top of a row, in the rows' coordinates.
    func rowTop(_ row: Int) -> CGFloat {
        if flows { return CGFloat(row) * metrics.pitch }
        let month = month(ofRow: row)
        return tops[month] + shape.heading + CGFloat(row - firstRows[month]) * metrics.pitch
    }

    /// The row a tile is in.
    func row(ofTile index: Int) -> Int {
        if flows { return index / metrics.columns }
        let month = month(ofTile: index)
        return firstRows[month] + (index - shape.starts[month]) / metrics.columns
    }

    /// The tiles of one row, by their index in the grid.
    func tiles(inRow row: Int) -> Range<Int> {
        let columns = metrics.columns
        if flows {
            let first = row * columns
            return min(first, shape.tileCount)..<min(first + columns, shape.tileCount)
        }
        guard !firstRows.isEmpty else { return 0..<0 }
        let month = month(ofRow: row)
        let start = shape.starts[month]
        let end = start + shape.count(ofMonth: month)
        let first = start + (row - firstRows[month]) * columns
        return min(first, end)..<min(first + columns, end)
    }

    /// Where a tile is, in the rows' coordinates.
    func tileFrame(_ index: Int) -> CGRect {
        let column = flows ? index % metrics.columns : (index - shape.starts[month(ofTile: index)]) % metrics.columns
        return CGRect(x: CGFloat(column) * metrics.pitch, y: rowTop(row(ofTile: index)),
                      width: metrics.side, height: metrics.side)
    }

    /// The row at a height of the rows, within the rows: in a month's heading, the month's first row.
    func row(atY y: CGFloat) -> Int {
        guard rowCount > 0 else { return 0 }
        if flows { return min(max(Int(floor(y / metrics.pitch)), 0), rowCount - 1) }
        let month = month(atY: y)
        let within = Int(floor((y - tops[month] - shape.heading) / metrics.pitch))
        let lastRow = (month + 1 < firstRows.count ? firstRows[month + 1] : rowCount) - 1
        return min(max(firstRows[month] + max(0, within), firstRows[month]), lastRow)
    }

    /// The rows between two heights of the rows: from the one at the top to the last that starts above the bottom; none
    /// wholly above or below the rows.
    func rows(from top: CGFloat, to bottom: CGFloat) -> ClosedRange<Int>? {
        guard rowCount > 0, bottom > 0, top < height else { return nil }
        let first = row(atY: top)
        var last = row(atY: max(top, bottom - 1))
        // A heading at the foot: its month's first row is below it.
        if last > first, rowTop(last) >= bottom { last -= 1 }
        return first...max(first, last)
    }

    /// The tiles of the rows between two heights of the rows.
    func tiles(from top: CGFloat, to bottom: CGFloat) -> ClosedRange<Int>? {
        guard let rows = rows(from: top, to: bottom) else { return nil }
        let first = tiles(inRow: rows.lowerBound)
        let last = tiles(inRow: rows.upperBound)
        guard !first.isEmpty, !last.isEmpty else { return nil }
        return first.lowerBound...(last.upperBound - 1)
    }

    /// The tile at a point of the rows, the nearest where the point is between tiles, past a row's last or in a
    /// heading (its month's first row); none without tiles.
    func nearestTile(at point: CGPoint) -> Int? {
        guard shape.tileCount > 0, rowCount > 0 else { return nil }
        let tiles = tiles(inRow: row(atY: point.y))
        guard !tiles.isEmpty else { return nil }
        let column = min(max(Int(point.x / metrics.pitch), 0), metrics.columns - 1)
        return min(tiles.lowerBound + column, tiles.upperBound - 1)
    }
}

/// One grid's layout, worked out again only when the model's months or the photos on their way change. Observation
/// tells it when the months do, so the redraws for anything else (the selection, scrolling, the zoom) reuse the layout
/// they have.
@MainActor final class TimelineLayoutCache {
    private var layout: TimelineLayout?
    private var phoneByDate = true
    /// Counts the layouts made, so the grid redraws the tiles in view when what they show may have moved.
    private(set) var revision = 0
    /// The months' and years' labels of the layout made last (TimelineLabels).
    private(set) var labels = TimelineLabels()

    func layout(for model: AssetGridModel, reversed: Bool, phone: [TimelinePhoneMerge.Phone] = [],
                phoneByDate: Bool = true) -> TimelineLayout {
        if let layout, layout.reversed == reversed, layout.phone == phone, self.phoneByDate == phoneByDate { return layout }
        let fresh = withObservationTracking {
            TimelineLayout(model: model, reversed: reversed, phone: phone, phoneByDate: phoneByDate)
        } onChange: { [weak self] in
            // The model changes its months on the main actor, where it lives.
            MainActor.assumeIsolated { self?.layout = nil }
        }
        layout = fresh
        labels = TimelineLabels(months: fresh.months)
        self.phoneByDate = phoneByDate
        revision += 1
        return fresh
    }
}

/// A level of the photo grid on the iPhone and the iPad, as Photos' on iOS 27 has them: a count of photos a row, or
/// one of the two dense levels, whose counts follow from the grid's width. Kept by its name, so a level means the same
/// whichever way the device is turned.
enum GridLevel: String, CaseIterable {
    case one = "1", three = "3", five = "5", seven = "7", nine = "9"
    case dense, densest

    /// The two levels of light tiles, months and years (TimelineCollection, GridLevelLabels).
    var isDense: Bool { self == .dense || self == .densest }
}

/// The photo grid's zoom levels, one a pinch, as Photos' on iOS 27: 1, 3 and 5 a row on every width (on an iPad's grid
/// wider than tall 7 and 9 besides), then two dense levels set by the tiles' size, about 28 and 13 points on an iPhone
/// (15 and 31 a row on a 402-point iPhone 17 Pro, 13 and 31 on a 390-point one, 15 and 33 on a Pro Max, 31 and 67 on
/// the 17 Pro turned on its side) and larger on an iPad (19 and 53 on an 11-inch iPad Pro in portrait). Each dense
/// count is odd, as Photos', the one nearest the width over the tile in proportion. A fresh install opens at 3.
/// ARCHITECTURE.md, "Pinching between sizes".
enum GridZoom {
    static let storageKey = "grid.level"
    /// Whether a pinch closing past the densest level goes on to the Library's Months and Years (View Options' Pinch
    /// to Months and Years; on by default).
    static let pinchesOnKey = "grid.pinchesToMonths"
    /// Where an install from before kept its level: the place among every count a row from 3.
    private static let earlierKey = "grid.zoom"

    /// The tiles' side at the two dense levels, about: an iPhone's (and an iPad's narrow window), an iPad's.
    private static let phoneSides: (dense: CGFloat, densest: CGFloat) = (28, 13)
    private static let padSides: (dense: CGFloat, densest: CGFloat) = (44, 15.7)

    /// The level a grid opens at where none is kept: 3 a row, or the level nearest the count an install from before
    /// kept, as a 402-point iPhone in portrait shows it.
    static var defaultLevel: GridLevel {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: earlierKey) != nil else { return .three }
        let width: CGFloat = 402
        let levels = levels(width: width, height: 874, pad: false)
        return levels[nearest(count: 3 + max(0, defaults.integer(forKey: earlierKey)), in: levels, width: width, pad: false)]
    }

    /// The levels of a grid `width` by `height`, the largest tiles first; `pad` for an iPad's regular width.
    static func levels(width: CGFloat, height: CGFloat, pad: Bool) -> [GridLevel] {
        pad && width > height ? [.one, .three, .five, .seven, .nine, .dense, .densest]
            : [.one, .three, .five, .dense, .densest]
    }

    /// How many photos a row `level` shows in a grid `width` wide.
    static func columns(_ level: GridLevel, width: CGFloat, pad: Bool) -> Int {
        let sides = pad ? padSides : phoneSides
        switch level {
        case .one: return 1
        case .three: return 3
        case .five: return 5
        case .seven: return 7
        case .nine: return 9
        case .dense: return max(7, oddCount(width / sides.dense))
        case .densest: return max(columns(.dense, width: width, pad: pad) + 2, oddCount(width / sides.densest))
        }
    }

    /// The space between the tiles at a level, as Photos': none at the dense levels, whose tiles touch, and at the
    /// others 5 pixels on an iPhone (3 points to the pixel there: 1.7 points) and 3 on an iPad (2 to the pixel: 1.5),
    /// whole pixels so the tiles' edges stay sharp.
    static func spacing(_ level: GridLevel, pad: Bool) -> CGFloat {
        level.isDense ? 0 : pad ? 1.5 : 5.0 / 3.0
    }

    /// The level of `levels` that shows `level`: itself, or the one whose count is nearest in proportion (7 or 9 kept
    /// from an iPad on its side, on the iPad upright).
    static func index(of level: GridLevel, in levels: [GridLevel], width: CGFloat, pad: Bool) -> Int {
        if let found = levels.firstIndex(of: level) { return found }
        return nearest(count: columns(level, width: width, pad: pad), in: levels, width: width, pad: pad)
    }

    /// The level of `levels` whose count is nearest `count` in proportion.
    private static func nearest(count: Int, in levels: [GridLevel], width: CGFloat, pad: Bool) -> Int {
        let wanted = log(Double(max(1, count)))
        let distances = levels.map { abs(log(Double(columns($0, width: width, pad: pad))) - wanted) }
        return distances.indices.min { distances[$0] < distances[$1] } ?? 0
    }

    /// The odd count nearest `wanted` in proportion: 15 for 14.4, 31 for 30, 13 for 13.9.
    private static func oddCount(_ wanted: CGFloat) -> Int {
        let below = max(1, Int(wanted) % 2 == 1 ? Int(wanted) : Int(wanted) - 1)
        let above = below + 2
        return Double(wanted) / Double(below) <= Double(above) / Double(wanted) ? below : above
    }
}

/// The levels of one grid at its size, numbered from the largest tiles (0), as its pinch counts them.
struct GridLadder: Equatable {
    let levels: [GridLevel]
    let width: CGFloat
    let pad: Bool

    init(width: CGFloat, height: CGFloat, pad: Bool) {
        levels = GridZoom.levels(width: width, height: height, pad: pad)
        self.width = width
        self.pad = pad
    }

    /// The number of the level that shows `level` here.
    func index(of level: GridLevel) -> Int {
        GridZoom.index(of: level, in: levels, width: width, pad: pad)
    }

    /// The tiles at level `index`; none past the last either way.
    func metrics(_ index: Int) -> GridTileMetrics? {
        guard levels.indices.contains(index) else { return nil }
        let level = levels[index]
        return GridTileMetrics(columns: GridZoom.columns(level, width: width, pad: pad), width: width,
                               spacing: GridZoom.spacing(level, pad: pad))
    }
}

/// The levels of the photo grid shown last, for View Options' Zoom In and Zoom Out, which step through them as a pinch
/// does; every grid is as wide as the window, so one is the others'.
@MainActor @Observable final class GridZoomLadder {
    static let shared = GridZoomLadder()
    var ladder: GridLadder?
}
