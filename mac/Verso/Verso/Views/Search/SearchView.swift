import SwiftUI

struct SearchView: View {
    @Environment(LibrarySession.self) private var session
    let text: String
    var chooseText: (String) -> Void = { _ in }
    @State private var query = SearchQuery()
    @State private var draft = SearchQuery()
    @Binding var showFilters: Bool
    @State private var ratingsEnabled = false
    @State private var history = SearchHistory()
    @State private var explore: [SearchExploreGroup] = []
    @AppStorage(SmartAlbums.enabledKey) private var smartAlbumsOn = false
    /// Save as Smart Album's sheet: the search's rules, with a name to give them.
    @State private var savingSmart: SmartAlbumDraft?
    /// The server's folders whose names hold the words searched for, the first twelve, as cards above the results.
    @State private var folders: [ExploreFolderNode] = []

    var body: some View {
        VStack(spacing: 0) {
            if query.text.isEmpty && query.chips.isEmpty {
                SearchLandingView(
                    pipeline: session.pipeline, query: query,
                    recent: history.entries, places: Array(explore.flatMap(\.items).filter { $0.data.visibility != "locked" }.prefix(12)),
                    controls: searchScopeControls, select: selectQuery, clearHistory: history.clear)
                .pageToolbar("searchLanding")
            } else {
                AssetGridContainer(source: .filteredSearch(query), title: Text(tr("Search", context: "page", comment: "The toolbar button that opens Search; also its tooltip and the title of the Search page.")), scrollingHeader: folderCards) {
                    searchControls
                }
            }
        }
        .navigationTitle(tr("Search", context: "page", comment: "The toolbar button that opens Search; also its tooltip and the title of the Search page."))
        .navigationSubtitle(query.text)
        .onChange(of: showFilters) { _, showing in if showing { draft = query } }
        .sheet(isPresented: $showFilters) {
            SearchFiltersView(query: $draft, ratingsEnabled: ratingsEnabled) {
                query = draft; showFilters = false
            }
        }
        .sheet(item: $savingSmart) { draft in SmartAlbumEditor(draft: draft) }
        .task {
            query.text = text
            query.clampMode(smartEnabled: session.features.smartSearch, ocrEnabled: session.features.ocr)
            if showFilters { draft = query }
            history.load(session: session)
            history.remember(query)
            async let preferences = try? session.client.searchPreferences()
            async let suggestions = try? session.client.searchExplore()
            ratingsEnabled = await preferences?.ratings?.enabled ?? false
            // Explore is places in v3.3.5; only expose fields we can search accurately.
            explore = await suggestions?.filter { $0.fieldName == "exifInfo.city" } ?? []
        }
        .onChange(of: text) { _, value in query.text = value }
        .onChange(of: query) { _, value in history.remember(value) }
        .task(id: query.text) { await findFolders(query.text) }
        // A folder's card above the results opens its page here, as on Folders.
        .navigationDestination(for: ExploreFolderNode.self) { node in
            ExploreFolderView(node: node)
        }
    }

    /// The folders whose names hold the words, from the server's folders as Folders last read them, or read now.
    private func findFolders(_ words: String) async {
        guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { folders = []; return }
        guard let tree = await session.services.searchableFolders() else { folders = []; return }
        let found = await tree.matching(words, limit: 12)
        if !Task.isCancelled { folders = found }
    }

    private func selectQuery(_ value: SearchQuery) {
        query = value
        query.clampMode(smartEnabled: session.features.smartSearch, ocrEnabled: session.features.ocr)
        chooseText(query.text)
    }

