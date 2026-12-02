import AppKit
import SwiftUI

/// The window's search field and what it searches for. The window owns one and hands it to its pages.
@MainActor @Observable final class SearchFieldModel {
    var text = ""
    private(set) var submissions = 0
    /// In a narrow window the field is a button until it is clicked, and again once it is left empty.
    var expanded = false
    /// The field takes the keyboard when it next updates (⌘F, or the button in a narrow window).
    var pendingFocus = false
    /// A folder chosen among the suggestions under the field, for the window to open on Folders; nil once opened.
    var folderToOpen: ExploreFolderNode?

    /// Return or the clear button.
    func submit(_ text: String) {
        self.text = text
        submissions += 1
    }

    func focus() {
        expanded = true
        pendingFocus = true
    }
}

/// A plain toolbar item rather than `.searchable`: in a customizable toolbar the system search item made AppKit throw
/// while laying out the toolbar. Each page ends its toolbar with it (see `pageToolbar`), so it stays at the trailing
/// edge, where every page puts it.
struct SearchToolbarItem: CustomizableToolbarContent {
    var body: some CustomizableToolbarContent {
        // Its own capsule, apart from the buttons before it.
        if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
        ToolbarItem(id: "search") { SearchToolbarField() }
    }
}

private struct SearchToolbarField: View {
    @Environment(SearchFieldModel.self) private var model: SearchFieldModel?
    @Environment(LibrarySession.self) private var session
    @Environment(\.toolbarCompact) private var compact

    var body: some View {
        if let model, compact, !model.expanded, model.text.isEmpty {
            Button { model.focus() } label: { Label(tr("Search", context: "page", comment: "The toolbar button that opens Search; also its tooltip and the title of the Search page."), systemImage: "magnifyingglass") }
                .help(tr("Search", context: "page", comment: "The toolbar button that opens Search; also its tooltip and the title of the Search page."))
        } else if let model {
            NativeSearchField(model: model, prompt: session.features.smartSearch ? tr("Search photos", comment: "The placeholder of the toolbar's search field, when the server has smart search.") : tr("Search file names", comment: "The placeholder of the toolbar's search field, when the server has no smart search."),
                              services: session.services)
                .frame(minWidth: 140, idealWidth: 200, maxWidth: 320)
                .help(tr("Search", context: "page", comment: "The toolbar button that opens Search; also its tooltip and the title of the Search page."))
        }
    }
}

private struct NativeSearchField: NSViewRepresentable {
    let model: SearchFieldModel
    let prompt: String
    /// The account's, whose folders the suggestions under the field find by name.
    let services: AccountServices

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = prompt
        field.sendsWholeSearchString = true
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submit(_:))
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.model = model
        context.coordinator.services = services
        if field.stringValue != model.text {
            field.stringValue = model.text
            // The text set from elsewhere (another page chosen, a recent search): what was suggested for the old goes.
            context.coordinator.suggestions.hide()
        }
        if field.placeholderString != prompt { field.placeholderString = prompt }
        if model.pendingFocus {
            DispatchQueue.main.async {
                model.pendingFocus = false
                field.window?.makeFirstResponder(field)
            }
        }
    }

    static func dismantleNSView(_ field: NSSearchField, coordinator: Coordinator) {
        coordinator.suggestions.hide()
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model, services: services) }

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        var model: SearchFieldModel
        var services: AccountServices
        let suggestions = SearchSuggestionsPanel()
        private var finding: Task<Void, Never>?

        init(model: SearchFieldModel, services: AccountServices) {
            self.model = model
            self.services = services
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            model.text = field.stringValue
            suggest(field.stringValue, under: field)
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            finding?.cancel()
            suggestions.hide()
            guard let field = notification.object as? NSSearchField, field.stringValue.isEmpty else { return }
            model.expanded = false
        }

        /// The arrows move through the suggestions, Return opens the one chosen, and Escape closes them, while they show.
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard suggestions.isShown else { return false }
            switch selector {
            case #selector(NSResponder.moveDown(_:)): suggestions.move(by: 1); return true
            case #selector(NSResponder.moveUp(_:)): suggestions.move(by: -1); return true
            case #selector(NSResponder.insertNewline(_:)):
                guard let folder = suggestions.highlighted else { suggestions.hide(); return false }
                open(folder)
                return true
            case #selector(NSResponder.cancelOperation(_:)): suggestions.hide(); return true
            default: return false
            }
        }

        @objc func submit(_ field: NSSearchField) {
            finding?.cancel()
            suggestions.hide()
            model.submit(field.stringValue)
        }

        /// The folders whose names hold the words typed, the first five, under the field a moment after typing stops.
        private func suggest(_ text: String, under field: NSSearchField) {
            finding?.cancel()
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { suggestions.hide(); return }
            let services = services
            finding = Task { [weak self, weak field] in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let tree = await services.searchableFolders() else { return }
                let found = await tree.matching(text, limit: 5)
                guard !Task.isCancelled, let self, let field, field.currentEditor() != nil else { return }
                if found.isEmpty { self.suggestions.hide() } else {
                    self.suggestions.show(found, under: field) { [weak self] folder in self?.open(folder) }
                }
            }
        }

        private func open(_ folder: ExploreFolderNode) {
            finding?.cancel()
            suggestions.hide()
            model.folderToOpen = folder
        }
    }
}

