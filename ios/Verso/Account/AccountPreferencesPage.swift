// The account's Immich features on iOS, the Mac's Immich Features tab (mac/Verso/Verso/Views/Account/
// AccountPreferencesView.swift) as a form of iOS's own: memories, people, ratings, tags, folders and shared links,
// their settings, downloads, email and Apprise notifications, and what Immich's web app shows. They are the account's, kept on the
// server for every app; a change is saved as it is made, as Settings saves on iOS.

import SwiftUI

struct AccountPreferencesPage: View {
    let services: AccountServices
    @State private var draft = AccountPreferences()
    @State private var operation = AccountOperation()
    @State private var loaded = false
    /// What the server last returned: saving sends what the draft changes from it.
    @State private var saved: AccountPreferences?
    @State private var pendingSave: Task<Void, Never>?
    /// The admin's Apprise configuration, where the server sends notifications through Apprise (Immich v4).
    @State private var appriseSetup: AppriseTags?

    /// The features, with what each one is.
    private var features: [AccountFeature] {
        [AccountFeature(title: tr("Memories", comment: "Memories the page or row: photos from this day in earlier years, as a tab, title or row."),
                        about: tr("Photos from this day in past years.",
                                  comment: "What the Memories feature is, under its switch on the Immich Features page."),
                        sidebar: tr("Memories in the Sidebar",
                                    comment: "A switch on the Immich Features page, Immich Web App: shows the page in the sidebar of Immich's web app."),
                        keyPath: \.memories),
         AccountFeature(title: tr("People", context: "page", comment: "People the page or group: the people Immich recognised in the photos, as a tab, title or settings group."),
                        about: tr("The faces Immich recognises, and their pages.",
                                  comment: "What the People feature is, under its switch on the Immich Features page."),
                        sidebar: tr("People in the Sidebar",
                                    comment: "A switch on the Immich Features page, Immich Web App: shows the page in the sidebar of Immich's web app."),
                        keyPath: \.people),
         AccountFeature(title: tr("Ratings", comment: "A switch on the Immich Features page that turns on rating photos with stars."),
                        about: tr("Stars from one to five on each photo.",
                                  comment: "What the Ratings feature is, under its switch on the Immich Features page."),
                        sidebar: tr("Ratings in the Sidebar",
                                    comment: "A switch on the Immich Features page, Immich Web App: shows the page in the sidebar of Immich's web app."),
                        keyPath: \.ratings),
         AccountFeature(title: tr("Tags", comment: "A switch on the Immich Features page that turns on tags on photos, with a page for each."),
                        about: tr("Tags on photos, and a page for each.",
                                  comment: "What the Tags feature is, under its switch on the Immich Features page."),
                        sidebar: tr("Tags in the Sidebar",
                                    comment: "A switch on the Immich Features page, Immich Web App: shows the page in the sidebar of Immich's web app."),
                        keyPath: \.tags),
         AccountFeature(title: tr("Folders", comment: "A switch on the Immich Features page that turns on the library by the folders its files are in on the server."),
                        about: tr("The library by the folders its files are in on the server.",
                                  comment: "What the Folders feature is, under its switch on the Immich Features page."),
                        sidebar: tr("Folders in the Sidebar",
                                    comment: "A switch on the Immich Features page, Immich Web App: shows the page in the sidebar of Immich's web app."),
                        keyPath: \.folders),
         AccountFeature(title: tr("Shared Links", comment: "A switch on the Immich Features page that turns on links that share albums and photos."),
                        about: tr("Links that share albums and photos with anyone who has them.",
                                  comment: "What the Shared Links feature is, under its switch on the Immich Features page."),
                        sidebar: tr("Shared Links in the Sidebar",
                                    comment: "A switch on the Immich Features page, Immich Web App: shows the page in the sidebar of Immich's web app."),
                        keyPath: \.sharedLinks)]
    }