    private var searchScopeControls: some View {
        HStack(spacing: 10) {
            Text(tr("Search by", comment: "On the Search page, before the choice of what the words are matched against (Context, File Name...).")).foregroundStyle(.secondary)
            Picker(tr("Search mode", comment: "On the Search page: the accessibility label of the choice of what the words are matched against."), selection: $query.mode) {
                ForEach(SearchMode.allCases.filter { ($0 != .context || session.features.smartSearch) && ($0 != .ocr || session.features.ocr) }) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .labelsHidden().frame(width: 170)
            .accessibilityLabel(tr("Search mode", comment: "On the Search page: the accessibility label of the choice of what the words are matched against."))
            Button { draft = query; showFilters = true } label: {
                Label(tr("Filters", comment: "On the Search page: a button that opens the sheet of search filters."), systemImage: "line.3.horizontal.decrease")
            }
        }
    }

    private var resultOptions: some View {
        HStack(spacing: 12) {
            Menu {
                Picker(tr("Sort Results", comment: "On the Search page: the label of the menu of the results' order."), selection: $query.sort) {
                    ForEach(SearchSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(query.sort.title, systemImage: "arrow.up.arrow.down")
            }
            .fixedSize()
            .accessibilityLabel(tr("Sort Results", comment: "On the Search page: the label of the menu of the results' order."))
            .help(tr("Default order uses relevance for smart search and newest first for other searches. Date sorting uses up to the 500 most relevant smart search results.", comment: "On the Search page: the tooltip of the menu of the results' order."))
            if smartAlbumsOn {
                Button { savingSmart = SmartAlbumDraft(newFrom: query) } label: {
                    Label(tr("Save as Smart Album", comment: "On the Search page: a button that keeps the search as a smart album, Verso's saved search shown among the albums; also its tooltip."), systemImage: "gearshape").labelStyle(.iconOnly)
                }
                .help(tr("Save as Smart Album", comment: "On the Search page: a button that keeps the search as a smart album, Verso's saved search shown among the albums; also its tooltip."))
            }
            Menu {
                ForEach(Array(history.entries.enumerated()), id: \.offset) { _, entry in
                    Button(([entry.text] + entry.chips).filter { !$0.isEmpty }.joined(separator: ", ")) { selectQuery(entry) }
                }
                Divider()
                Button(tr("Clear History", comment: "A button that forgets the searches made before."), role: .destructive) { history.clear() }
            } label: {
                Label(tr("Recent Searches", comment: "The heading of the searches made before, on Search's page and in its toolbar menu."), systemImage: "clock").labelStyle(.iconOnly)
            }
            .disabled(history.entries.isEmpty)
            .help(tr("Recent Searches", comment: "The heading of the searches made before, on Search's page and in its toolbar menu."))
        }
    }

    private var searchControls: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    searchScopeControls
                    Spacer(minLength: 16)
                    resultOptions
                }
                VStack(alignment: .leading, spacing: 10) {
                    searchScopeControls
                    HStack { Spacer(); resultOptions }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            if !query.chips.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(query.filterChips, id: \.id) { chip in
                            HStack(spacing: 4) {
                                Button(chip.title) { draft = query; showFilters = true }
                                Button { query.remove(chip.id) } label: { Image(systemName: "xmark.circle.fill") }
                                    .accessibilityLabel(tr("Remove {filter} filter", ["filter": chip.title], comment: "On the Search page: the accessibility label of the button on a filter's chip that removes it. {filter} is the chip's text, as Favorites."))
                            }
                            .buttonStyle(.plain).padding(6).background(.quaternary, in: Capsule())
                        }
                        Button(tr("Clear Filters", comment: "On the Search page: a button that removes every filter, keeping the words.")) {
                            let text = query.text; let mode = query.mode; let sort = query.sort
                            var cleared = SearchQuery(); cleared.text = text; cleared.mode = mode; cleared.sort = sort
                            query = cleared
                        }
                    }.padding(.horizontal, 16).padding(.bottom, 8)
                }
            }
            if query.mode == .context && session.features.smartSearch && !query.text.isEmpty && query.sort != .automatic {
                Text(tr("Showing up to the 500 most relevant smart search results, sorted by date.", comment: "On the Search page, when smart search results are sorted by date."))
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.bottom, 8)
            }
            Divider()
        }
    }

    /// The folders found, above the results and scrolling away with them, under the controls that stay.
    private var folderCards: AnyView? {
        guard !query.text.isEmpty && !folders.isEmpty else { return nil }
        return AnyView(SearchFolderCards(folders: folders).padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8))
    }
}
