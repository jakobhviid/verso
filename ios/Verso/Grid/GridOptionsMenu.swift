// A photo page's View Options on iOS, as Photos' filter button has them (ARCHITECTURE.md, "Verso on the iPhone"): one
// glass menu in the top toolbar, the horizontal lines tinted while a filter is on. At the top the sort, Added or
// Captured, as two large buttons side by side; then "Filter:" with what the page can show; Order where the page reads
// down from the top; and a View Options submenu with the aspect ratio grid, and on a grid of months Month Headings
// (GridMonthHeadings) and the date scroller, and on a timeline Newest at the Bottom or at the Top (GridNewestEnd).
//
// What a page offers is the Mac's (GridPage, GridArrangement, mac/Verso/Verso/Views/Grid/GridViewOptions.swift): the
// settings are kept per page under the Mac's keys, and the grid model reads them on every reload, so a change reloads
// the page's grid (GridOptionsReloader). A page with no GridPage (an album, a search, a link) has the View Options
// submenu alone. A page that opens at its newest photos, as Photos' library, offers no Order: its newest are at the
// end Newest at the Bottom or at the Top puts them, whichever order the Mac keeps for it. The Library's own menu is
// LibraryOptionsMenu, from these pieces.

import SwiftUI

/// The settings key of a page's view option, or one no page uses for a page without view options.
private func gridOptionKey(_ page: GridPage?, _ setting: String) -> String {
    page?.key(setting) ?? "grid.none.\(setting)"
}

struct GridOptionsMenu: View {
    let page: GridPage?
    /// The page reads down from the top, where the order decides what comes first.
    let readsDown: Bool
    /// The grid's photos are a timeline's, by month, which the date scroller goes through.
    let offersDateScroller: Bool
    /// The page opens at its newest photos, at the end GridNewestEnd chooses.
    let offersNewestEnd: Bool
    @AppStorage private var show: GridShow
    @AppStorage private var mediaType: GridMediaType
    @AppStorage private var sortBy: GridSortBy
    @AppStorage private var order: GridOrder
    @AppStorage private var location: GridLocation

    init(page: GridPage?, readsDown: Bool, offersDateScroller: Bool, offersNewestEnd: Bool) {
        self.page = page
        self.readsDown = readsDown
        self.offersDateScroller = offersDateScroller
        self.offersNewestEnd = offersNewestEnd
        _show = AppStorage(wrappedValue: .all, gridOptionKey(page, "show"))
        _mediaType = AppStorage(wrappedValue: .all, gridOptionKey(page, "mediaType"))
        _sortBy = AppStorage(wrappedValue: .dateTaken, gridOptionKey(page, "sortBy"))
        _order = AppStorage(wrappedValue: .newestFirst, gridOptionKey(page, "order"))
        _location = AppStorage(wrappedValue: page?.defaultLocation ?? .all, gridOptionKey(page, "location"))
    }

