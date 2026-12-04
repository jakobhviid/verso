// The Search tab on iOS, the trailing tab with the search role (ARCHITECTURE.md, "Verso on the iPhone"), the root of
// the tab's stack. Before typing, suggestions as glass chips: quick filters, people with their faces, places, tags, and
// the recent searches (SearchHistory, as on the Mac); while typing, the suggestions that match; on Search, the results
// in place under the field: Immich's smart search, as the Mac's, or a search by its filters and mode once those are set
// (SearchFiltersSheet). A person, a place or a tag opens its page as a `Route` on the tab's stack. On a server without
// smart search, a search is by file name, as on the Mac (SearchQuery.clampMode). With Smart Albums on, Save as Smart
// Album keeps the results' search under a name (SmartAlbums).
//
// The order and the filters are the search's, before it runs and after. They are in one menu with View Options' face,
// where a photo page keeps its sort and filters, which over the results is the grid's own View Options: the bar then
// holds what the Library's does (View Options, Select), which is all the iPhone's has room for beside the title, and
// all the iPad's, whose buttons share the tab bar's row.

import SwiftUI

struct SearchTabView: View {
    let session: LibrarySession
    @State private var text = ""
    @State private var searchActive = false
    @FocusState private var fieldFocused: Bool
    /// The filters, mode and order the next search uses: set in the filters sheet or by a suggestion.
    @State private var filters = SearchQuery()
    /// The search whose results show; nil while the suggestions show.
    @State private var submitted: SearchQuery?
    @State private var history = SearchHistory()
    @State private var suggestions = SearchSuggestionsModel()
    @State private var showingFilters = false
    /// Find's askings (⌘F) answered, so each opens the field once.
    @State private var findsAnswered = 0
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(LibraryChrome.self) private var chrome: LibraryChrome?
    @Environment(\.accountInTopBar) private var accountInTopBar
    @Environment(\.pushRoute) private var pushRoute
    @AppStorage(SmartAlbums.enabledKey) private var smartAlbumsOn = false
    /// Save as Smart Album's sheet: the search's rules, with a name to give them.
    @State private var savingSmart: SmartAlbumDraft?
    /// The server's folders whose names hold a search's words, the first twelve, as cards above its results.
    @State private var resultFolders: [ExploreFolderNode] = []

