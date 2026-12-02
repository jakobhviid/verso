import SwiftUI

struct AdminScene: Scene {
    let app: AppModel
    var body: some Scene {
        Window(tr("Administration", comment: "The title of the window that administers the Immich server, for an administrator; also its menu item."), id: "admin") { AdminWindow().environment(app) }
            .defaultSize(width: 1000, height: 700)
            .commandsRemoved()
            .defaultLaunchBehavior(.suppressed)
            .restorationBehavior(.disabled)
    }
}

struct AdminCommands: Commands {
    let app: AppModel
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(after: .appSettings) {
            if app.services?.user?.isAdmin == true {
                Button(tr("Administration…", comment: "A menu item that opens the window that administers the Immich server, for an administrator.")) { openWindow(id: "admin") }
                    .keyboardShortcut("a", modifiers: [.command, .option])
            }
        }
    }
}

struct AdminWindow: View {
    /// The Server page's headings, by the keys the model keeps its parts under.
    static func overviewTitle(_ key: String) -> String {
        switch key {
        case "Statistics": tr("Statistics", comment: "In the server's administration window, Server: the heading of how many photos, videos and users the server has.")
        case "Storage": tr("Storage", comment: "In the server's administration window, Server: the heading of the server's disk use.")
        case "Version": tr("Version", comment: "In the server's administration window, Server: the heading of the Immich server's version.")
        case "Version Check": tr("Version Check", comment: "In the server's administration window, Server: the heading of whether a newer Immich is out.")
        default: key
        }
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dismissWindow) private var dismissWindow
    var body: some View {
        Group {
            if let session = app.services, session.user?.isAdmin == true {
                AdminView(session: session).id(ObjectIdentifier(session))
            } else {
                ContentUnavailableView(tr("Administrator Access Required", comment: "In the server's administration window, when the signed-in account is not an Immich administrator."), systemImage: "lock.shield")
            }
        }
        .frame(minWidth: 850, minHeight: 560)
        .onChange(of: app.services?.user?.isAdmin) { _, value in
            if value != true { dismissWindow(id: "admin") }
        }
    }
}

