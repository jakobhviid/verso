import CoreGraphics
import Foundation

/// The Mac's photo grid's zoom levels, as Photos for Mac's on macOS 27: 3, 5, 7 and 9 a row at every width, then two
/// dense levels whose counts follow the window's width, not the grid's, so hiding the sidebar or showing Info keeps them
/// and only changes the tiles' size. Each dense count is odd: the window's width taken up to the next of 810, 1010,
/// 1210 and on in steps of 200 points, over a tile of about 44 points for the dense level and 16 for the densest, the
/// odd count nearest in proportion (19 and 51 a row in an 800-point window, 23 and 63 at 900 to 1000, 27 and 75 at
/// 1100 to 1200, 33 and 89 at 1300 to 1400, 37 at 1500 to 1600, 45 at 1900 to 2000, 55 at 2300). The densest is
/// offered only where the grid's photos fill about 25 of its rows or more. A fresh install opens at 5. ARCHITECTURE.md,
/// "Pinching between sizes".
enum MacGridZoom {
    /// The level, kept by its name.
    static let storageKey = "grid.level"
    /// Where an install from before kept the tiles' least side, in points.
    static let earlierKey = "gridThumbnailSize"

    /// Every level the Mac has, the largest tiles first.
    static let all: [GridLevel] = [.three, .five, .seven, .nine, .dense, .densest]
    /// How many rows the grid's photos fill at the densest level, at the least, for it to be offered.
    static let densestRows = 25

    /// The level kept, as the store has it now: a press reads it at once, so presses quicker than the menus are drawn
    /// again each take a step.
    static var keptLevel: GridLevel {
        UserDefaults.standard.string(forKey: storageKey).flatMap(GridLevel.init(rawValue:)) ?? defaultLevel
    }

    /// The level one step from the level kept (1 smaller tiles, -1 larger) among `levels`, kept; false past either end.
    @discardableResult
    static func stepKept(by step: Int, in levels: [GridLevel]) -> Bool {
        guard let next = self.step(from: keptLevel, by: step, in: levels) else { return false }
        UserDefaults.standard.set(next.rawValue, forKey: storageKey)
        return true
    }

    /// The level a grid opens at where none is kept: 5 a row, or the level nearest the count an install from before
    /// showed at its size, in a grid 1000 points wide (a window 1200 wide with its sidebar).
    static var defaultLevel: GridLevel {
        guard let size = UserDefaults.standard.object(forKey: earlierKey) as? Double, size.isFinite, size > 0 else {
            return .five
        }
        let count = max(1, Int((1000 + 2) / (size + 2)))
        return nearest(count: count, windowWidth: 1200)
    }

    /// The window's width the dense counts go by: taken up to the next step of 200 points from 810.
    private static func band(_ windowWidth: CGFloat) -> CGFloat {
        (floor((max(windowWidth, 0) - 810) / 200) + 1) * 200 + 810
    }

    /// How many photos a row `level` shows in a window `windowWidth` wide.
    static func columns(_ level: GridLevel, windowWidth: CGFloat) -> Int {
        switch level {
        case .one: return 1
        case .three: return 3
        case .five: return 5
        case .seven: return 7
        case .nine: return 9
        case .dense: return max(11, GridLevel.oddCount(band(windowWidth) / 44))
        case .densest: return max(columns(.dense, windowWidth: windowWidth) + 2, GridLevel.oddCount(band(windowWidth) / 16))
        }
    }

    /// The space between the tiles at a level, as Photos': 3 pixels on a Retina screen (1.5 points) at 3 to 9 a row,
    /// whole pixels on any screen so the gaps stay sharp, and none at the dense levels, whose tiles touch.
    static func spacing(_ level: GridLevel, scale: CGFloat) -> CGFloat {
        guard !level.isDense else { return 0 }
        let scale = max(scale, 1)
        return max(1, (1.5 * scale).rounded()) / scale
    }

    /// The levels a grid of `photos` offers in a window `windowWidth` wide, the largest tiles first: the densest only
    /// where it fills about 25 rows or more.
    static func levels(windowWidth: CGFloat, photos: Int) -> [GridLevel] {
        let densest = columns(.densest, windowWidth: windowWidth)
        return photos >= densest * (densestRows - 1) + 1 ? all : Array(all.dropLast())
    }

    /// The level of `levels` that shows `level`: itself, or the densest offered for a densest that is not.
    static func shown(_ level: GridLevel, in levels: [GridLevel]) -> GridLevel {
        if levels.contains(level) { return level }
        if level == .one { return levels.first ?? .three }
        return levels.last ?? .five
    }

    /// The level one step from `level` (1 smaller tiles, -1 larger) among `levels`; nil past either end.
    static func step(from level: GridLevel, by step: Int, in levels: [GridLevel]) -> GridLevel? {
        guard let index = levels.firstIndex(of: shown(level, in: levels)), levels.indices.contains(index + step) else {
            return nil
        }
        return levels[index + step]
    }

    /// The level whose count is nearest `count` in proportion, in a window `windowWidth` wide.
    static func nearest(count: Int, windowWidth: CGFloat) -> GridLevel {
        let wanted = log(Double(max(1, count)))
        return all.min { abs(log(Double(columns($0, windowWidth: windowWidth))) - wanted)
            < abs(log(Double(columns($1, windowWidth: windowWidth))) - wanted) } ?? .five
    }
}
