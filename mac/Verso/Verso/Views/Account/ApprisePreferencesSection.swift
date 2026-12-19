import SwiftUI

/// Apprise notifications (Immich v4), where the admin turned Apprise on, as Immich's web app has them: on or off, for
/// album invitations and updates, sent to the account's own Apprise URLs, or to a tag of the admin's configuration
/// where accounts may use it (Send To). The URLs hold their services' secrets, so they show as passwords do. A URL or a
/// typed tag is saved as Return takes it, or as its field is left; a switch or a choice as it changes. The Mac's and
/// the iPhone's Immich Features both show it.
struct ApprisePreferencesSection: View {
    @Binding var value: AccountPreferences.Apprise?
    let setup: AppriseTags

    /// The URLs as typed, an empty one included while it is filled in; the preferences hold the ones with text.
    @State private var editing: [String] = []
    @State private var typedTag = ""
    @FocusState private var focused: Int?

    private var enabled: Bool { value?.enabled ?? false }
    private var toTag: Bool { setup.enabled && (value?.useServerConfig ?? false) }

    var body: some View {
        if value != nil {
            Section(tr("Apprise Notifications", comment: "In Immich Features (the account's settings in Immich): the heading of the settings for the notifications the Immich server sends through Apprise, a service that passes them on to chat apps and the like. Apprise is a name.")) {
                Toggle(tr("Enable Apprise Notifications", comment: "In Immich Features, Apprise Notifications: a switch that has the Immich server send the account's notifications through Apprise."),
                       isOn: Binding(get: { enabled }, set: { value?.enabled = $0 }))
                Group {
                    Toggle(tr("Album Invitations", comment: "In Immich Features, Apprise Notifications: a switch for a notification when someone shares an album with the account."),
                           isOn: Binding(get: { value?.albumInvite ?? false }, set: { value?.albumInvite = $0 }))
                    Toggle(tr("Album Updates", comment: "In Immich Features, Apprise Notifications: a switch for a notification when a shared album changes."),
                           isOn: Binding(get: { value?.albumUpdate ?? false }, set: { value?.albumUpdate = $0 }))
                    if setup.enabled {
                        Picker(tr("Send To", comment: "In Immich Features, Apprise Notifications: a choice of where the notifications go."),
                               selection: Binding(get: { toTag }, set: { value?.useServerConfig = $0 })) {
                            Text(tr("Apprise URLs", comment: "In Immich Features, Apprise Notifications: a choice of Send To, the Apprise addresses the account lists itself; also the heading of that list.")).tag(false)
                            Text(tr("A Tag of the Server's", comment: "In Immich Features, Apprise Notifications: a choice of Send To, a tag of the Apprise configuration the server's admin set up.")).tag(true)
                        }
                    }
                    if toTag {
                        tagField
                    } else {
                        urlFields
                    }
                }
                .disabled(!enabled)
            }
            .onAppear(perform: takeStored)
            .onChange(of: value?.urls) { takeStored() }
            .onChange(of: focused) { previous, _ in if previous != nil { commitURLs() } }
        }
    }

    @ViewBuilder
    private var tagField: some View {
        let label = tr("Tag", comment: "In Immich Features, Apprise Notifications: the tag of the server's Apprise configuration the notifications go to.")
        if setup.tags.isEmpty {
            TextField(label, text: $typedTag)
                .onSubmit { value?.tag = typedTag.trimmingCharacters(in: .whitespaces) }
                .onAppear { typedTag = value?.tag ?? "" }
        } else {
            let current = value?.tag ?? ""
            let choices = current.isEmpty || setup.tags.contains(current) ? setup.tags : [current] + setup.tags
            Picker(label, selection: Binding(get: { current }, set: { value?.tag = $0 })) {
                if current.isEmpty {
                    Text(tr("No Tag", comment: "In Immich Features, Apprise Notifications: the Tag choice while none is chosen, so nothing is sent.")).tag("")
                }
                ForEach(choices, id: \.self) { Text(verbatim: $0).tag($0) }
            }
        }
    }

    @ViewBuilder
    private var urlFields: some View {
        ForEach(editing.indices, id: \.self) { index in
            HStack {
                SecureField(tr("URL", comment: "In Immich Features, Apprise Notifications: the placeholder of each field for an Apprise address, as discord://…"),
                            text: Binding(get: { editing.indices.contains(index) ? editing[index] : "" }, set: { if editing.indices.contains(index) { editing[index] = $0 } }))
                    .focused($focused, equals: index)
                    .onSubmit(commitURLs)
                Button {
                    editing.remove(at: index)
                    commitURLs()
                } label: {
                    Label(tr("Remove URL", comment: "In Immich Features, Apprise Notifications: the button beside an Apprise address that removes it."), systemImage: "minus.circle")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
            }
        }
        Button(tr("Add URL", comment: "In Immich Features, Apprise Notifications: a button that adds a field for another Apprise address.")) {
            editing.append("")
            focused = editing.count - 1
        }
        .disabled(editing.last.map { $0.trimmingCharacters(in: .whitespaces).isEmpty } ?? false)
    }

    /// The URLs with text into the preferences, which saves them.
    private func commitURLs() {
        let urls = editing.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if urls != (value?.urls ?? []) { value?.urls = urls }
    }

    /// The stored URLs into the fields, where they differ from what the fields say, keeping one being filled in.
    private func takeStored() {
        let stored = value?.urls ?? []
        let typed = editing.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard typed != stored else { return }
        editing = stored.isEmpty ? [""] : stored
    }
}