private struct AdminView: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var model: AdminModel
    @State private var pending: AdminConfirmation?
    @State private var userEditor: AdminUserEditorItem?
    @State private var libraryEditor: AdminLibraryEditorItem?
    init(session: AccountServices) { _model = State(initialValue: AdminModel(session: session)) }

    var body: some View {
        Group {
            if model.authorized {
                NavigationSplitView {
                    List(selection: $model.section) {
                        ForEach(AdminModel.Section.allCases.filter { !model.unavailable.contains($0) }) { section in
                            Label(section.title, systemImage: section.icon).tag(section)
                        }
                    }
                    .navigationTitle(tr("Administration", comment: "The title of the window that administers the Immich server, for an administrator; also its menu item."))
                    .disabled(model.busy)
                } detail: {
                    detail
                        .navigationTitle(model.section.title)
                        .toolbar {
                            if model.busy { ProgressView().controlSize(.small) }
                            Button(tr("Refresh", comment: "In the server's administration window: a toolbar button that reads the page again from the server."), systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                                .disabled(model.busy)
                            if model.section == .users {
                                Button(tr("New User", comment: "In the server's administration window, Users: a toolbar button that adds a user account; also the title of its sheet."), systemImage: "person.badge.plus") { model.error = nil; userEditor = .init(user: nil) }
                                    .disabled(model.busy)
                            }
                            if model.section == .libraries {
                                Button(tr("New Library", comment: "In the server's administration window, External Libraries (Immich's name for folders on the server it reads photos from): a toolbar button that adds an external library."), systemImage: "plus") { model.error = nil; libraryEditor = .init(library: nil) }
                                    .disabled(model.busy || model.users.filter { !$0.isDeleted }.isEmpty)
                            }
                        }
                }
            } else { ContentUnavailableView(tr("Administrator Access Required", comment: "In the server's administration window, when the signed-in account is not an Immich administrator."), systemImage: "lock.shield") }
        }
        .onChange(of: model.authorized) { _, value in
            if !value { dismissWindow(id: "admin") }
        }
        .task(id: model.section) {
            await model.refresh()
            while !Task.isCancelled && model.section == .queues && model.authorized && !model.unavailable.contains(.queues) {
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                await model.refresh(polling: true)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if userEditor == nil && libraryEditor == nil, let error = model.error {
                HStack {
                    Text(error).foregroundStyle(.red).textSelection(.enabled)
                    Spacer()
                    Button(tr("Dismiss", comment: "In the server's administration window: a button that hides the error shown.")) { model.error = nil }
                }.padding()
            }
        }
        .confirmationDialog(pending?.title ?? tr("Confirm", comment: "In the server's administration window: the title of a question before an action, when it has none of its own."), isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            if let action = pending {
                Button(action.button, role: .destructive) {
                    pending = nil
                    Task { await model.perform(action.operation) }
                }
            }
            Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything."), role: .cancel) { pending = nil }
        } message: { Text(pending?.message ?? "") }
        .sheet(item: $userEditor, onDismiss: { model.error = nil }) { item in AdminUserEditor(model: model, user: item.user) }
        .sheet(item: $libraryEditor, onDismiss: { model.error = nil }) { item in AdminLibraryEditor(model: model, library: item.library) }
        .sheet(isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView { Text(model.notice ?? "").textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                Button(tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")) { model.notice = nil }.keyboardShortcut(.defaultAction)
            }.padding().frame(width: 540, height: 350)
        }
    }

    @ViewBuilder private var detail: some View {
        if model.unavailable.contains(model.section) {
            ContentUnavailableView(tr("Unavailable on This Server", comment: "In the server's administration window, when the server's version lacks the page."), systemImage: "server.rack")
        } else {
            switch model.section {
            case .overview:
                Form {
                    ForEach(model.overview.keys.sorted(), id: \.self) { key in
                        Section(AdminWindow.overviewTitle(key)) { AdminValueView(value: model.overview[key]!) }
                    }
                }.formStyle(.grouped)
            case .settings:
                Form {
                    Section {
                        Text(tr("Server configuration is read-only.", comment: "In the server's administration window, Server Settings: the settings show but cannot be changed here.")).foregroundStyle(.secondary)
                        if let settings = model.settings { AdminValueView(value: settings) }
                    }
                }.formStyle(.grouped)
            case .users: users
            case .libraries: libraries
            case .queues: queues
            }
        }
    }

    private var users: some View {
        List(model.users) { user in
            HStack {
                VStack(alignment: .leading) {
                    Text(user.name).font(.headline)
                    Text(user.email).foregroundStyle(.secondary)
                    if user.isDeleted { Text(tr("Deleted · {state}", ["state": user.status ?? tr("pending removal", comment: "In the server's administration window, Users: a deleted account the server has not removed yet.")], comment: "In the server's administration window, Users: under a deleted account. {state} is the server's word for its state, or pending removal.")).foregroundStyle(.red) }
                    else if user.isAdmin { Text(tr("Administrator", comment: "In the server's administration window, Users: under an account that is an Immich administrator; also the switch that makes one.")).foregroundStyle(.secondary) }
                    Text(tr("Used: {used} · Quota: {quota}", ["used": ByteCountFormatter.string(fromByteCount: user.quotaUsageInBytes ?? 0, countStyle: .file), "quota": user.quotaSizeInBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? tr("Unlimited", comment: "In the server's administration window, Users: an account with no storage quota.")], comment: "In the server's administration window, Users: an account's storage. {used} is a size, as 2 GB; {quota} a size or Unlimited."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Menu(tr("Actions", comment: "In the server's administration window: the menu of what can be done to a user, library or job.")) {
                    if user.isDeleted {
                        Button(tr("Restore User", comment: "In the server's administration window, Users: a menu item that brings back an account deleted but not yet removed.")) { Task { await model.perform { try await model.client.adminRestoreUser(user.id) } } }
                            .disabled(user.status == "removing")
                    } else {
                        Button(tr("Edit User…", comment: "In the server's administration window, Users: a menu item that opens the sheet to change an account.")) { model.error = nil; userEditor = .init(user: user) }
                        Button(tr("Delete User…", comment: "In the server's administration window, Users: a menu item that deletes an account, after asking."), role: .destructive) { deleteUser(user, force: false) }
                            .disabled(user.id == model.session.user?.id)
                        Button(tr("Force Delete User…", comment: "In the server's administration window, Users: a menu item that deletes an account and its photos at once, after asking."), role: .destructive) { deleteUser(user, force: true) }
                            .disabled(user.id == model.session.user?.id)
                    }
                }.disabled(model.busy)
            }.padding(.vertical, 5)
        }
    }

    private func deleteUser(_ user: AdminUser, force: Bool) {
        pending = .init(title: tr("Delete {name}?", ["name": user.name], comment: "In the server's administration window, Users: the question before deleting an account. {name} is its name."), button: force ? tr("Force Delete", comment: "In the server's administration window, Users: the button that deletes an account and its photos at once.") : tr("Delete User", comment: "In the server's administration window, Users: the button that deletes an account."),
                        message: force ? tr("Force deletion can permanently remove this user's assets. This cannot be undone once removal starts.", comment: "In the server's administration window, Users: under the question before deleting an account at once.") : tr("This user will be scheduled for deletion. Restore is available until the server removes the account.", comment: "In the server's administration window, Users: under the question before deleting an account.")) {
            try await model.client.adminDeleteUser(user.id, force: force)
        }
    }

    private var libraries: some View {
        List {
            if model.libraries.isEmpty { Text(tr("No external libraries.", comment: "In the server's administration window, External Libraries (Immich's name for folders on the server it reads photos from), when there are none.")).foregroundStyle(.secondary) }
            ForEach(model.libraries) { library in
                HStack {
                    VStack(alignment: .leading) {
                        Text(library.name).font(.headline)
                        Text(tr(one: "{count} asset · {owner}", other: "{count} assets · {owner}", count: library.assetCount, ["owner": model.users.first { $0.id == library.ownerId }?.name ?? library.ownerId], comment: "In the server's administration window, External Libraries (Immich's name for folders on the server it reads photos from): under a library, its size and owner. {owner} is the owner's name."))
                            .foregroundStyle(.secondary)
                        Text(library.importPaths.joined(separator: "\n")).font(.caption)
                    }
                    Spacer()
                    Menu(tr("Actions", comment: "In the server's administration window: the menu of what can be done to a user, library or job.")) {
                        Button(tr("Edit Library…", comment: "In the server's administration window, External Libraries (Immich's name for folders on the server it reads photos from): a menu item that opens the sheet to change a library.")) { model.error = nil; libraryEditor = .init(library: library) }
                        Button(tr("Scan Library", comment: "In the server's administration window, External Libraries (Immich's name for folders on the server it reads photos from): a menu item that has the server look for new files in a library.")) {
                            Task { await model.perform {
                                try await model.client.adminScanLibrary(library.id)
                                model.notice = tr("Library scan queued. Progress is shown in Jobs.", comment: "In the server's administration window, External Libraries (Immich's name for folders on the server it reads photos from): after Scan Library. Jobs is the name of a page.")
                            } }
                        }
                        Button(tr("Statistics…", comment: "In the server's administration window, External Libraries (Immich's name for folders on the server it reads photos from): a menu item that shows how many photos and videos a library has.")) {
                            Task { await model.perform {
                                let value: AdminValue = try await model.client.get("libraries/\(library.id)/statistics")
                                model.notice = value.readable
                            } }
                        }
                        Button(tr("Delete Library…", comment: "In the server's administration window, External Libraries (Immich's name for folders on the server it reads photos from): a menu item that deletes a library, after asking."), role: .destructive) {
                            pending = .init(title: tr("Delete {name}?", ["name": library.name], comment: "In the server's administration window, External Libraries (Immich's name for folders on the server it reads photos from): the question before deleting a library. {name} is its name."), button: tr("Delete Library", comment: "In the server's administration window, External Libraries (Immich's name for folders on the server it reads photos from): the button that deletes a library."), message: tr("The server will remove this library's assets from Immich. Original files on disk are preserved.", comment: "In the server's administration window, External Libraries (Immich's name for folders on the server it reads photos from): under the question before deleting a library.")) {
                                try await model.client.adminDeleteLibrary(library.id)
                            }
                        }
                    }.disabled(model.busy)
                }.padding(.vertical, 5)
            }
        }
    }

    private var queues: some View {
        List(AdminQueue.managedNames.compactMap { name in model.queues.first { $0.name == name } }) { queue in
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(queue.title).font(.headline)
                    Text(queue.isPaused ? tr("Paused", comment: "In the server's administration window, Jobs: a job that is paused.") : tr("Running", comment: "In the server's administration window, Jobs: a job that runs.")).foregroundStyle(.secondary)
                    Text(tr("Active {active} · Waiting {waiting} · Paused {paused} · Failed {failed} · Delayed {delayed} · Completed {completed}", ["active": queue.statistics.active.formatted(), "waiting": queue.statistics.waiting.formatted(), "paused": queue.statistics.paused.formatted(), "failed": queue.statistics.failed.formatted(), "delayed": queue.statistics.delayed.formatted(), "completed": queue.statistics.completed.formatted()], comment: "In the server's administration window, Jobs: under a job, how many of its tasks are in each state. Each value is a number."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Menu(tr("Actions", comment: "In the server's administration window: the menu of what can be done to a user, library or job.")) {
                    Button(queue.isPaused ? tr("Resume", comment: "In the server's administration window, Jobs: a menu item that goes on with a paused job.") : tr("Pause", comment: "In the server's administration window, Jobs: a menu item that pauses a job.")) { queueCommand(queue, queue.isPaused ? "resume" : "pause") }
                    if model.canStart(queue) {
                        Button(queue.startTitle) { queueCommand(queue, "start") }
                        if queue.name == "faceDetection" {
                            Button(tr("Refresh Faces", comment: "In the server's administration window, Jobs: a menu item that runs face detection on photos it has not looked at.")) {
                                Task { await model.perform { try await model.client.adminQueueCommand(queue.name, command: "start", force: nil) } }
                            }
                        }
                        if queue.canStartAll {
                            Button(queue.allTitle) {
                                pending = .init(title: tr("Reprocess all assets?", comment: "In the server's administration window, Jobs: the question before running a job on every photo and video again."), button: tr("Process All", comment: "In the server's administration window, Jobs: the button that runs a job on every photo and video again."), message: tr("This can take a long time. Face detection and recognition will reset existing face data; sidecar jobs will sync metadata.", comment: "In the server's administration window, Jobs: under the question before running a job on every photo again.")) {
                                    try await model.client.adminQueueCommand(queue.name, command: "start", force: true)
                                }
                            }
                        }
                    }
                    Button(tr("Clear Failed Jobs", comment: "In the server's administration window, Jobs: a menu item that removes a job's failed tasks."), role: .destructive) { queueCommand(queue, "clear-failed") }
                        .disabled(queue.statistics.failed == 0)
                    Button(tr("Clear Queue…", comment: "In the server's administration window, Jobs: a menu item that removes a job's waiting tasks, after asking."), role: .destructive) {
                        pending = .init(title: tr("Clear {job}?", ["job": queue.title], comment: "In the server's administration window, Jobs: the question before removing a job's waiting tasks. {job} is the job's name."), button: tr("Clear Queue", comment: "In the server's administration window, Jobs: the button that removes a job's waiting tasks."), message: tr("Waiting jobs will be removed. Failed jobs are preserved. Active jobs may finish.", comment: "In the server's administration window, Jobs: under the question before removing a job's waiting tasks.")) {
                            try await model.client.adminQueueCommand(queue.name, command: "empty")
                        }
                    }
                }.disabled(model.busy)
            }.padding(.vertical, 5)
        }
        .safeAreaInset(edge: .bottom) { Text(model.pollingError ?? tr("Refreshes every 10 seconds while Jobs is open.", comment: "In the server's administration window, Jobs: at the foot of the page.")).font(.caption).foregroundStyle(.secondary).padding(8) }
    }
    private func queueCommand(_ queue: AdminQueue, _ command: String) {
        Task { await model.perform { try await model.client.adminQueueCommand(queue.name, command: command) } }
    }
}

private struct AdminConfirmation {
    let title: String
    let button: String
    let message: String
    let operation: () async throws -> Void
}
private struct AdminUserEditorItem: Identifiable { let id = UUID(); let user: AdminUser? }
private struct AdminLibraryEditorItem: Identifiable { let id = UUID(); let library: AdminLibrary? }

struct AdminValueView: View {
    let value: AdminValue
    var body: some View {
        switch value {
        case .object(let fields):
            ForEach(fields.keys.sorted(), id: \.self) { key in
                switch fields[key]! {
                case .object, .array:
                    DisclosureGroup(key) { AdminValueView(value: fields[key]!) }
                default: LabeledContent(key, value: fields[key]!.display(forKey: key)).textSelection(.enabled)
                }
            }
        case .array(let values):
            ForEach(values.indices, id: \.self) { index in
                AdminValueView(value: values[index])
            }
        default: Text(value.display).textSelection(.enabled)
        }
    }
}

extension AdminValue {
    func readable(forKey key: String) -> String {
        switch self {
        case .object, .array: readable
        default: display(forKey: key)
        }
    }
    var readable: String {
        switch self {
        case .object(let fields): fields.keys.sorted().map { "\($0): \(fields[$0]!.readable(forKey: $0))" }.joined(separator: "\n")
        case .array(let values): values.map(\.readable).joined(separator: "\n\n")
        default: display
        }
    }
}
