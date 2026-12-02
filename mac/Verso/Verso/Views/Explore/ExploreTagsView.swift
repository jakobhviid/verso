import SwiftUI

struct ExploreTagsView: View {
    @Environment(LibrarySession.self) private var session
    @State private var editing: ExploreTag?
    @State private var deleting: ExploreTag?
    @State private var name = ""
    @State private var color = ""
    @State private var showingEditor = false
    @State private var error: String?
    var body: some View {
        List(ExploreTagNode.tree(session.exploreTags), children: \.children) { node in
            let tag = node.tag
            NavigationLink(value: GridRoute(source: .explore(.tag(tag.id)), title: tag.value)) {
                Label(tag.name, systemImage: "tag").foregroundStyle(tagColor(tag.color))
            }
            .contextMenu {
                Button(tr("Edit Tag…", comment: "On the Tags page or in the tag menu of selected photos: a menu item that renames a tag or changes its color.")) { editing = tag; name = tag.name; color = tag.color ?? ""; showingEditor = true }
                Button(tr("Delete Tag…", comment: "On the Tags page or in the tag menu of selected photos: a menu item that deletes a tag, after asking."), role: .destructive) { deleting = tag }
            }
        }
        .pageToolbar("tags") {
            ToolbarItem(id: "newTag") {
                Button { editing = nil; name = ""; color = ""; showingEditor = true } label: { Label(tr("New Tag", comment: "On the Tags page or in the tag menu of selected photos: a toolbar button that makes a tag."), systemImage: "plus") }
            }
        }
        .task { await reload() }
        .sheet(isPresented: $showingEditor) {
            Form {
                TextField(editing == nil ? tr("Tag path (parent/child)", comment: "On the Tags page or in the tag menu of selected photos: the placeholder of the field for a new tag's name; a slash makes it a child of another tag.") : tr("Name", comment: "A label or column for an item's name."), text: $name)
                if editing != nil { TextField(tr("Color (#RRGGBB, empty to clear)", comment: "On the Tags page or in the tag menu of selected photos: the placeholder of the field for a tag's color, as a hex code."), text: $color) }
                HStack {
                    Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything."), role: .cancel) { showingEditor = false }
                    Button(tr("Save", comment: "A button that saves the changes made in a sheet or form.")) {
                        Task {
                            do {
                                if let editing { try await session.client.exploreUpdateTag(editing, name: name, color: color) }
                                else { try await session.client.exploreCreateTag(name) }
                                showingEditor = false
                                await reload()
                            } catch { self.error = error.localizedDescription }
                        }
                    }.keyboardShortcut(.defaultAction).disabled(!valid)
                }
            }.padding().frame(width: 380)
        }
        .confirmationDialog(tr("Delete tag {tag} and its child tags?", ["tag": deleting?.value ?? ""], comment: "On the Tags page or in the tag menu of selected photos: the question before deleting a tag. {tag} is its name."), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button(tr("Delete Tag", comment: "On the Tags page or in the tag menu of selected photos: the button that deletes a tag, in the question before."), role: .destructive) {
                guard let tag = deleting else { return }
                Task {
                    do {
                        try await session.client.exploreDeleteTag(tag.id)
                        await reload()
                        // Its photos may have no tag left: the tag mark is gathered again.
                        await session.services.taggedPhotos.refresh()
                    } catch { self.error = error.localizedDescription }
                }
            }
        } message: { Text(tr("Photos are kept. Tag assignments are removed.", comment: "On the Tags page or in the tag menu of selected photos: under the question before deleting a tag.")) }
        .alert(tr("Tags", context: "title", comment: "On the Tags page or in the tag menu of selected photos: the title of a message when something failed."), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button(tr("OK", comment: "A button that closes a message once it is read.")) {} } message: { Text(error ?? "") }
    }
    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (editing == nil || !name.contains("/")) &&
        (color.isEmpty || color.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil)
    }
    private func reload() async {
        await session.loadExploreTags(refresh: true)
    }
    private func tagColor(_ hex: String?) -> Color {
        guard let hex, hex.count == 7, let value = UInt(hex.dropFirst(), radix: 16) else { return .primary }
        return Color(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}

struct ExploreAssetActions: View {
    @Environment(LibrarySession.self) private var session
    let ids: [String]
    let model: AssetGridModel
    let onTags: (Bool) -> Void

    var body: some View {
        Menu(tr("Tags", context: "menu", comment: "The submenu of the selected photos' menu with Add Tag and Remove Tag.")) {
            if !session.exploreTagsEnabled {
                Text(tr("Enable Tags in Immich Account Settings", comment: "In the Tags submenu while the account has tags turned off in Immich. Account Settings is the name of a page in Immich's web app."))
            } else {
                Button(tr("Add Tag…", comment: "On the Tags page or in the tag menu of selected photos: a menu item that puts a tag on the selected photos.")) { onTags(false) }
                Button(tr("Remove Tag…", comment: "On the Tags page or in the tag menu of selected photos: a menu item that takes a tag off the selected photos.")) { onTags(true) }
            }
        }
        Button(tr("Move to Locked Folder", comment: "A menu item that moves the photo into Immich's Locked Folder, which only a PIN code opens.")) { Task { await model.moveToLockedFolder(ids) } }
    }
}
