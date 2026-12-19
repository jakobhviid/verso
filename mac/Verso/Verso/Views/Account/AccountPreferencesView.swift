import SwiftUI

struct AccountPreferencesView: View {
    let session: AccountServices
    @State private var draft = AccountPreferences()
    @State private var operation = AccountOperation()
    @State private var loaded = false
    /// What the server last returned: saving sends what the draft changes from it.
    @State private var saved: AccountPreferences?
    @State private var pendingSave: Task<Void, Never>?
    /// The admin's Apprise configuration, where the server sends notifications through Apprise (Immich v4).
    @State private var appriseSetup: AppriseTags?

    var body: some View {
        Form {
            if loaded && !operation.unavailable {
                AccountFeaturePreference(title: tr("Memories", comment: "In Settings, Account, Preferences: the heading of the switches for Immich's Memories, the photos from this day in earlier years."), value: $draft.memories)
                AccountFeaturePreference(title: tr("Ratings", comment: "In Settings, Account, Preferences: the heading of the switches for Immich's star ratings of photos."), value: $draft.ratings)
                AccountFeaturePreference(title: tr("Folders", context: "feature", comment: "In Settings, Account, Preferences: the heading of the switches for Immich's Folders view, which shows photos by the folders they were uploaded from."), value: $draft.folders)
                AccountFeaturePreference(title: tr("Tags", comment: "In Settings, Account, Preferences: the heading of the switches for Immich's tags on photos."), value: $draft.tags)
                AccountFeaturePreference(title: tr("People", context: "page", comment: "In Settings, Account, Preferences: the heading of the switches for Immich's People, the faces it recognized in the photos."), value: $draft.people)
                AccountFeaturePreference(title: tr("Shared Links", comment: "In Settings, Account, Preferences: the heading of the switches for Immich's Shared Links, web addresses that share photos with anyone."), value: $draft.sharedLinks)
                if draft.memories?.duration != nil {
                    Stepper(tr(one: "Memory Duration: {count} second", other: "Memory Duration: {count} seconds",
                               count: draft.memories?.duration ?? 5,
                               comment: "In Settings, Account, Preferences: a stepper for how long each photo of a memory shows in Immich's slideshow. {count} is the number of seconds."),
                            value: Binding(
                        get: { draft.memories?.duration ?? 5 }, set: { draft.memories?.duration = $0 }), in: 1...60)
                }
                if draft.people != nil {
                    Stepper(tr("Minimum Faces: {count}", ["count": (draft.people?.minimumFaces ?? 1).formatted()],
                               comment: "In Settings, Account, Preferences: a stepper for how many faces Immich must find of a person before it shows them in People. {count} is that number."),
                            value: Binding(
                        get: { draft.people?.minimumFaces ?? 1 }, set: { draft.people?.minimumFaces = $0 }), in: 1...1000)
                    Picker(tr("People Update Strategy", comment: "In Settings, Account, Preferences: a choice of whose faces Immich updates when a person is changed."), selection: Binding(
                        get: { draft.people?.updateStrategy ?? "self" }, set: { draft.people?.updateStrategy = $0 })) {
                        Text(tr("Only This Person", comment: "A choice of People Update Strategy in Settings, Account, Preferences: a change to a person changes only that person.")).tag("self")
                        Text(tr("Everyone", comment: "A choice of People Update Strategy in Settings, Account, Preferences: a change applies to everyone it concerns.")).tag("everyone")
                    }
                }
                if draft.albums != nil {
                    Picker(tr("Default Album Order", comment: "In Settings, Account, Preferences: a choice of the order an album's photos show in by default."), selection: Binding(
                        get: { draft.albums?.defaultAssetOrder ?? "desc" }, set: { draft.albums?.defaultAssetOrder = $0 })) {
                        Text(tr("Newest First", comment: "A choice of sort order: the newest photos first.")).tag("desc")
                        Text(tr("Oldest First", comment: "A choice of sort order: the oldest photos first.")).tag("asc")
                    }
                }
                if draft.download != nil {
                    Section(tr("Downloads", comment: "In Settings, Account, Preferences: the heading of the settings for downloads from Immich.")) {
                        TextField(tr("Archive Size (GiB)", comment: "In Settings, Account, Preferences: a field for the largest size of the zip files a download of many photos is split into, in gibibytes. Archive here means a zip file, not Immich's Archive."), value: Binding(
                            get: { Double(draft.download?.archiveSize ?? 4_294_967_296) / 1_073_741_824 },
                            set: { value in
                                // Leaving the field commits the rounded number it shows; that isn't a change.
                                let current = Double(draft.download?.archiveSize ?? 4_294_967_296) / 1_073_741_824
                                guard value.isFinite, abs(value - current) > 0.001 else { return }
                                draft.download?.archiveSize = Int64(min(max(value, 0.01), 8192) * 1_073_741_824)
                            }), format: .number)
                        if draft.download?.includeEmbeddedVideos != nil {
                            Toggle(tr("Include Embedded Videos", comment: "In Settings, Immich Features (the account's settings in Immich), Download: a switch that also downloads the videos inside Live Photos and motion photos."), isOn: Binding(get: { draft.download?.includeEmbeddedVideos ?? false }, set: { draft.download?.includeEmbeddedVideos = $0 }))
                        }
                    }
                }
                if draft.emailNotifications != nil {
                    Section(tr("Email Notifications", comment: "In Settings, Immich Features (the account's settings in Immich): the heading of the switches for the emails Immich sends.")) {
                        Toggle(tr("Enable Email Notifications", comment: "In Settings, Immich Features (the account's settings in Immich): a switch that has Immich send emails."), isOn: Binding(get: { draft.emailNotifications?.enabled ?? false }, set: { draft.emailNotifications?.enabled = $0 }))
                        Toggle(tr("Album Invitations", comment: "In Settings, Immich Features (the account's settings in Immich): a switch for emails when someone shares an album with the account."), isOn: Binding(get: { draft.emailNotifications?.albumInvite ?? false }, set: { draft.emailNotifications?.albumInvite = $0 }))
                        Toggle(tr("Album Updates", comment: "In Settings, Immich Features (the account's settings in Immich): a switch for emails when a shared album changes."), isOn: Binding(get: { draft.emailNotifications?.albumUpdate ?? false }, set: { draft.emailNotifications?.albumUpdate = $0 }))
                    }
                }
                if let appriseSetup {
                    ApprisePreferencesSection(value: $draft.appriseNotifications, setup: appriseSetup)
                }
                if draft.cast?.gCastEnabled != nil {
                    Toggle(tr("Google Cast", comment: "In Settings, Immich Features (the account's settings in Immich): a switch for casting from Immich's web app to Google Cast devices. Google Cast is a name."), isOn: Binding(get: { draft.cast?.gCastEnabled ?? false }, set: { draft.cast?.gCastEnabled = $0 }))
                }
                if draft.recentlyAdded?.sidebarWeb != nil {
                    Toggle(tr("Recently Added in Web Sidebar", comment: "In Settings, Immich Features (the account's settings in Immich): a switch for the Recently Added item in the sidebar of Immich's web app."), isOn: Binding(get: { draft.recentlyAdded?.sidebarWeb ?? false }, set: { draft.recentlyAdded?.sidebarWeb = $0 }))
                }
                if draft.purchase?.showSupportBadge != nil {
                    Toggle(tr("Show Support Badge", comment: "In Settings, Immich Features (the account's settings in Immich): a switch that shows Immich's supporter badge in its web app."), isOn: Binding(get: { draft.purchase?.showSupportBadge ?? false }, set: { draft.purchase?.showSupportBadge = $0 }))
                }
                Text(tr("Changes are saved on your Immich server as you make them. Web sidebar options affect the web client.", comment: "In Settings, Immich Features (the account's settings in Immich): at the foot of the page.")).font(.caption).foregroundStyle(.secondary)
            }
            AccountOperationStatus(operation: operation)
        }
        .formStyle(.grouped).disabled(operation.busy)
        // As in System Settings, a change applies as it is made: a switch or stepper after a brief pause, the
        // archive size once the field is left, and anything still pending when Settings closes.
        .onChange(of: draft) {
            if loaded { scheduleSave() }
        }
        .onDisappear {
            pendingSave?.cancel()
            if loaded { save(draft) }
        }
        // A failure from anywhere in this long form, or from a save made as Settings closed, is told where it is
        // seen rather than at the bottom of the form.
        .alert(tr("Couldn't Save Preferences", comment: "In Settings, Immich Features (the account's settings in Immich): the title of the message when a change could not be saved on the server."), isPresented: Binding(
            get: { loaded && session.preferencesSaveError != nil }, set: { if !$0 { session.preferencesSaveError = nil } })) {
            Button(tr("OK", comment: "A button that closes a message once it is read.")) { session.preferencesSaveError = nil }
        } message: {
            Text(session.preferencesSaveError ?? "")
        }
        .task {
            operation.run(probe: true) {
                // Waits for a save made as Settings last closed, so this reads what it stored.
                let preferences = try await session.queuePreferences { try await session.client.accountPreferences() }
                saved = preferences
                draft = preferences
                session.setPreferences(preferences)
                if preferences.appriseNotifications != nil { appriseSetup = await session.client.appriseSetup() }
                loaded = true
            }
        }
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            save(draft)
        }
    }

    /// Saves queue behind earlier ones and send only what `value` changes from what the server last returned, so
    /// switching something back while a save is in flight is saved too. A failed save puts back the server's
    /// values and says why.
    private func save(_ value: AccountPreferences) {
        let session = session
        Task {
            do {
                let stored = try await session.queuePreferences { () async throws -> AccountPreferences? in
                    guard let base = saved else { return nil }
                    let changes = value.changes(from: base)
                    guard changes != AccountPreferences() else { return nil }
                    return try await session.client.updateAccountPreferences(changes)
                }
                guard let stored else { return }
                session.setPreferences(stored)
                saved = stored
                // Later edits made while this was saving stay in the draft for their own save.
                if draft == value { draft = stored }
            } catch {
                session.handle(error)
                session.preferencesSaveError = error.localizedDescription
                if draft == value, let saved { draft = saved }
            }
        }
    }
}

private struct AccountFeaturePreference: View {
    let title: String
    @Binding var value: AccountPreferences.Feature?
    var body: some View {
        if value != nil {
            Section(title) {
                if value?.enabled != nil {
                    Toggle(tr("Enabled", comment: "In Settings, Immich Features (the account's settings in Immich): a switch that turns one of Immich's features on for the account."), isOn: Binding(get: { value?.enabled ?? false }, set: { value?.enabled = $0 }))
                }
                if value?.sidebarWeb != nil {
                    Toggle(tr("Show in Web Sidebar", comment: "In Settings, Immich Features (the account's settings in Immich): a switch that shows the feature in the sidebar of Immich's web app."), isOn: Binding(get: { value?.sidebarWeb ?? false }, set: { value?.sidebarWeb = $0 }))
                }
            }
        }
    }
}
