import SwiftUI

/// The account's security on its own: the server's request to change the password shows it (AccountPasswordBanner).
/// Settings' Account tab shows the same sections under the profile.
struct AccountSecurityView: View {
    let session: AccountServices
    @State private var devicesRevision = 0

    var body: some View {
        Form {
            AccountPasswordSection(session: session) { devicesRevision += 1 }
            LockedFolderUnlockSection(session: session)
            AccountKeysSection(session: session)
            AccountDevicesSection(session: session, revision: devicesRevision)
        }
        .formStyle(.grouped)
    }
}

/// Change Password, where the server signs in with one; `changed` once it is changed, as other devices may be signed
/// out with it.
struct AccountPasswordSection: View {
    let session: AccountServices
    let changed: () -> Void
    @State private var operation = AccountOperation()
    @State private var password = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var invalidateSessions = false

    var body: some View {
        if session.features.passwordLogin {
            Section(tr("Change Password", comment: "In Settings, Account: the heading of the fields that change the account's password, and their button.")) {
                SecureField(tr("Current Password", comment: "In Settings, Account: the field for the password now."), text: $password)
                SecureField(tr("New Password", comment: "In Settings, Account: the field for the new password."), text: $newPassword)
                SecureField(tr("Confirm New Password", comment: "In Settings, Account: the field for the new password again."), text: $confirmPassword)
                Toggle(tr("Sign Out Other Devices", comment: "In Settings, Account: a switch that signs the account out everywhere else when the password changes."), isOn: $invalidateSessions)
                Button(tr("Change Password", comment: "In Settings, Account: the heading of the fields that change the account's password, and their button.")) {
                    operation.run {
                        try await session.client.changeAccountPassword(current: password, new: newPassword, invalidateSessions: invalidateSessions)
                        password = ""; newPassword = ""; confirmPassword = ""
                        try? await session.refreshAccountUser()
                        changed()
                        operation.message = tr("Password changed.", comment: "In Settings, Account: after the password was changed.")
                    }
                }.disabled(password.isEmpty || newPassword.count < 8 || newPassword != confirmPassword || operation.busy)
                Text(tr("Use at least 8 characters.", comment: "In Settings, Account: under the fields for a new password.")).font(.caption).foregroundStyle(.secondary)
                AccountOperationStatus(operation: operation)
            }
        }
    }
}

/// The Locked Folder opened with Touch ID once its PIN has been typed.
struct LockedFolderUnlockSection: View {
    let session: AccountServices
    @State private var error: String?
    @AppStorage(LockedFolderTouchID.enabledKey) private var touchIDEnabled = true

    var body: some View {
        if session.client.exploreSupportsLockedFolder {
            Section(tr("Locked Folder", context: "settings", comment: "In Settings, Account: the heading of the settings of Immich's Locked Folder.")) {
                Toggle(tr("Unlock with Touch ID", comment: "In Settings, Account, Locked Folder: a switch that opens the Locked Folder with Touch ID rather than the PIN code."), isOn: $touchIDEnabled)
                    .disabled(!LockedFolderTouchID.isAvailable && !touchIDEnabled)
                    .onChange(of: touchIDEnabled) { _, enabled in
                        // Either way, kept PINs are forgotten: turned on again, the PIN is asked once more.
                        do { try LockedFolderTouchID.forgetAll(); error = nil }
                        catch {
                            self.error = error.localizedDescription
                            // Off until the kept PINs can be forgotten, so none is used.
                            if enabled { touchIDEnabled = false }
                        }
                    }
                Text(LockedFolderTouchID.isAvailable
                     ? tr("After you unlock the Locked Folder with your PIN once, Touch ID unlocks it. The PIN is kept in your login keychain on this Mac and given back by the app only after Touch ID. It's forgotten when you turn this off, sign out, or add or remove a fingerprint.", comment: "In Settings, Account: the line under Unlock with Touch ID.")
                     : tr("This Mac doesn't have Touch ID set up.", comment: "In Settings, Account: the line under Unlock with Touch ID, on a Mac without Touch ID."))
                    .font(.caption).foregroundStyle(.secondary)
                if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            }
        }
    }
}

/// The account's API keys: renamed, deleted after asking, and made.
struct AccountKeysSection: View {
    let session: AccountServices
    @State private var operation = AccountOperation()
    @State private var keys: [AccountAPIKey] = []
    @State private var unavailable = false
    @State private var editingKey: AccountAPIKey?
    @State private var showingKey = false
    @State private var deleting: AccountAPIKey?

