// Administration on iOS, for an admin, in the account's sheet (ARCHITECTURE.md, "Verso on the iPhone"): the Mac's
// Administration window (mac/Verso/Verso/Views/Admin/AdminWindow.swift) as pages of iOS's own over the same AdminModel.
// The server's statistics, storage and version; its jobs, each started and paused from its menu; its users, made,
// changed, deleted and restored; its external libraries, scanned or deleted; and its settings, read only. Changing a
// library's paths is left to the Mac and Immich's web app.

import SwiftUI

struct AccountAdministrationPage: View {
    let services: AccountServices
    @State private var model: AdminModel?

    var body: some View {
        Group {
            if let model {
                if model.authorized {
                    List {
                        ForEach(AdminModel.Section.allCases.filter { !model.unavailable.contains($0) }) { section in
                            NavigationLink {
                                AccountAdminSectionPage(model: model, section: section)
                            } label: {
                                // Text takes the section's title as a String or a resource alike.
                                Label { Text(section.title) } icon: { Image(systemName: section.icon) }
                            }
                        }
                    }
                } else {
                    ContentUnavailableView(tr("Administrator Access Required", comment: "Shown on the Administration page when the account is not an administrator of the Immich server."),
                                           systemImage: "lock.shield")
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(tr("Administration", comment: "A row in the account's sheet for an administrator, and the title of its page: the Immich server's users and jobs."))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model == nil { model = AdminModel(session: services) }
        }
    }
}

/// One of Administration's pages, loading its part of the server as it shows; Jobs again every 10 seconds, as on the
/// Mac.
private struct AccountAdminSectionPage: View {
    let model: AdminModel
    let section: AdminModel.Section
    @State private var pending: AccountAdminConfirmation?
    @State private var userEditor: AccountAdminUserItem?

    var body: some View {
        content
            .navigationTitle(Text(section.title))
            .navigationBarTitleDisplayMode(.inline)
            .disabled(model.busy)
            .refreshable { await model.refresh() }
            .toolbar {
                if model.busy {
                    ToolbarItem(placement: .primaryAction) { ProgressView() }
                }
                if !model.busy && section == .users {
                    ToolbarItem(placement: .primaryAction) {
                        Button(tr("New User", comment: "A button on Administration's Users page that makes a new user on the Immich server, and the title of its sheet."),
                               systemImage: "person.badge.plus") {
                            model.error = nil
                            userEditor = AccountAdminUserItem(user: nil)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if userEditor == nil, let error = model.error {
                    HStack(alignment: .firstTextBaseline) {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                        Spacer()
                        Button(tr("Dismiss", comment: "A button beside an error at the foot of an Administration page that hides the error.")) { model.error = nil }
                            .font(.footnote)
                    }
                    .padding()
                    .background(.bar)
                }
            }
            .task(id: section) {
                model.section = section
                await model.refresh()
                while !Task.isCancelled && section == .queues && model.authorized && !model.unavailable.contains(.queues) {
                    do { try await Task.sleep(for: .seconds(10)) } catch { return }
                    await model.refresh(polling: true)
                }
            }
            .confirmationDialog(pending?.title ?? "", isPresented: Binding(
                get: { pending != nil }, set: { shown in if !shown { pending = nil } }), titleVisibility: .visible) {
                if let action = pending {
                    Button(action.button, role: .destructive) {
                        pending = nil
                        Task { _ = await model.perform(action.work) }
                    }
                }
            } message: {
                Text(pending?.message ?? "")
            }
            .sheet(item: $userEditor, onDismiss: { model.error = nil }) { item in
                AccountAdminUserEditor(model: model, user: item.user)
            }
            .alert(tr("Administration", comment: "The title of an alert on an Administration page with a notice from the server, as a scan queued."), isPresented: Binding(
                get: { model.notice != nil }, set: { shown in if !shown { model.notice = nil } })) {
                Button(tr("OK", comment: "A button that closes a message after it has been read.")) { model.notice = nil }
            } message: {
                Text(model.notice ?? "")
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.unavailable.contains(section) {
            ContentUnavailableView(tr("Unavailable on This Server", comment: "Shown on an Administration page the Immich server does not offer."),
                                   systemImage: "server.rack")
        } else {
            switch section {
            case .overview: overview
            case .queues: queues
            case .users: users
            case .libraries: libraries
            case .settings: settings
            }
        }
    }

    // MARK: The server

    private var overview: some View {
        List {
            if let statistics = model.overview["Statistics"] {
                Section(tr("Library", comment: "A group's title on Administration's Server page, over how many photos and videos the whole Immich server holds.")) {
                    LabeledContent(tr("Photos", context: "noun", comment: "A row on Administration's Server page, beside how many photos the server holds."),
                                   value: count(statistics["photos"]))
                    LabeledContent(tr("Videos", comment: "A row on Administration's Server page, beside how many videos the server holds."),
                                   value: count(statistics["videos"]))
                    LabeledContent(tr("Storage Used", comment: "A row on Administration's Server page, beside how much room the photos and videos of every user take."),
                                   value: bytes(statistics["usage"]))
                }
                if case .array(let users)? = statistics["usageByUser"], !users.isEmpty {
                    Section(tr("By User", comment: "A group's title on Administration's Server page, over each user's photos, videos and room taken.")) {
                        ForEach(users.indices, id: \.self) { index in
                            let user = users[index]
                            VStack(alignment: .leading, spacing: 2) {
                                Text(user["userName"]?.display ?? "")
                                Text([tr(one: "{count} photo", other: "{count} photos", count: number(user["photos"]),
                                         comment: "How many photos a user has, on Administration's Server page."),
                                      tr(one: "{count} video", other: "{count} videos", count: number(user["videos"]),
                                         comment: "How many videos a user has, on Administration's Server page."),
                                      bytes(user["usage"])].joined(separator: ", "))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if let storage = model.overview["Storage"] {
                Section(tr("Disk", comment: "A group's title on Administration's Server page, over the server's disk: used, available and its size.")) {
                    if case .number(let percentage)? = storage["diskUsagePercentage"] {
                        ProgressView(value: min(max(percentage, 0), 100), total: 100)
                            .tint(percentage > 90 ? .orange : .accentColor)
                    }
                    LabeledContent(tr("Used", comment: "A row on Administration's Server page, beside how much of the server's disk is used."),
                                   value: storage["diskUse"]?.display ?? "")
                    LabeledContent(tr("Available", comment: "A row on Administration's Server page, beside how much of the server's disk is free."),
                                   value: storage["diskAvailable"]?.display ?? "")
                    LabeledContent(tr("Size", comment: "A row on Administration's Server page, beside the size of the server's disk."),
                                   value: storage["diskSize"]?.display ?? "")
                }
            }
            if let version = model.overview["Version"] {
                Section(String("Immich")) {
                    LabeledContent(tr("Version", comment: "A row on Administration's Server page, beside the version of Immich the server runs."),
                                   value: versionText(version))
                    if let check = model.overview["Version Check"], let release = check["releaseVersion"]?.display {
                        LabeledContent(tr("Latest Release", comment: "A row on Administration's Server page, beside the newest version of Immich released."),
                                       value: release)
                    }
                }
            }
        }
    }

    private func count(_ value: AdminValue?) -> String {
        if case .number(let number)? = value { return Int(number).formatted() }
        return value?.display ?? ""
    }

    /// A count, as a plural form takes it; 0 where the server gave none.
    private func number(_ value: AdminValue?) -> Int {
        if case .number(let number)? = value, number.isFinite, abs(number) < Double(Int.max) { return Int(number) }
        return 0
    }

    private func bytes(_ value: AdminValue?) -> String {
        if case .number(let number)? = value, number.isFinite, number >= 0, number < Double(Int64.max) {
            return Int64(number).formatted(.byteCount(style: .file))
        }
        return value?.display ?? ""
    }

    private func versionText(_ version: AdminValue) -> String {
        let parts = ["major", "minor", "patch"].map { count(version[$0]) }
        return parts.contains("") ? version.display : parts.joined(separator: ".")
    }

    // MARK: Jobs

    private var queues: some View {
        List {
            Section {
                ForEach(AdminQueue.managedNames.compactMap { name in model.queues.first { $0.name == name } }) { queue in
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(queue.title)
                                if queue.isPaused {
                                    Text(tr("Paused", comment: "Beside a job queue's name on Administration's Jobs page while the queue is paused."))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.orange)
                                } else if queue.statistics.active > 0 {
                                    ProgressView()
                                        .controlSize(.mini)
                                }
                            }
                            Text(queueCounts(queue))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        queueMenu(queue)
                    }
                }
            } footer: {
                Text(model.pollingError
                     ?? tr("Read again every 10 seconds while this page shows.", comment: "The footer of Administration's Jobs page."))
            }
        }
    }

    private func queueCounts(_ queue: AdminQueue) -> String {
        let statistics = queue.statistics
        var parts = [tr(one: "{count} active", other: "{count} active", count: statistics.active,
                        comment: "How many of a queue's jobs are running, on Administration's Jobs page."),
                     tr(one: "{count} waiting", other: "{count} waiting", count: statistics.waiting,
                        comment: "How many of a queue's jobs wait to run, on Administration's Jobs page.")]
        if statistics.failed > 0 {
            parts.append(tr(one: "{count} failed", other: "{count} failed", count: statistics.failed,
                            comment: "How many of a queue's jobs failed, on Administration's Jobs page."))
        }
        if statistics.delayed > 0 {
            parts.append(tr(one: "{count} delayed", other: "{count} delayed", count: statistics.delayed,
                            comment: "How many of a queue's jobs are put off until later, on Administration's Jobs page."))
        }
        if statistics.paused > 0 {
            parts.append(tr(one: "{count} paused", other: "{count} paused", count: statistics.paused,
                            comment: "How many of a queue's jobs are paused, on Administration's Jobs page."))
        }
        return parts.joined(separator: ", ")
    }

    private func queueMenu(_ queue: AdminQueue) -> some View {
        Menu {
            Button(queue.isPaused
                       ? tr("Resume", comment: "A menu item on Administration's Jobs page that lets a paused job queue run again.")
                       : tr("Pause", comment: "A menu item on Administration's Jobs page that pauses a job queue."),
                   systemImage: queue.isPaused ? "play" : "pause") {
                command(queue, queue.isPaused ? "resume" : "pause")
            }
            if model.canStart(queue) {
                Button(queue.startTitle, systemImage: "play.circle") { command(queue, "start") }
                if queue.name == "faceDetection" {
                    Button(tr("Refresh Faces", comment: "A menu item on Administration's Jobs page that looks for faces again in photos not yet looked at."),
                           systemImage: "arrow.clockwise") {
                        Task { _ = await model.perform { try await model.client.adminQueueCommand(queue.name, command: "start", force: nil) } }
                    }
                }
                if queue.canStartAll {
                    Button(queue.allTitle, systemImage: "arrow.trianglehead.2.clockwise") {
                        pending = AccountAdminConfirmation(
                            title: tr("Process all assets again?",
                                      comment: "The title of the question asked before running a job again over every photo and video on the server."),
                            button: tr("Process All", comment: "The button in the question that runs the job again over every photo and video."),
                            message: tr("This can take a long time. Face detection and recognition reset the faces found so far; sidecar jobs sync the metadata.",
                                        comment: "The message of the question asked before running a job again over every photo and video. Sidecar jobs are Immich's jobs that read and write the files of metadata beside photos.")) {
                            try await model.client.adminQueueCommand(queue.name, command: "start", force: true)
                        }
                    }
                }
            }
            Divider()
            Button(tr("Clear Failed Jobs", comment: "A menu item on Administration's Jobs page that removes a queue's failed jobs."),
                   systemImage: "xmark.circle", role: .destructive) { command(queue, "clear-failed") }
                .disabled(queue.statistics.failed == 0)
            Button(tr("Clear Queue…", comment: "A menu item on Administration's Jobs page that removes a queue's waiting jobs, after asking."),
                   systemImage: "trash", role: .destructive) {
                pending = AccountAdminConfirmation(
                    title: tr("Clear {queue}?", ["queue": queue.title],
                              comment: "The title of the question asked before clearing a job queue. {queue} is the queue's name, as Thumbnail Generation."),
                    button: tr("Clear Queue", comment: "The button in the question that removes a queue's waiting jobs."),
                    message: tr("Waiting jobs are removed. Failed jobs are kept, and active ones may finish.",
                                comment: "The message of the question asked before clearing a job queue.")) {
                    try await model.client.adminQueueCommand(queue.name, command: "empty")
                }
            }
        } label: {
            Image(systemName: queue.isPaused ? "pause.circle.fill" : "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(queue.isPaused ? .orange : .accentColor)
        }
        .accessibilityLabel(tr("Actions for {queue}", ["queue": queue.title],
                                comment: "The VoiceOver label of a job queue's menu button. {queue} is the queue's name, as Thumbnail Generation."))
    }

    private func command(_ queue: AdminQueue, _ command: String) {
        Task { _ = await model.perform { try await model.client.adminQueueCommand(queue.name, command: command) } }
    }

    // MARK: Users

    private var users: some View {
        List(model.users) { user in
            Button {
                guard !user.isDeleted else { return }
                model.error = nil
                userEditor = AccountAdminUserItem(user: user)
            } label: {
                HStack(spacing: 12) {
                    AccountCircle(name: user.name, email: user.email, avatarColor: nil, size: 36)
                        .opacity(user.isDeleted ? 0.5 : 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.name)
                            .foregroundStyle(.primary)
                        Text(user.email)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(userLine(user))
                            .font(.footnote)
                            .foregroundStyle(user.isDeleted ? Color.red : Color.secondary)
                    }
                }
            }
            .swipeActions(edge: .trailing) {
                if user.isDeleted {
                    Button(tr("Restore", comment: "A swipe action on Administration's Users page that brings back a user scheduled for deletion.")) { restore(user) }
                        .tint(.accentColor)
                        .disabled(user.status == "removing")
                } else if user.id != model.session.user?.id {
                    Button(tr("Delete", comment: "A button or menu item that deletes the chosen item or photos; it may ask first."), role: .destructive) { delete(user, force: false) }
                }
            }
            .contextMenu {
                if user.isDeleted {
                    Button(tr("Restore User", comment: "A menu item on Administration's Users page that brings back a user scheduled for deletion."),
                           systemImage: "arrow.uturn.backward") { restore(user) }
                        .disabled(user.status == "removing")
                } else {
                    Button(tr("Edit User…", comment: "A menu item on Administration's Users page that opens a user's name, email, password, quota and role."),
                           systemImage: "pencil") {
                        model.error = nil
                        userEditor = AccountAdminUserItem(user: user)
                    }
                    if user.id != model.session.user?.id {
                        Button(tr("Delete User…", comment: "A menu item on Administration's Users page that schedules a user for deletion, after asking."),
                               systemImage: "trash", role: .destructive) { delete(user, force: false) }
                        Button(tr("Delete User and Photos…", comment: "A menu item on Administration's Users page that deletes a user and their photos and videos at once, after asking."),
                               systemImage: "trash.slash", role: .destructive) { delete(user, force: true) }
                    }
                }
            }
        }
    }

    private func userLine(_ user: AdminUser) -> String {
        if user.isDeleted {
            return tr("Deleted, {status}",
                      ["status": user.status ?? tr("pending removal", comment: "Where the server gives no status for a deleted user: the user waits to be removed.")],
                      comment: "Under a deleted user on Administration's Users page. {status} is the server's word for where its removal is, as removing.")
        }
        let used = (user.quotaUsageInBytes ?? 0).formatted(.byteCount(style: .file))
        let usage = user.quotaSizeInBytes.map {
            tr("{used} of {quota}", ["used": used, "quota": $0.formatted(.byteCount(style: .file))],
               comment: "How much room an account's photos take of the most the server allows it. {used} is the room taken, as 12.3 GB; {quota} is the limit, as 100 GB.")
        } ?? tr("{used} used, no quota", ["used": used],
                comment: "Under a user on Administration's Users page, where the server sets the user no limit. {used} is the room the user's photos take, as 12.3 GB.")
        guard user.isAdmin else { return usage }
        return tr("Administrator", comment: "Said of an account that is an administrator of the Immich server.") + ", " + usage
    }

    private func restore(_ user: AdminUser) {
        Task { _ = await model.perform { try await model.client.adminRestoreUser(user.id) } }
    }

    private func delete(_ user: AdminUser, force: Bool) {
        pending = AccountAdminConfirmation(
            title: tr("Delete {name}?", ["name": user.name],
                      comment: "The title of the question asked before deleting a user or a library on an Administration page. {name} is the user's or library's name, as Jane Doe."),
            button: force
                ? tr("Delete User and Photos", comment: "The button in the question that deletes a user and their photos and videos at once.")
                : tr("Delete User", comment: "The button in the question that schedules a user for deletion."),
            message: force
                ? tr("The user and their photos and videos are removed for good. This cannot be undone once removal starts.",
                     comment: "The message of the question asked before deleting a user and their photos and videos at once.")
                : tr("The user is scheduled for deletion, and can be restored until the server removes the account.",
                     comment: "The message of the question asked before scheduling a user for deletion.")) {
            try await model.client.adminDeleteUser(user.id, force: force)
        }
    }

    // MARK: External libraries

    private var libraries: some View {
        List {
            if model.libraries.isEmpty {
                Text(tr("No external libraries.", comment: "Shown on Administration's External Libraries page when the server has none."))
                    .foregroundStyle(.secondary)
            }
            ForEach(model.libraries) { library in
                VStack(alignment: .leading, spacing: 3) {
                    Text(library.name)
                    Text(tr(one: "{count} item, {owner}", other: "{count} items, {owner}", count: library.assetCount,
                            ["owner": model.users.first { $0.id == library.ownerId }?.name ?? library.ownerId],
                            comment: "Under an external library's name on Administration's External Libraries page. {count} is how many photos and videos it holds; {owner} is the name of the user it belongs to, as Jane Doe."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(library.importPaths.joined(separator: "\n"))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                .swipeActions(edge: .trailing) {
                    Button(tr("Delete", comment: "A button or menu item that deletes the chosen item or photos; it may ask first."), role: .destructive) { deleteLibrary(library) }
                    Button(tr("Scan", comment: "A swipe action on Administration's External Libraries page that reads the library's folders again for new and changed files.")) {
                        scan(library)
                    }
                        .tint(.accentColor)
                }
                .contextMenu {
                    Button(tr("Scan Library", comment: "A menu item on Administration's External Libraries page that reads the library's folders again for new and changed files."),
                           systemImage: "arrow.clockwise") { scan(library) }
                    Button(tr("Delete Library…", comment: "A menu item on Administration's External Libraries page that deletes the library from Immich, after asking."),
                           systemImage: "trash", role: .destructive) { deleteLibrary(library) }
                }
            }
        }
    }

    private func scan(_ library: AdminLibrary) {
        Task {
            _ = await model.perform {
                try await model.client.adminScanLibrary(library.id)
                model.notice = tr("The library's scan is queued. Jobs shows how it goes.",
                                  comment: "A notice once an external library's scan is asked for. Jobs is the name of Administration's page of the server's jobs.")
            }
        }
    }

    private func deleteLibrary(_ library: AdminLibrary) {
        pending = AccountAdminConfirmation(
            title: tr("Delete {name}?", ["name": library.name],
                      comment: "The title of the question asked before deleting a user or a library on an Administration page. {name} is the user's or library's name, as Jane Doe."),
            button: tr("Delete Library", comment: "The button in the question that deletes an external library from Immich."),
            message: tr("Immich removes this library's photos and videos from itself. The files on the server's disk are kept.",
                        comment: "The message of the question asked before deleting an external library.")) {
            try await model.client.adminDeleteLibrary(library.id)
        }
    }

    // MARK: Server settings

    private var settings: some View {
        List {
            Section {
                if let settings = model.settings {
                    AccountAdminValueRows(value: settings)
                }
            } footer: {
                Text(tr("The server's settings are read only here. Change them in Immich's web app.",
                         comment: "The footer of Administration's Server Settings page."))
            }
        }
    }
}

/// An administrative change that is asked about first.
private struct AccountAdminConfirmation {
    let title: String
    let button: String
    let message: String
    let work: () async throws -> Void
}

private struct AccountAdminUserItem: Identifiable {
    let id = UUID()
    let user: AdminUser?
}

/// The server's settings as rows: each value with its name, and each group of them opening out.
private struct AccountAdminValueRows: View {
    let value: AdminValue

    var body: some View {
        switch value {
        case .object(let fields):
            ForEach(fields.keys.sorted(), id: \.self) { key in
                if let field = fields[key] {
                    switch field {
                    case .object, .array:
                        DisclosureGroup(key) { AccountAdminValueRows(value: field) }
                    default:
                        LabeledContent(key, value: field.display(forKey: key))
                            .textSelection(.enabled)
                    }
                }
            }
        case .array(let values):
            ForEach(values.indices, id: \.self) { index in
                AccountAdminValueRows(value: values[index])
            }
        default:
            Text(value.display)
                .textSelection(.enabled)
        }
    }
}

/// A new user, or a user's name, email, password, quota and role.
private struct AccountAdminUserEditor: View {
    let model: AdminModel
    let user: AdminUser?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var email: String
    @State private var password = ""
    @State private var quota: String
    @State private var isAdmin: Bool
    @State private var shouldChangePassword: Bool

    init(model: AdminModel, user: AdminUser?) {
        self.model = model
        self.user = user
        _name = State(initialValue: user?.name ?? "")
        _email = State(initialValue: user?.email ?? "")
        _quota = State(initialValue: AdminQuota.text(from: user?.quotaSizeInBytes))
        _isAdmin = State(initialValue: user?.isAdmin ?? false)
        _shouldChangePassword = State(initialValue: user?.shouldChangePassword ?? true)
    }

    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && email.contains("@")
            && (user != nil || !password.isEmpty)
            && (quota.isEmpty || AdminQuota.bytes(from: quota) != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(tr("Name", comment: "The field in the user sheet on Administration's Users page where the user's name is typed."), text: $name)
                        .textContentType(.name)
                    TextField(tr("Email", comment: "The field in the user sheet on Administration's Users page where the user's email address is typed."), text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if user?.id != model.session.user?.id {
                        SecureField(user == nil
                                    ? tr("Password", comment: "The field in the new user sheet on Administration's Users page where the user's password is typed.")
                                    : tr("New Password", comment: "The field in the user sheet on Administration's Users page where a new password for the user is typed."),
                                    text: $password)
                            .textContentType(.newPassword)
                    }
                } footer: {
                    if user != nil && user?.id != model.session.user?.id {
                        Text(tr("Leave the password empty to keep it.", comment: "The footer under the user's fields in the user sheet on Administration's Users page."))
                    }
                }
                Section {
                    LabeledContent(tr("Quota", comment: "A row in the user sheet on Administration's Users page: the most room the user's photos may take on the server.")) {
                        TextField(tr("Unlimited", comment: "Shown in the empty quota field in the user sheet: the user has no limit."), text: $quota)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                } footer: {
                    Text(tr("In GiB. Empty for no quota.", comment: "The footer under Quota in the user sheet. GiB is gibibytes."))
                }
                Section {
                    Toggle(tr("Administrator", comment: "A switch in the user sheet on Administration's Users page that makes the user an administrator of the Immich server."),
                           isOn: $isAdmin)
                    Toggle(tr("Change Password at Next Sign-In", comment: "A switch in the user sheet on Administration's Users page: the user must choose a new password the next time they sign in."),
                           isOn: $shouldChangePassword)
                }
                if let error = model.error {
                    Text(error).foregroundStyle(.red)
                }
            }
            .navigationTitle(user == nil
                ? tr("New User", comment: "A button on Administration's Users page that makes a new user on the Immich server, and the title of its sheet.")
                : tr("Edit User", comment: "The title of the sheet on Administration's Users page with a user's name, email, password, quota and role."))
            .navigationBarTitleDisplayMode(.inline)
            .disabled(model.busy)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", comment: "A button that closes a sheet, dialog or question without doing anything."), role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.busy {
                        ProgressView()
                    } else {
                        Button(tr("Save", comment: "A button that keeps the changes made on the sheet or page it is on."), action: save)
                            .disabled(!valid)
                    }
                }
            }
        }
        .interactiveDismissDisabled(model.busy)
    }

    private func save() {
        let input = AdminUserInput(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            email: email.trimmingCharacters(in: .whitespacesAndNewlines),
            isAdmin: isAdmin, password: password.isEmpty ? nil : password,
            shouldChangePassword: shouldChangePassword, quotaSizeInBytes: AdminQuota.bytes(from: quota))
        let id = user?.id
        Task {
            if await model.perform({ try await model.client.adminSaveUser(id: id, input: input) }) { dismiss() }
        }
    }
}
