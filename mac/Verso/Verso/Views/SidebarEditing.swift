import SwiftUI

/// A section heading, which the sidebar list styles and gives its collapse chevron. While editing, a checkbox
/// shows or hides it and custom sections can be renamed in place.
struct SidebarSectionHeader<MenuItems: View>: View {
    let section: SidebarSection
    let editing: Bool
    @Binding var renaming: String?
    let setHidden: (Bool) -> Void
    let rename: (String) -> Void
    @Binding var name: String
    @ViewBuilder let menu: MenuItems
    @FocusState private var nameFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if editing {
                Toggle(isOn: Binding(get: { !section.hidden }, set: { setHidden(!$0) })) { section.label }
                    .toggleStyle(.checkbox).labelsHidden()
                    .accessibilityLabel(Text(tr("Show in Sidebar", comment: "A submenu while editing the sidebar that lists the hidden items and sections, to show one again; also a checkbox's accessibility label, before the item's name.")) + Text(verbatim: ": ") + section.label)
            }
            if renaming == section.id {
                TextField(tr("Section name", comment: "The placeholder of the field that renames a section the person made in the sidebar."), text: $name)
                    .textFieldStyle(.roundedBorder).controlSize(.small)
                    .focused($nameFocused)
                    .onAppear { name = section.name ?? ""; nameFocused = true }
                    .onSubmit(commitRename)
                    .onExitCommand { renaming = nil }
                    .onChange(of: nameFocused) { _, focused in if !focused { commitRename() } }
            } else {
                section.label
                    .opacity(editing && section.hidden ? 0.55 : 1)
                    .onTapGesture(count: 2) { if editing && section.isCustom { renaming = section.id } }
            }
        }
        .contextMenu { menu }
    }

    private func commitRename() {
        guard renaming == section.id else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { rename(trimmed) }
        renaming = nil
    }
}

/// An item while editing the sidebar: a checkbox that shows or hides it, dimmed while hidden.
struct SidebarEditRow<Content: View>: View {
    @Binding var isOn: Bool
    @ViewBuilder let content: Content

    var body: some View {
        Toggle(isOn: $isOn) {
            content.opacity(isOn ? 1 : 0.55)
        }
        .toggleStyle(.checkbox)
    }
}

struct SidebarHiddenItem: Identifiable {
    let id: String
    let title: Text
    let icon: String?
    let show: () -> Void
}

/// Next to the account: the sidebar's own menu, a pencil, as it edits the sidebar (its pages and sections, and a reset);
/// Done while editing. Settings is in the account's menu.
struct SidebarFooterControls: View {
    @Binding var editing: Bool
    let hidden: [SidebarHiddenItem]
    let newSection: () -> Void
    let reset: () -> Void

    var body: some View {
        if editing {
            Button(tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")) { editing = false }
                .buttonStyle(.borderedProminent).controlSize(.small)
        } else {
            Menu {
                Button(tr("Edit Sidebar", comment: "A button or menu item that starts editing the sidebar: which items and sections show, and their order.")) { editing = true }
                Button(tr("New Section", comment: "The name a new section of the sidebar gets until the person renames it; also the button that makes one."), action: newSection)
                if !hidden.isEmpty {
                    Menu(tr("Show in Sidebar", comment: "A submenu while editing the sidebar that lists the hidden items and sections, to show one again; also a checkbox's accessibility label, before the item's name.")) {
                        ForEach(hidden) { item in
                            Button(action: item.show) {
                                if let icon = item.icon { Label { item.title } icon: { Image(systemName: icon) } } else { item.title }
                            }
                        }
                    }
                }
                Divider()
                Button(tr("Reset Sidebar…", comment: "A menu item that puts the sidebar back as it was at first, after asking."), action: reset)
            } label: {
                Image(systemName: "pencil")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(tr("Edit Sidebar", comment: "A button or menu item that starts editing the sidebar: which items and sections show, and their order."))
            .accessibilityLabel(tr("Edit Sidebar", comment: "A button or menu item that starts editing the sidebar: which items and sections show, and their order."))
        }
    }
}