    var body: some View {
        Menu {
            if let page {
                if page.offersSortBy {
                    // Photos or videos alone come from search, which cannot order by the date added.
                    GridSortControl(sortBy: $sortBy, dateAddedAvailable: !page.offersMediaTypeFilter || mediaType == .all)
                }
                filters(page)
                if readsDown && page.offersOrder {
                    Section {
                        Picker(tr("Order",
                                  comment: "A picker in a photo page's View Options: the order its photos are shown in, newest or oldest first."),
                               selection: $order) {
                            ForEach(GridOrder.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .pickerStyle(.inline)
                    }
                }
            }
            GridViewOptionsSubmenu(offersDateScroller: offersDateScroller, offersNewestEnd: offersNewestEnd)
        } label: {
            GridOptionsLabel()
        }
        .gridOptionsTint(isFiltered)
    }

    /// One filter at a time, as Photos' Library has them: everything, the favourites, or one kind of photo.
    @ViewBuilder
    private func filters(_ page: GridPage) -> some View {
        if page.offersLocationFilter {
            Section(tr("Filter:",
                       comment: "A group's heading in a page's View Options menu, above what the page can be narrowed to show.")) {
                Picker(tr("Location",
                          comment: "A picker in a photo page's View Options that narrows the photos by whether they have a place: every photo, or those without one."),
                       selection: $location) {
                    ForEach(GridLocation.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.inline)
            }
        }
        if page.offersFavoritesFilter || page.offersMediaTypeFilter {
            Section(tr("Filter:",
                       comment: "A group's heading in a page's View Options menu, above what the page can be narrowed to show.")) {
                GridFilterToggle(title: tr("All Items",
                                           comment: "A filter in a photo page's View Options that shows every photo and video, none left out."),
                                 systemImage: "square.grid.3x3",
                                 isOn: show == .all && mediaType == .all) { choose(show: .all, mediaType: .all) }
                if page.offersFavoritesFilter {
                    GridFilterToggle(title: tr("Favorites", context: "filter",
                                                comment: "A filter that shows only the photos marked as favorites, as a switch or a search suggestion."),
                                     systemImage: "heart",
                                     isOn: show == .favorites) { choose(show: .favorites, mediaType: .all) }
                }
                if page.offersMediaTypeFilter {
                    Menu(tr("Media Types",
                            comment: "A submenu in a photo page's View Options with the filters for photos only or videos only."),
                         systemImage: "photo.on.rectangle.angled") {
                        GridFilterToggle(title: tr("Photos", context: "filter",
                                                   comment: "A filter that shows photos only, not videos, as a choice, a switch or a search suggestion."),
                                         systemImage: "photo",
                                         isOn: mediaType == .photos) { choose(show: .all, mediaType: .photos) }
                        GridFilterToggle(title: tr("Videos", context: "filter",
                                                   comment: "A filter that shows videos only, not photos, as a choice, a switch or a search suggestion."),
                                         systemImage: "video",
                                         isOn: mediaType == .videos) { choose(show: .all, mediaType: .videos) }
                    }
                }
            }
        }
    }

    private func choose(show newShow: GridShow, mediaType newType: GridMediaType) {
        show = newShow
        mediaType = newType
    }

    private var isFiltered: Bool {
        guard let page else { return false }
        return GridArrangement(page: page, show: show, mediaType: mediaType, location: location).isFiltered
    }
}

/// The sort at the top of View Options, as Photos has it: Added and Captured, two large buttons side by side, the one
/// in use selected.
struct GridSortControl: View {
    @Binding var sortBy: GridSortBy
    /// Date Added can order these photos (it cannot photos or videos alone, which come from search).
    let dateAddedAvailable: Bool

    var body: some View {
        ControlGroup {
            Toggle(isOn: chosen(.dateAdded)) {
                Label(tr("Added",
                         comment: "One of two buttons side by side at the top of View Options: sorts the photos by the date they were added to Immich. Short."),
                      systemImage: "clock")
            }
            .disabled(!dateAddedAvailable)
            .accessibilityLabel(tr("Sort by Date Added",
                                   comment: "VoiceOver's label for the View Options button that sorts the photos by the date they were added."))
            Toggle(isOn: chosen(.dateTaken)) {
                Label(tr("Captured",
                         comment: "One of two buttons side by side at the top of View Options: sorts the photos by the date they were taken. Short."),
                      systemImage: "camera")
            }
            .accessibilityLabel(tr("Sort by Date Captured",
                                   comment: "VoiceOver's label for the View Options button that sorts the photos by the date they were taken."))
        }
    }

    private func chosen(_ option: GridSortBy) -> Binding<Bool> {
        Binding(get: { (dateAddedAvailable ? sortBy : .dateTaken) == option },
                set: { on in if on { sortBy = option } })
    }
}

/// A filter in View Options: a check mark while it is the one shown, choosing it on a tap.
struct GridFilterToggle: View {
    let title: String
    let systemImage: String
    let isOn: Bool
    let choose: () -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { on in if on { choose() } })) {
            Label(title, systemImage: systemImage)
        }
    }
}

/// View Options' own submenu: square tiles or the whole photo in each, Month Headings and the date scroller where the
/// grid has months, and on a page that opens at its newest photos the end they are at.
struct GridViewOptionsSubmenu: View {
    /// The grid's photos are in months: Month Headings and the date scroller.
    let offersDateScroller: Bool
    let offersNewestEnd: Bool
    @AppStorage(GridTile.aspectRatioKey) private var fitsWhole = false
    @AppStorage(GridMonthHeadings.storageKey) private var monthHeadings = false
    @AppStorage(DateScroller.shownKey) private var showsDateScroller = true
    @AppStorage(GridZoom.pinchesOnKey) private var pinchesToMonths = true