    var body: some View {
        content
            .navigationTitle(tr("Search", comment: "The Search tab, or a search field's name, where the library is searched."))
            .toolbar { toolbar }
            // On the iPad the field shows under the bar, as Photos' Search has it there: in the bar it is folded into a
            // button of its own, which Find (⌘F) cannot unfold.
            .searchable(text: $text, isPresented: $searchActive,
                        placement: widthClass == .regular ? .navigationBarDrawer(displayMode: .always) : .automatic, prompt: prompt)
            // The bar stays while the field is up, on the iPhone as on the iPad: the field is up from the tab's first
            // tap and over a search's results, and the iPhone's own way, hiding the bar, would take the search's order
            // and filters and the grid's Select with it.
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .searchFocused($fieldFocused)
            .onSubmit(of: .search) { submit() }
            // Editing the text after a search goes back to the suggestions, until Search again.
            .onChange(of: text) { _, value in
                if let submitted, value != submitted.text { self.submitted = nil }
            }
            // Cancel ends the search: its text, filters and results go.
            .onChange(of: searchActive) { _, active in
                if !active { endSearch() }
            }
            .sheet(isPresented: $showingFilters) {
                SearchFiltersSheet(session: session, query: filtersForSheet, ratingsEnabled: suggestions.ratingsEnabled) { chosen in
                    filters = chosen
                    run(chosen)
                }
            }
            .sheet(item: $savingSmart) { draft in SmartAlbumSheet(session: session, draft: draft) }
            // Find (⌘F): the field, ready to type in.
            .onChange(of: chrome?.searchRequests ?? 0, initial: true) { _, requests in
                guard requests > findsAnswered else { return }
                findsAnswered = requests
                searchActive = true
                fieldFocused = true
                // The tab's first frame may not have its field yet: asked again once it has.
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    if !fieldFocused { fieldFocused = true }
                }
            }
            .task(id: session.user?.id) { history.load(session: session) }
            .task(id: session.services.reconnections) { await suggestions.load(session) }
            .task(id: submitted?.text) { await findResultFolders(submitted?.text ?? "") }
    }

    /// The folders whose names hold a search's words (ARCHITECTURE.md, "The server's folders").
    private func findResultFolders(_ words: String) async {
        guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let tree = await session.services.searchableFolders() else { resultFolders = []; return }
        let found = await tree.matching(words, limit: 12)
        if !Task.isCancelled { resultFolders = found }
    }

    // MARK: What shows

    @ViewBuilder
    private var content: some View {
        if let submitted {
            let source = source(for: submitted)
            AssetGridPage(session: session, source: source, title: submitted.text.isEmpty ? tr("Search",
                                                                                               comment: "The Search tab, or a search field's name, where the library is searched.") : submitted.text,
                          header: resultsHeader(submitted),
                          viewOptions: AnyView(optionsMenu(results: submitted)))
                .id(source)
        } else {
            SearchSuggestionsView(session: session, text: text, filters: filters, history: history, suggestions: suggestions,
                                  run: run, removeFilter: removeFilter, clearFilters: clearFilters)
        }
    }

    /// Over the results: the filters set, each to take off, what a date order does to smart search, and the folders
    /// whose names hold the words.
    private func resultsHeader(_ query: SearchQuery) -> AnyView? {
        let smartDateOrder = query.mode == .context && session.features.smartSearch && !query.text.isEmpty && query.sort != .automatic
        let folders = query.text.isEmpty ? [] : resultFolders
        guard !query.chips.isEmpty || smartDateOrder || !folders.isEmpty else { return nil }
        return AnyView(
            VStack(alignment: .leading, spacing: 8) {
                if !query.chips.isEmpty {
                    SearchFilterChips(query: query, remove: removeFilter, clear: clearFilters)
                }
                if smartDateOrder {
                    Text(tr("Showing up to the 500 most relevant smart search results, sorted by date.",
                            comment: "A note above a search's results when smart search's results are sorted by date: only the 500 that match best are shown."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                }
                if !folders.isEmpty {
                    SearchFolderCards(session: session, folders: folders, pushRoute: pushRoute)
                        .padding(.vertical, 4)
                }
            }
            .padding(.vertical, 8)
        )
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // Over the results the grid's bar is the bar, this menu its View Options (`content`).
        if submitted == nil {
            ToolbarItem(placement: .topBarTrailing) { optionsMenu(results: nil) }
            AccountToolbarItems(session: session, chrome: chrome, shown: accountInTopBar)
        }
    }

    /// The search's one menu: the order at the top, where a photo page's View Options has its sort, then the filters'
    /// sheet, and over a search's results Save as Smart Album and the grid's own view options. Tinted while a filter is
    /// on, as View Options is.
    private func optionsMenu(results: SearchQuery?) -> some View {
        Menu {
            Section(tr("Sort Results",
                       comment: "A group's title and a picker's name in the Search page's menu: the order a search's results are shown in.")) {
                sortPicker
            }
            Section {
                Button(tr("Filters…",
                          comment: "A menu item on the Search page that opens the sheet that sets a search's filters."),
                       systemImage: "line.3.horizontal.decrease.circle") { showingFilters = true }
                if let results, smartAlbumsOn {
                    Button(tr("Save as Smart Album",
                              comment: "A menu item over a search's results that keeps the search as a smart album, an album whose photos are the search's results."),
                           systemImage: "gearshape") { savingSmart = SmartAlbumDraft(newFrom: results) }
                }
            }
            if results != nil {
                // A search's results have no months to scroll through and do not open at their newest.
                GridViewOptionsSubmenu(offersDateScroller: false, offersNewestEnd: false)
            }
        } label: {
            GridOptionsLabel()
        }
        .gridOptionsTint(!filters.chips.isEmpty)
    }

    /// The search's order: before a search the one the next takes, after it the results sorted again.
    private var sortPicker: some View {
        Picker(tr("Sort Results",
                  comment: "A group's title and a picker's name in the Search page's menu: the order a search's results are shown in."), selection: Binding(get: { submitted?.sort ?? filters.sort }, set: { sort in
            filters.sort = sort
            guard var sorted = submitted else { return }
            sorted.sort = sort
            run(sorted)
        })) {
            ForEach(SearchSort.allCases) { sort in
                Text(sort.title).tag(sort)
            }
        }
        .pickerStyle(.inline)
    }

    /// The field's prompt says what it searches.
    private var prompt: Text {
        var mode = filters
        mode.clampMode(smartEnabled: session.features.smartSearch, ocrEnabled: session.features.ocr)
        switch mode.mode {
        case .context:
            return Text(tr("Search photos",
                           comment: "The Search page's search field's placeholder when it searches what is in the photos (smart search)."))
        case .fileName:
            return Text(tr("Search file names",
                           comment: "The Search page's search field's placeholder when it searches the photos' file names."))
        case .description:
            return Text(tr("Search descriptions",
                           comment: "The Search page's search field's placeholder when it searches the photos' descriptions."))
        case .ocr:
            return Text(tr("Search text in photos",
                           comment: "The Search page's search field's placeholder when it searches the text that shows in the photos."))
        }
    }

    // MARK: Searching

    /// The results' source: smart search for words alone, as the Mac searches them; the search by filters for anything
    /// more, or on a server without smart search.
    private func source(for query: SearchQuery) -> GridSource {
        if query.chips.isEmpty, query.mode == .context, query.sort == .automatic, session.features.smartSearch {
            return .search(query.text)
        }
        return .filteredSearch(query)
    }

    /// Search, from the keyboard: the field's words with the filters set.
    private func submit() {
        var query = filters
        query.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        run(query)
    }

    /// Shows a search's results and remembers it: from the field, a suggestion, a recent search or the filters.
    private func run(_ query: SearchQuery) {
        var query = query
        query.text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        query.clampMode(smartEnabled: session.features.smartSearch, ocrEnabled: session.features.ocr)
        guard !query.text.isEmpty || !query.chips.isEmpty else { return }
        var kept = query
        kept.text = ""
        filters = kept
        submitted = query
        text = query.text
        fieldFocused = false
        history.remember(query)
    }

    private func removeFilter(_ filter: SearchQuery.Filter) {
        filters.remove(filter)
        guard var query = submitted else { return }
        query.remove(filter)
        if query.text.isEmpty && query.chips.isEmpty { submitted = nil } else { run(query) }
    }

    private func clearFilters() {
        var cleared = SearchQuery()
        cleared.mode = filters.mode
        cleared.sort = filters.sort
        filters = cleared
        guard let query = submitted else { return }
        if query.text.isEmpty { submitted = nil } else {
            cleared.text = query.text
            run(cleared)
        }
    }

    private func endSearch() {
        submitted = nil
        text = ""
        var cleared = SearchQuery()
        cleared.mode = filters.mode
        filters = cleared
    }

    /// The filters sheet starts from the filters set, with the words in the field.
    private var filtersForSheet: SearchQuery {
        var query = filters
        query.text = text
        return query
    }
}
