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
            Section("Change Password") {
                SecureField("Current Password", text: $password)
                SecureField("New Password", text: $newPassword)
                SecureField("Confirm New Password", text: $confirmPassword)
                Toggle("Sign Out Other Devices", isOn: $invalidateSessions)
                Button("Change Password") {
                    operation.run {
                        try await session.client.changeAccountPassword(current: password, new: newPassword, invalidateSessions: invalidateSessions)
                        password = ""; newPassword = ""; confirmPassword = ""
                        try? await session.refreshAccountUser()
                        changed()
                        operation.message = String(localized: "Password changed.")
                    }
                }.disabled(password.isEmpty || newPassword.count < 8 || newPassword != confirmPassword || operation.busy)
                Text("Use at least 8 characters.").font(.caption).foregroundStyle(.secondary)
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
            Section("Locked Folder") {
                Toggle("Unlock with Touch ID", isOn: $touchIDEnabled)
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
                     ? "After you unlock the Locked Folder with your PIN once, Touch ID unlocks it. The PIN is kept in your login keychain on this Mac and given back by the app only after Touch ID. It's forgotten when you turn this off, sign out, or add or remove a fingerprint."
                     : "This Mac doesn't have Touch ID set up.")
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
            Section("API Keys") {
                ForEach(keys) { key in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(key.name)
                            Text(key.permissions.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Button("Rename") { editingKey = key; showingKey = true }
                        Button("Delete", role: .destructive) { deleting = key }
                    }
                }
                Button("Create API Key…") { editingKey = nil; showingKey = true }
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
            .confirmationDialog("This will revoke access. Continue?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { key in
                Button("Revoke Access", role: .destructive) {
                    operation.run {
                        try await session.client.deleteAccountKey(key.id)
                        keys = try await session.client.accountKeys()
                    }
                }
                Button("Cancel", role: .cancel) {}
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
            Section("Devices") {
                LabeledContent {
                    Button("Show Devices…") { showingDevices = true }
                } label: {
                    Text("Signed In")
                    Text("^[\(devices.count) device](inflect: true)")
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
            Text("Devices").font(.title2)
            Text("Where your account is signed in.").foregroundStyle(.secondary)
            List(devices.sorted { ($0.current ? 1 : 0, $0.updatedAt) > ($1.current ? 1 : 0, $1.updatedAt) }) { device in
                HStack {
                    VStack(alignment: .leading) {
                        let title = [device.deviceType, device.deviceOS, device.appVersion ?? ""].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " · ")
                        Text(title.isEmpty ? String(localized: "Unknown device") : title)
                        Text("Last active: \(accountDate(device.updatedAt))").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if device.current { Text("This device").foregroundStyle(.secondary) }
                    else {
                        Button("Sign Out", role: .destructive) {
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
                    Button("Sign Out Other Devices…", role: .destructive) {
                        confirm {
                            try await session.client.deleteOtherAccountDevices()
                            devices = try await session.client.accountDevices()
                        }
                    }.disabled(!devices.contains { !$0.current })
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 520, height: 480)
        .disabled(operation.busy)
        .confirmationDialog("This will revoke access. Continue?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Revoke Access", role: .destructive) {
                if let action = pendingAction { operation.run(action) }
                pendingAction = nil
            }
            Button("Cancel", role: .cancel) { pendingAction = nil }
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
            Text(key == nil ? "Create API Key" : "Rename API Key").font(.title2)
            if let secret {
                Text("Copy this key now. It cannot be shown again.")
                Text(secret).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Button("Copy Key") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(secret, forType: .string) }
                Button("Done") { self.secret = nil; dismiss() }.keyboardShortcut(.defaultAction)
            } else {
                TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                if key == nil {
                    Text("Choose only the permissions this key needs.").foregroundStyle(.secondary)
                    TextField("Filter permissions", text: $search).textFieldStyle(.roundedBorder)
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
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(key == nil ? "Create" : "Save") {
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