    var body: some View {
        Section {
            Menu(tr("View Options",
                    comment: "The menu of a photo page's sort, filters and look, as a button in the page's bar and a submenu in it.")) {
                GridZoomButtons()
                Toggle(tr("Aspect Ratio Grid",
                          comment: "A switch in View Options that shows each photo whole in its tile, rather than cropped to a square."),
                       systemImage: "aspectratio", isOn: $fitsWhole)
                if offersDateScroller {
                    Toggle(tr("Month Headings",
                              comment: "A switch in View Options that puts each month's name above its photos in a timeline."),
                           systemImage: "calendar.day.timeline.leading", isOn: $monthHeadings)
                    Toggle(tr("Date Scroller",
                              comment: "The handle at the side of a timeline that scrolls it by month, as a view option's switch and VoiceOver's label."),
                           systemImage: "calendar", isOn: $showsDateScroller)
                    Toggle(tr("Pinch to Months and Years",
                              comment: "A switch in View Options: whether pinching in at the smallest photos goes on to the Library's Months, and from there to Years."),
                           systemImage: "square.grid.3x3.square", isOn: $pinchesToMonths)
                }
                if offersNewestEnd {
                    GridNewestEndPicker()
                }
            }
        }
    }
}

/// Zoom In and Zoom Out at the top of View Options, as Photos has them: one level of the grid's at a time, as a pinch
/// goes, each where there is a level that way. The grid makes the pinch's motion about the middle of the view
/// (TimelineCollection).
struct GridZoomButtons: View {
    @AppStorage(GridZoom.storageKey) private var level = GridZoom.defaultLevel

    var body: some View {
        if let ladder = GridZoomLadder.shared.ladder {
            let index = ladder.index(of: level)
            Section {
                if index > 0 {
                    Button(tr("Zoom In",
                              comment: "A menu item in a photo page's View Options that shows larger photos, fewer of them a row."),
                           systemImage: "plus.magnifyingglass") { level = ladder.levels[index - 1] }
                }
                if index + 1 < ladder.levels.count {
                    Button(tr("Zoom Out",
                              comment: "A menu item in a photo page's View Options that shows smaller photos, more of them a row."),
                           systemImage: "minus.magnifyingglass") { level = ladder.levels[index + 1] }
                }
            }
        }
    }
}

/// The View Options button's face: Photos' horizontal lines.
struct GridOptionsLabel: View {
    var body: some View {
        Label(tr("View Options",
                 comment: "The menu of a photo page's sort, filters and look, as a button in the page's bar and a submenu in it."), systemImage: "line.3.horizontal.decrease")
    }
}

extension View {
    /// The View Options button in the accent colour while a filter is on, as Photos tints its filter button. A toolbar's
    /// menu keeps its own glass under `.glassProminent`, so the prominent bordered style tints it.
    @ViewBuilder
    func gridOptionsTint(_ filtered: Bool) -> some View {
        if filtered {
            buttonStyle(.borderedProminent)
                .tint(.accentColor)
                .accessibilityValue(tr("Filtered",
                                       comment: "VoiceOver's value for the View Options button while a filter hides some of the page's photos."))
        } else {
            self
        }
    }
}

/// Reloads a page's grid when its view options change, from its own menu or any other page of the same kind, as the
/// Mac's GridViewOptionsReloader does. The model reads the options again only when they differ from those it read last.
struct GridOptionsReloader: ViewModifier {
    let model: AssetGridModel
    @AppStorage private var show: GridShow
    @AppStorage private var mediaType: GridMediaType
    @AppStorage private var sortBy: GridSortBy
    @AppStorage private var order: GridOrder
    @AppStorage private var location: GridLocation
    @AppStorage private var owner: GridOwner

    init(model: AssetGridModel) {
        self.model = model
        let page = model.source.gridPage
        _show = AppStorage(wrappedValue: .all, gridOptionKey(page, "show"))
        _mediaType = AppStorage(wrappedValue: .all, gridOptionKey(page, "mediaType"))
        _sortBy = AppStorage(wrappedValue: .dateTaken, gridOptionKey(page, "sortBy"))
        _order = AppStorage(wrappedValue: .newestFirst, gridOptionKey(page, "order"))
        _location = AppStorage(wrappedValue: page?.defaultLocation ?? .all, gridOptionKey(page, "location"))
        _owner = AppStorage(wrappedValue: .anyone, gridOptionKey(page, "owner"))
    }

    func body(content: Content) -> some View {
        content.onChange(of: GridArrangement(show: show, mediaType: mediaType, sortBy: sortBy, order: order, location: location,
                                             owner: owner)) {
            guard model.source.gridPage != nil else { return }
            Task { await model.loadIfNeeded() }
        }
    }
}
