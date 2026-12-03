import CoreGraphics

/// A photo grid's tiles at one zoom level and width, on the Mac and the iPhone alike: how many a row holds, their side,
/// and a row's height with the space after it. Both apps count their levels in tiles a row (`GridLevel`: the iPhone's
/// `GridZoom`, the Mac's `MacGridZoom`) and lay a row out the same way.
struct GridTileMetrics: Equatable {
    let columns: Int
    let side: CGFloat
    let spacing: CGFloat
    var pitch: CGFloat { side + spacing }

    init(columns: Int, width: CGFloat, spacing: CGFloat) {
        self.columns = max(1, columns)
        self.spacing = spacing
        side = max(1, (width - spacing * CGFloat(self.columns - 1)) / CGFloat(self.columns))
    }
}

/// A level of the photo grid, as Photos has them: a count of photos a row, or one of the two dense levels, whose counts
/// follow from the width (on the iPhone the grid's, on the Mac the window's). Kept by its name, so a level means the
/// same whichever way a device is turned or however wide a window is. The iPhone has 1, 3 and 5 (and on an iPad on its
/// side 7 and 9), the Mac 3 to 9; both have the dense two.
enum GridLevel: String, CaseIterable {
    case one = "1", three = "3", five = "5", seven = "7", nine = "9"
    case dense, densest

    /// The two levels of small tiles that touch, with their months' or years' labels.
    var isDense: Bool { self == .dense || self == .densest }

    /// The odd count nearest `wanted` in proportion, as Photos' dense counts are odd: 15 for 14.4, 31 for 30, 13 for
    /// 13.9.
    static func oddCount(_ wanted: CGFloat) -> Int {
        let below = max(1, Int(wanted) % 2 == 1 ? Int(wanted) : Int(wanted) - 1)
        let above = below + 2
        return Double(wanted) / Double(below) <= Double(above) / Double(wanted) ? below : above
    }
}