/// What the search field suggests while typing, in a list under it as Photos has one: the server's folders whose names
/// hold the words typed, the first five under Folders (ARCHITECTURE.md, "The server's folders"). A window of its own
/// that never takes the keyboard, so typing goes on in the field, whose arrows, Return and Escape move through it.
@MainActor final class SearchSuggestionsPanel {
    private var panel: NSPanel?
    private var folders: [ExploreFolderNode] = []
    private var choose: (ExploreFolderNode) -> Void = { _ in }
    private var highlight: Int?
    private var observers: [NSObjectProtocol] = []

    var isShown: Bool { panel?.isVisible == true }
    var highlighted: ExploreFolderNode? { highlight.map { folders[$0] } }

    func show(_ folders: [ExploreFolderNode], under field: NSSearchField, choose: @escaping (ExploreFolderNode) -> Void) {
        guard let window = field.window else { return }
        if folders != self.folders { highlight = nil }
        self.folders = folders
        self.choose = choose
        let panel = panel ?? makePanel()
        self.panel = panel
        render()
        let fieldFrame = window.convertToScreen(field.convert(field.bounds, to: nil))
        let width = max(fieldFrame.width, 320)
        let height = panel.contentView?.fittingSize.height ?? 0
        panel.setFrame(NSRect(x: fieldFrame.maxX - width, y: fieldFrame.minY - height - 6, width: width, height: height), display: true)
        if panel.parent == nil {
            window.addChildWindow(panel, ordered: .above)
            // Leaving the window, or resizing it, which moves the field, closes the list.
            observers = [NSWindow.didResignKeyNotification, NSWindow.didResizeNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.hide() }
                }
            }
        }
        panel.orderFront(nil)
    }

    func hide() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        highlight = nil
    }

    /// The arrows: the next or the previous folder, from none to the first or the last.
    func move(by step: Int) {
        guard !folders.isEmpty else { return }
        if let highlight {
            self.highlight = min(max(highlight + step, 0), folders.count - 1)
        } else {
            highlight = step > 0 ? 0 : folders.count - 1
        }
        render()
    }

    private func render() {
        guard let hosting = panel?.contentView as? SuggestionsHostingView else { return }
        hosting.rootView = SearchFolderSuggestions(folders: folders, highlighted: highlight) { [weak self] folder in
            self?.choose(folder)
        }
    }

    private func makePanel() -> NSPanel {
        let panel = SuggestionsWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = true
        panel.contentView = SuggestionsHostingView(rootView: SearchFolderSuggestions(folders: [], highlighted: nil) { _ in })
        return panel
    }

    /// Never the key window: the field keeps the keyboard.
    private final class SuggestionsWindow: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// A click on a row counts the first time, though the list's window is not the key window.
    private final class SuggestionsHostingView: NSHostingView<SearchFolderSuggestions> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

/// The suggestions' list: Folders, then each folder's name over its path, the one the arrows chose highlighted.
struct SearchFolderSuggestions: View {
    let folders: [ExploreFolderNode]
    let highlighted: Int?
    let choose: (ExploreFolderNode) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tr("Folders", comment: "In the toolbar's search suggestions: the heading of the folders whose names match."))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.top, 2).padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                Button { choose(folder) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                            .foregroundStyle(index == highlighted ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: folder.name).lineLimit(1)
                            Text(verbatim: folder.id).font(.caption).lineLimit(1).truncationMode(.head)
                                .foregroundStyle(index == highlighted ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(index == highlighted ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(index == highlighted ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(folder.id)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator, lineWidth: 0.5))
    }
}

extension View {
    /// A page's customizable toolbar, ending with the window's search field.
    func pageToolbar<Content: CustomizableToolbarContent>(_ id: String, @ToolbarContentBuilder content: () -> Content) -> some View {
        toolbar(id: id) {
            content()
            SearchToolbarItem()
        }
    }

    /// A page without toolbar items of its own still shows the search field.
    func pageToolbar(_ id: String) -> some View {
        toolbar(id: id) { SearchToolbarItem() }
    }
}

extension EnvironmentValues {
    /// The window is too narrow for the full toolbar: as Photos does, segmented controls become pop-up menus and the
    /// search field a button, before items move to the overflow menu.
    @Entry var toolbarCompact = false
}

/// What a page shows, in the middle of the toolbar where it stays put, as Photos' Years, Months and All Photos.
/// Segments, or a pop-up menu in a narrow window.
struct ToolbarModePicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    @Environment(\.toolbarCompact) private var compact

    var body: some View {
        let picker = Picker(tr("Show", context: "filter", comment: "The hidden label of a toolbar's segmented choice of what the page shows. A verb."), selection: $selection) {
            ForEach(options, id: \.self) { Text(title($0)).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
        if compact { picker.pickerStyle(.menu) } else { picker.pickerStyle(.segmented) }
    }
}
