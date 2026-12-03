// The photo grid's labels at its two dense levels, as Photos has them on iOS 27: at the second-densest each month's
// name and year ("Dec 2025", the year paler), at the densest each year's, on a light rounded plate at the grid's leading
// edge, centred on the row the month or the year starts in, floating over the photos and scrolling with them. A label
// too near the one before it is left out, as Photos leaves one out. Their dates are the system's formatters', in the
// month's own time (Immich's timeline buckets are the photos' wall-clock months). Month Headings' rows give way to them
// at those levels (TimelineCollectionLayout). ARCHITECTURE.md, "The photo grid on the iPhone".

import SwiftUI
import UIKit

struct TimelineLabels {
    enum Kind {
        case months, years
    }

    struct Label {
        /// The month's or the year's first tile, in the grid's order.
        let start: Int
        let text: NSAttributedString
        /// The plate's size.
        let size: CGSize
    }

    private(set) var months: [Label] = []
    private(set) var years: [Label] = []
    /// What the labels are of: the months' first tiles and IDs, to know when they change.
    private(set) var key = 0

    /// The plate's height, its corners' radius, and its distance from the grid's leading edge, as Photos' (28, about 9
    /// and 16 points on an iPad's screenshot).
    static let height: CGFloat = 28
    static let cornerRadius: CGFloat = 9
    static let margin: CGFloat = 16
    /// The space between a plate's edges and its text, and the least between two labels, one under the other.
    private static let padding: CGFloat = 12
    static let gap: CGFloat = 4
    static let font = UIFont.systemFont(ofSize: 16, weight: .bold)

    init() {}

    /// The labels of a timeline's months; none for months that are no timeline's (a search's pages).
    init(months: [TimelineLayout.Month]) {
        var hasher = Hasher()
        let utc = TimeZone(identifier: "UTC") ?? .gmt
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        var lastYear: Int?
        for month in months {
            hasher.combine(month.start)
            hasher.combine(month.id)
            guard month.id.count >= 10, let date = ImmichDate.parse(String(month.id.prefix(10))) else { continue }
            self.months.append(Self.label(start: month.start, text: Self.monthText(date, utc)))
            let year = calendar.component(.year, from: date)
            if year != lastYear {
                lastYear = year
                let text = NSAttributedString(string: date.formatted(Date.FormatStyle(timeZone: utc).year()),
                                              attributes: [.font: Self.font, .foregroundColor: UIColor.label])
                years.append(Self.label(start: month.start, text: text))
            }
        }
        key = hasher.finalize()
    }

    func labels(_ kind: Kind) -> [Label] {
        kind == .months ? months : years
    }

    /// The month's short name and its year, the year paler, in the order and words the system's formatter gives.
    private static func monthText(_ date: Date, _ timeZone: TimeZone) -> NSAttributedString {
        let formatted = date.formatted(Date.FormatStyle(timeZone: timeZone).month(.abbreviated).year().attributed)
        let text = NSMutableAttributedString()
        for run in formatted.runs {
            let isYear = run.foundation.dateField == .year
            text.append(NSAttributedString(string: String(formatted[run.range].characters),
                                           attributes: [.font: font,
                                                        .foregroundColor: isYear ? UIColor.secondaryLabel : UIColor.label]))
        }
        return text
    }

    private static func label(start: Int, text: NSAttributedString) -> Label {
        let width = ceil(text.size().width) + 2 * padding
        return Label(start: start, text: text, size: CGSize(width: width, height: height))
    }
}

/// A label's cell: its text on a light plate of the system's thin material.
final class TimelineLabelCell: UICollectionViewCell {
    static let identifier = "label"

    private let plate = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    private let text = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        plate.frame = bounds
        plate.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        plate.layer.cornerRadius = TimelineLabels.cornerRadius
        plate.layer.cornerCurve = .continuous
        plate.clipsToBounds = true
        text.textAlignment = .center
        text.frame = plate.contentView.bounds
        text.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        plate.contentView.addSubview(text)
        contentView.addSubview(plate)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { nil }

    func show(_ label: NSAttributedString) {
        text.attributedText = label
    }

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        attributes
    }
}
