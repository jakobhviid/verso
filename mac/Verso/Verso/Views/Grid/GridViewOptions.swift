import SwiftUI

/// Grid pages: the View Options menu (GridArrangement), with the options the page offers. Takes only
/// stable inputs: on macOS 15 a toolbar item whose inputs change is rebuilt, which closes its menu.
struct GridViewOptions: View {
    let page: GridPage
    @AppStorage private var show: GridShow
    @AppStorage private var mediaType: GridMediaType
    @AppStorage private var sortBy: GridSortBy
    @AppStorage private var order: GridOrder
    @AppStorage private var location: GridLocation
    @AppStorage(TimelineRail.shownKey) private var showsDateScroller = true
    @AppStorage(GridNewestEnd.storageKey) private var newestEnd = GridNewestEnd.bottom
    @AppStorage(GridMonthHeadings.storageKey) private var monthHeadings = false

    init(page: GridPage) {
        self.page = page
        _show = AppStorage(wrappedValue: .all, page.key("show"))
        _mediaType = AppStorage(wrappedValue: .all, page.key("mediaType"))
        _sortBy = AppStorage(wrappedValue: .dateTaken, page.key("sortBy"))
        _order = AppStorage(wrappedValue: .newestFirst, page.key("order"))
        _location = AppStorage(wrappedValue: page.defaultLocation, page.key("location"))
    }

    var body: some View {
        Menu {
            if page.offersLocationFilter {
                Picker("Show", selection: $location) {
                    ForEach(GridLocation.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            }
            if page.offersFavoritesFilter {
                Picker("Show", selection: $show) {
                    ForEach(GridShow.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            }
            if page.offersMediaTypeFilter {
                Picker("Media Type", selection: $mediaType) {
                    ForEach(GridMediaType.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            }
            if page.offersSortBy {
                // Photos or videos only come from search, which can't order by upload date.
                let dateAdded = mediaType == .all
                Picker("Sort By", selection: Binding(get: { dateAdded ? sortBy : .dateTaken }, set: { sortBy = $0 })) {
                    ForEach(GridSortBy.allCases) { option in
                        Text(option.title).tag(option).disabled(option == .dateAdded && !dateAdded)
                    }
                }
                .pickerStyle(.inline)
            }
            if page.opensAtNewest {
                // One setting for every page that opens at its newest photos, in place of their Order.
                Picker("Newest Photos", selection: $newestEnd) {
                    ForEach(GridNewestEnd.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            } else if page.offersOrder {
                Picker("Order", selection: $order) {
                    ForEach(GridOrder.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            }
            Divider()
            Toggle("Month Headings", isOn: $monthHeadings) // Also View > Show Month Headings
            Toggle("Date Scroller", isOn: $showsDateScroller) // Also View > Show Date Scroller
        } label: {
            let filtered = GridArrangement(page: page, show: show, mediaType: mediaType, location: location).isFiltered
            Label("View Options", systemImage: filtered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
        }
        .help("View Options")
    }
}

/// Reloads a grid when its page's view options change, in this window or another.
struct GridViewOptionsReloader: ViewModifier {
    let model: AssetGridModel
    @AppStorage private var show: GridShow
    @AppStorage private var mediaType: GridMediaType
    @AppStorage private var sortBy: GridSortBy
    @AppStorage private var order: GridOrder
    @AppStorage private var location: GridLocation
    @AppStorage(GridNewestEnd.storageKey) private var newestEnd = GridNewestEnd.bottom

    init(page: GridPage, model: AssetGridModel) {
        self.model = model
        _show = AppStorage(wrappedValue: .all, page.key("show"))
        _mediaType = AppStorage(wrappedValue: .all, page.key("mediaType"))
        _sortBy = AppStorage(wrappedValue: .dateTaken, page.key("sortBy"))
        _order = AppStorage(wrappedValue: .newestFirst, page.key("order"))
        _location = AppStorage(wrappedValue: page.defaultLocation, page.key("location"))
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: GridArrangement(show: show, mediaType: mediaType, sortBy: sortBy, order: order, location: location)) {
                Task { await model.reload() }
            }
            // The order a page that opens at its newest photos reads them in (GridArrangement).
            .onChange(of: newestEnd) {
                Task { await model.loadIfNeeded() }
            }
    }
}

extension View {
    @ViewBuilder
    func gridViewOptionsReloader(_ model: AssetGridModel) -> some View {
        if let page = model.source.gridPage {
            modifier(GridViewOptionsReloader(page: page, model: model))
        } else if model.source.opensAtNewest {
            modifier(GridNewestEndReloader(model: model))
        } else {
            self
        }
    }
}

/// Reloads Recently Deleted, which has no view options, when Newest at the Bottom or at the Top changes.
struct GridNewestEndReloader: ViewModifier {
    let model: AssetGridModel
    @AppStorage(GridNewestEnd.storageKey) private var newestEnd = GridNewestEnd.bottom

    func body(content: Content) -> some View {
        content.onChange(of: newestEnd) {
            Task { await model.loadIfNeeded() }
        }
    }
}

extension GridPage {
    /// Back to all items, from an empty filtered page.
    func showAllItems(defaults: UserDefaults = .standard) {
        defaults.set(GridShow.all.rawValue, forKey: key("show"))
        defaults.set(GridMediaType.all.rawValue, forKey: key("mediaType"))
        defaults.set(GridLocation.all.rawValue, forKey: key("location"))
    }
}