    var body: some View {
        if !unavailable {
            Section(tr("API Keys", comment: "In Settings, Account: the heading of the account's API keys, which let other programs use it.")) {
                ForEach(keys) { key in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(key.name)
                            Text(key.permissions.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Button(tr("Rename", comment: "In Settings, Account: a button that renames an API key.")) { editingKey = key; showingKey = true }
                        Button(tr("Delete", comment: "A button or menu item that deletes the item it belongs to, after any question the app asks first."), role: .destructive) { deleting = key }
                    }
                }
                Button(tr("Create API Key…", comment: "In Settings, Account: a button that opens the sheet to make an API key.")) { editingKey = nil; showingKey = true }
                AccountOperationStatus(operation: operation)
            }
            .disabled(operation.busy)
            .task {
                do { keys = try await session.client.accountKeys() }
                catch ImmichError.http(404, _) { unavailable = true }
                catch { operation.error = error.localizedDescription }
            }
            .sheet(isPresented: $showingKey) {
                AccountKeyEditor(session: session, key: editingKey) {
                    keys = try await session.client.accountKeys()
                }
            }
            .confirmationDialog(tr("This will revoke access. Continue?", comment: "In Settings, Account: the question before deleting an API key or signing a device out."), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { key in
                Button(tr("Revoke Access", comment: "In Settings, Account: the button that deletes an API key or signs a device out, in the question before."), role: .destructive) {
                    operation.run {
                        try await session.client.deleteAccountKey(key.id)
                        keys = try await session.client.accountKeys()
                    }
                }
                Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything."), role: .cancel) {}
            }
        }
    }
}

/// The devices signed in to the account, as a count: an account may have hundreds, so the list is a level of its own
/// (AccountDevicesSheet), not rows in the tab. Read again when `revision` changes and when the list closes.
struct AccountDevicesSection: View {
    let session: AccountServices
    let revision: Int
    @State private var devices: [AccountDevice] = []
    @State private var unavailable = false
    @State private var error: String?
    @State private var showingDevices = false

    var body: some View {
        if !unavailable {
            Section(tr("Devices", comment: "In Settings, Account: the heading of the devices the account is signed in on; also the title of their sheet.")) {
                LabeledContent {
                    Button(tr("Show Devices…", comment: "In Settings, Account: a button that opens the list of the devices the account is signed in on.")) { showingDevices = true }
                } label: {
                    Text(tr("Signed In", comment: "In Settings, Account, Devices: the label of how many devices the account is signed in on."))
                    Text(tr(one: "{count} device", other: "{count} devices", count: devices.count, comment: "In Settings, Account, Devices: how many devices the account is signed in on."))
                }
                if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            }
            .task(id: revision) { await read() }
            .sheet(isPresented: $showingDevices, onDismiss: { Task { await read() } }) {
                AccountDevicesSheet(session: session, devices: $devices)
            }
        }
    }