    var body: some View {
        Form {
            if loaded && !operation.unavailable {
                featureSections
                detailSections
                webAppSection
            } else if operation.busy {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
            if let error = operation.error {
                Text(error).foregroundStyle(.red)
            }
        }
        .navigationTitle(tr("Immich Features", comment: "The title of the page in the account's sheet with the account's features and settings kept on the Immich server. Keep Immich's name."))
        .navigationBarTitleDisplayMode(.inline)
        // As on the Mac: a switch or a stepper saves after a brief pause, and anything still waiting as the page goes.
        .onChange(of: draft) {
            if loaded { scheduleSave() }
        }
        .onDisappear {
            pendingSave?.cancel()
            if loaded { save(draft) }
        }
        .alert(tr("Couldn't Save Your Changes", comment: "The title of an alert when the server does not save a change made on the Immich Features page."), isPresented: Binding(
            get: { loaded && services.preferencesSaveError != nil },
            set: { shown in if !shown { services.preferencesSaveError = nil } })) {
            Button(tr("OK", comment: "A button that closes a message after it has been read.")) { services.preferencesSaveError = nil }
        } message: {
            Text(services.preferencesSaveError ?? "")
        }
        .task {
            operation.run(probe: true) {
                // Waits for a save made as the page last closed, so this reads what it stored.
                let preferences = try await services.queuePreferences { try await services.client.accountPreferences() }
                saved = preferences
                draft = preferences
                services.setPreferences(preferences)
                if preferences.appriseNotifications != nil { appriseSetup = await services.client.appriseSetup() }
                loaded = true
            }
        }
    }

    @ViewBuilder
    private var featureSections: some View {
        let shown = features.filter { draft[keyPath: $0.keyPath]?.enabled != nil }
        if !shown.isEmpty {
            Section {
                ForEach(shown) { feature in
                    Toggle(isOn: enabled(feature.keyPath)) {
                        Text(feature.title)
                        Text(feature.about)
                    }
                }
            } header: {
                Text(tr("Features", comment: "A group's title on the Immich Features page, over the switches that turn the account's Immich features on and off."))
            } footer: {
                Text(tr("They are your account's, on your Immich server: a feature turned off here is off in every app you use with it.",
                         comment: "The footer under the feature switches on the Immich Features page."))
            }
        }
    }

    @ViewBuilder
    private var detailSections: some View {
        if draft.memories?.enabled != false, draft.memories?.duration != nil {
            Section(tr("Memories", comment: "Memories the page or row: photos from this day in earlier years, as a tab, title or row.")) {
                Stepper(tr(one: "Memory Duration: {count} second", other: "Memory Duration: {count} seconds",
                           count: draft.memories?.duration ?? 5,
                           comment: "A stepper on the Immich Features page: how long each photo of a memory shows. {count} is the number of seconds."),
                        value: Binding(
                    get: { draft.memories?.duration ?? 5 }, set: { draft.memories?.duration = $0 }), in: 1...60)
            }
        }
        if draft.people != nil {
            Section {
                Stepper(tr("Minimum Faces: {count}", ["count": (draft.people?.minimumFaces ?? 1).formatted()],
                           comment: "A stepper on the Immich Features page: in how many photos Immich must find a face before it shows the person. {count} is that number."),
                        value: Binding(
                    get: { draft.people?.minimumFaces ?? 1 }, set: { draft.people?.minimumFaces = $0 }), in: 1...1000)
                Picker(tr("Changes to a Person", comment: "A choice on the Immich Features page: whether a change to a person, as a name, applies to this person alone or to everyone."),
                       selection: Binding(
                    get: { draft.people?.updateStrategy ?? "self" }, set: { draft.people?.updateStrategy = $0 })) {
                    Text(tr("Only This Person", comment: "A choice of Changes to a Person on the Immich Features page: a change applies to this person alone.")).tag("self")
                    Text(tr("Everyone", comment: "A choice of Changes to a Person on the Immich Features page: a change applies to everyone.")).tag("everyone")
                }
            } header: {
                Text(tr("People", context: "page", comment: "People the page or group: the people Immich recognised in the photos, as a tab, title or settings group."))
            } footer: {
                Text(tr("A person is shown once Immich has found their face in this many photos.", comment: "The footer under Minimum Faces on the Immich Features page."))
            }
        }
        if draft.albums != nil {
            Section(tr("Albums", context: "page", comment: "Albums the page or group: the library's albums, as a tab, title or settings group.")) {
                Picker(tr("Order of Photos", comment: "A choice on the Immich Features page: the order an album's photos show in, unless the album says otherwise."),
                       selection: Binding(
                    get: { draft.albums?.defaultAssetOrder ?? "desc" }, set: { draft.albums?.defaultAssetOrder = $0 })) {
                    Text(tr("Newest First", comment: "A choice of an order of photos: the newest photo first.")).tag("desc")
                    Text(tr("Oldest First", comment: "A choice of an order of photos: the oldest photo first.")).tag("asc")
                }
            }
        }
        if draft.download != nil {
            Section {
                LabeledContent(tr("Archive Size", comment: "A row on the Immich Features page: the largest size of each zip file a download of many photos is split into.")) {
                    TextField(tr("GiB", comment: "The unit shown in the archive size field while it is empty: gibibytes, 1024 × 1024 × 1024 bytes."), value: archiveSize, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                if draft.download?.includeEmbeddedVideos != nil {
                    Toggle(tr("Include Embedded Videos", comment: "A switch on the Immich Features page: downloads include the videos inside motion photos."), isOn: Binding(
                        get: { draft.download?.includeEmbeddedVideos ?? false },
                        set: { draft.download?.includeEmbeddedVideos = $0 }))
                }
            } header: {
                Text(tr("Downloads", comment: "A group's title on the Immich Features page, over the settings for downloading photos."))
            } footer: {
                Text(tr("A download of many photos is split into archives of at most this many GiB.", comment: "The footer under Archive Size on the Immich Features page. GiB is gibibytes."))
            }
        }
        if draft.emailNotifications != nil {
            Section(tr("Email Notifications", comment: "On the Immich Features page: the group's title, and its switch, for the emails the Immich server sends the account.")) {
                Toggle(tr("Email Notifications", comment: "On the Immich Features page: the group's title, and its switch, for the emails the Immich server sends the account."), isOn: Binding(
                    get: { draft.emailNotifications?.enabled ?? false }, set: { draft.emailNotifications?.enabled = $0 }))
                Toggle(tr("Album Invitations", comment: "A switch on the Immich Features page: an email when someone shares an album with the account."), isOn: Binding(
                    get: { draft.emailNotifications?.albumInvite ?? false }, set: { draft.emailNotifications?.albumInvite = $0 }))
                    .disabled(draft.emailNotifications?.enabled == false)
                Toggle(tr("Album Updates", comment: "A switch on the Immich Features page: an email when photos are added to a shared album."), isOn: Binding(
                    get: { draft.emailNotifications?.albumUpdate ?? false }, set: { draft.emailNotifications?.albumUpdate = $0 }))
                    .disabled(draft.emailNotifications?.enabled == false)
            }
        }
        if let appriseSetup {
            ApprisePreferencesSection(value: $draft.appriseNotifications, setup: appriseSetup)
        }
    }

    /// What Immich's web app shows in its sidebar, and its other settings of its own.
    @ViewBuilder
    private var webAppSection: some View {
        let sidebar = features.filter { draft[keyPath: $0.keyPath]?.sidebarWeb != nil }
        let others = draft.recentlyAdded?.sidebarWeb != nil || draft.cast?.gCastEnabled != nil
            || draft.purchase?.showSupportBadge != nil
        if !sidebar.isEmpty || others {
            Section {
                ForEach(sidebar) { feature in
                    Toggle(feature.sidebar, isOn: Binding(
                        get: { draft[keyPath: feature.keyPath]?.sidebarWeb ?? false },
                        set: { draft[keyPath: feature.keyPath]?.sidebarWeb = $0 }))
                }
                if draft.recentlyAdded?.sidebarWeb != nil {
                    Toggle(tr("Recently Added in the Sidebar", comment: "A switch on the Immich Features page, Immich Web App: shows the page in the sidebar of Immich's web app."), isOn: Binding(
                        get: { draft.recentlyAdded?.sidebarWeb ?? false }, set: { draft.recentlyAdded?.sidebarWeb = $0 }))
                }
                if draft.cast?.gCastEnabled != nil {
                    Toggle(tr("Google Cast", comment: "A switch on the Immich Features page: lets Immich's web app cast photos to a TV with Google Cast. Keep the name Google Cast."), isOn: Binding(
                        get: { draft.cast?.gCastEnabled ?? false }, set: { draft.cast?.gCastEnabled = $0 }))
                }
                if draft.purchase?.showSupportBadge != nil {
                    Toggle(tr("Show Support Badge", comment: "A switch on the Immich Features page: shows the badge Immich's web app gives an account that bought Immich's supporter licence."), isOn: Binding(
                        get: { draft.purchase?.showSupportBadge ?? false }, set: { draft.purchase?.showSupportBadge = $0 }))
                }
            } header: {
                Text(tr("Immich Web App", comment: "A group's title on the Immich Features page, over the settings of Immich's web app in a browser. Keep Immich's name."))
            } footer: {
                Text(tr("These change Immich's web app in your browser, not Verso.", comment: "The footer of the Immich Web App group on the Immich Features page."))
            }
        }
    }

    private func enabled(_ keyPath: WritableKeyPath<AccountPreferences, AccountPreferences.Feature?>) -> Binding<Bool> {
        Binding(get: { draft[keyPath: keyPath]?.enabled ?? false },
                set: { draft[keyPath: keyPath]?.enabled = $0 })
    }

    /// The archive size in GiB, as Immich's web app asks for it; the server keeps bytes.
    private var archiveSize: Binding<Double> {
        let bytesPerGiB = 1_073_741_824.0
        return Binding(
            get: { Double(draft.download?.archiveSize ?? 4_294_967_296) / bytesPerGiB },
            set: { value in
                // Leaving the field commits the rounded number it shows; that isn't a change.
                let current = Double(draft.download?.archiveSize ?? 4_294_967_296) / bytesPerGiB
                guard value.isFinite, abs(value - current) > 0.001 else { return }
                draft.download?.archiveSize = Int64(min(max(value, 0.01), 8192) * bytesPerGiB)
            })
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
    /// switching something back while a save is in flight is saved too. A failed save puts back the server's values
    /// and says why.
    private func save(_ value: AccountPreferences) {
        let services = services
        Task {
            do {
                let stored = try await services.queuePreferences { () async throws -> AccountPreferences? in
                    guard let base = saved else { return nil }
                    let changes = value.changes(from: base)
                    guard changes != AccountPreferences() else { return nil }
                    return try await services.client.updateAccountPreferences(changes)
                }
                guard let stored else { return }
                services.setPreferences(stored)
                saved = stored
                // Later changes made while this was saving stay in the draft for their own save.
                if draft == value { draft = stored }
            } catch {
                services.handle(error)
                services.preferencesSaveError = error.localizedDescription
                if draft == value, let saved { draft = saved }
            }
        }
    }
}

/// One of the account's Immich features: its name, what it is, and where the preferences keep it.
private struct AccountFeature: Identifiable {
    let title: String
    let about: String
    /// Its switch in Immich's web app's sidebar.
    let sidebar: String
    let keyPath: WritableKeyPath<AccountPreferences, AccountPreferences.Feature?>
    var id: String { title }
}
