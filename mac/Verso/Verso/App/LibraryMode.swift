import Foundation

/// Library's Years, Months and All Photos, as in Photos. What Years and Months show is arranged by the shared core
/// (`overviewYears` and `overviewPicks`, verso-core's `overview` through the bridge), as on Linux.
enum LibraryMode: String, CaseIterable, Identifiable {
    case years, months, all
    var id: Self { self }
    var title: String {
        switch self {
        case .years: tr("Years", comment: "In the Library's toolbar: the choice that shows the library by year.")
        case .months: tr("Months", comment: "In the Library's toolbar: the choice that shows the library by month.")
        case .all: tr("All Photos", comment: "In the Library's toolbar: the choice that shows every photo in one grid.")
        }
    }
}