    private func read() async {
        do { devices = try await session.client.accountDevices(); error = nil }
        catch ImmichError.http(404, _) { unavailable = true }
        catch { self.error = error.localizedDescription }
    }
}

/// Every device signed in to the account, the newest first: each signed out after asking, and the others at once
/// where Verso signed in with a session of its own.
private struct AccountDevicesSheet: View {
    let session: AccountServices
    @Binding var devices: [AccountDevice]
    @Environment(\.dismiss) private var dismiss
    @State private var operation = AccountOperation()
    @State private var pendingAction: (@MainActor () async throws -> Void)?
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Devices", comment: "In Settings, Account: the heading of the devices the account is signed in on; also the title of their sheet.")).font(.title2)
            Text(tr("Where your account is signed in.", comment: "In Settings, Account, in the sheet of the devices the account is signed in on: under its title.")).foregroundStyle(.secondary)
            List(devices.sorted { ($0.current ? 1 : 0, $0.updatedAt) > ($1.current ? 1 : 0, $1.updatedAt) }) { device in
                HStack {
                    VStack(alignment: .leading) {
                        let title = [device.deviceType, device.deviceOS, device.appVersion ?? ""].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " · ")
                        Text(title.isEmpty ? tr("Unknown device", comment: "In Settings, Account, in the sheet of the devices the account is signed in on: a device that did not say what it is.") : title)
                        Text(tr("Last active: {date}", ["date": accountDate(device.updatedAt)], comment: "In Settings, Account, in the sheet of the devices the account is signed in on: when a device last used the account. {date} is a date.")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if device.current { Text(tr("This device", comment: "In Settings, Account, in the sheet of the devices the account is signed in on: beside the device Verso runs on.")).foregroundStyle(.secondary) }
                    else {
                        Button(tr("Sign Out", comment: "In Settings, Account, in the sheet of the devices the account is signed in on: a button that signs one device out."), role: .destructive) {
                            confirm {
                                try await session.client.deleteAccountDevice(device.id)
                                devices = try await session.client.accountDevices()
                            }
                        }
                    }
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            AccountOperationStatus(operation: operation)
            HStack {
                if case .accessToken = session.client.credential {
                    Button(tr("Sign Out Other Devices…", comment: "In Settings, Account, in the sheet of the devices the account is signed in on: a button that signs every other device out, after asking."), role: .destructive) {
                        confirm {
                            try await session.client.deleteOtherAccountDevices()
                            devices = try await session.client.accountDevices()
                        }
                    }.disabled(!devices.contains { !$0.current })
                }
                Spacer()
                Button(tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 520, height: 480)
        .disabled(operation.busy)
        .confirmationDialog(tr("This will revoke access. Continue?", comment: "In Settings, Account: the question before deleting an API key or signing a device out."), isPresented: $confirming, titleVisibility: .visible) {
            Button(tr("Revoke Access", comment: "In Settings, Account: the button that deletes an API key or signs a device out, in the question before."), role: .destructive) {
                if let action = pendingAction { operation.run(action) }
                pendingAction = nil
            }
            Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything."), role: .cancel) { pendingAction = nil }
        }
    }

    private func confirm(_ action: @escaping @MainActor () async throws -> Void) {
        pendingAction = action
        confirming = true
    }
}

private struct AccountKeyEditor: View {
    let session: AccountServices
    let key: AccountAPIKey?
    let onSave: @MainActor () async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var permissions: Set<String> = ["asset.read"]
    @State private var search = ""
    @State private var secret: String?
    @State private var operation = AccountOperation()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(key == nil ? tr("Create API Key", comment: "In Settings, Account, in the sheet that makes or renames an API key: its title when it makes one.") : tr("Rename API Key", comment: "In Settings, Account, in the sheet that makes or renames an API key: its title when it renames one.")).font(.title2)
            if let secret {
                Text(tr("Copy this key now. It cannot be shown again.", comment: "In Settings, Account, in the sheet that makes or renames an API key: once the key is made, above it."))
                Text(secret).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Button(tr("Copy Key", comment: "In Settings, Account, in the sheet that makes or renames an API key: a button that copies the new key to the clipboard.")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(secret, forType: .string) }
                Button(tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")) { self.secret = nil; dismiss() }.keyboardShortcut(.defaultAction)
            } else {
                TextField(tr("Name", comment: "A label or column for an item's name."), text: $name).textFieldStyle(.roundedBorder)
                if key == nil {
                    Text(tr("Choose only the permissions this key needs.", comment: "In Settings, Account, in the sheet that makes or renames an API key: above the list of permissions.")).foregroundStyle(.secondary)
                    TextField(tr("Filter permissions", comment: "In Settings, Account, in the sheet that makes or renames an API key: the placeholder of the field that narrows the list of permissions."), text: $search).textFieldStyle(.roundedBorder)
                    ScrollView {
                        LazyVStack(alignment: .leading) {
                            ForEach(AccountPermissions.all.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { permission in
                                Toggle(permission, isOn: Binding(get: { permissions.contains(permission) }, set: {
                                    if $0 { permissions.insert(permission) } else { permissions.remove(permission) }
                                }))
                            }
                        }
                    }
                }
                AccountOperationStatus(operation: operation)
                HStack {
                    Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything.")) { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(key == nil ? tr("Create", comment: "In Settings, Account, in the sheet that makes or renames an API key: the button that makes the key.") : tr("Save", comment: "A button that saves the changes made in a sheet or form.")) {
                        operation.run {
                            if let key {
                                try await session.client.renameAccountKey(id: key.id, name: name.trimmingCharacters(in: .whitespacesAndNewlines))
                                try await onSave()
                                dismiss()
                            } else {
                                let created = try await session.client.createAccountKey(name: name.trimmingCharacters(in: .whitespacesAndNewlines), permissions: permissions.sorted())
                                secret = created.secret
                                try await onSave()
                            }
                        }
                    }.keyboardShortcut(.defaultAction)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (key != nil && name.trimmingCharacters(in: .whitespacesAndNewlines) == key?.name) || permissions.isEmpty || operation.busy)
                }
            }
        }
        .padding(24).frame(width: 480, height: key == nil ? 520 : 220)
        .interactiveDismissDisabled(secret != nil || operation.busy)
        .onAppear { name = key?.name ?? "" }
        .onDisappear { secret = nil }
    }
}
