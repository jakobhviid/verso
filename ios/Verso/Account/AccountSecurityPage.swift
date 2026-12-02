// The account's password, the Locked Folder's Unlock with Face ID, API keys and the devices signed in on iOS, as the
// Mac's Account tab has them, as a list of iOS's own: a row for each key, swiped to delete, asking first. The devices
// are one row, their count, opening a page of their own (AccountDevicesPage), as an account may have hundreds.

import SwiftUI
import UIKit

struct AccountSecurityPage: View {
    let services: AccountServices
    @State private var operation = AccountOperation()
    @State private var keys: [AccountAPIKey] = []
    @State private var devices: [AccountDevice] = []
    @State private var keysUnavailable = false
    @State private var devicesUnavailable = false
    @State private var keyEditor: AccountKeyEditorItem?
    @State private var password = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var logOutOthers = false
    @State private var pending: AccountRevocation?
    @AppStorage(LockedFolderFaceID.enabledKey) private var lockedFolderFaceID = true

    var body: some View {
        Form {
            if services.features.passwordLogin {
                passwordSection
            }
            if let faceID = LockedFolderFaceID.biometryName, services.client.exploreSupportsLockedFolder {
                Section {
                    // Off or on, every kept PIN is forgotten, as on the Mac.
                    Toggle(tr("Unlock with {biometry}", ["biometry": faceID],
                              comment: "A switch in Password and Security that opens the Locked Folder with the device's face or fingerprint check. {biometry} is its name, as Face ID or Touch ID."),
                           isOn: $lockedFolderFaceID)
                        .onChange(of: lockedFolderFaceID) { LockedFolderFaceID.forgetAll() }
                } header: {
                    Text(tr("Locked Folder", comment: "A group's title in Password and Security, over the switch that opens Immich's Locked Folder with Face ID."))
                } footer: {
                    Text(tr("The PIN you type for the Locked Folder is kept on this {device}, behind {biometry}, which opens it from then on. Turned off, or once {biometry} changes, it is forgotten.",
                             ["device": UIDevice.current.model, "biometry": faceID],
                             comment: "The footer under the Unlock with Face ID switch. {device} is iPhone or iPad, the device's name, untranslated; {biometry} is Face ID or Touch ID."))
                }
            }
            if !keysUnavailable {
                keysSection
            }
            if !devicesUnavailable {
                Section {
                    NavigationLink {
                        AccountDevicesPage(services: services, devices: $devices)
                    } label: {
                        LabeledContent(tr("Devices", comment: "A row in Password and Security, and the title of the page it opens: the devices and apps signed in to the account."),
                                       value: tr(one: "{count} signed in", other: "{count} signed in", count: devices.count,
                                                 comment: "Beside Devices in Password and Security: how many devices and apps are signed in to the account."))
                    }
                } footer: {
                    Text(tr("The devices and apps signed in to your account, with a password or single sign-on.",
                         comment: "The footer of the account's devices, in Password and Security and on the Devices page."))
                }
            }
            AccountOperationMessage(operation: operation)
        }
        .navigationTitle(tr("Password and Security", comment: "A row in the account's sheet, and the title of its page: the account's password, Face ID for the Locked Folder, API keys and devices."))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $keyEditor) { item in
            AccountKeyEditor(services: services, key: item.key) {
                keys = try await services.client.accountKeys()
            }
        }
        .confirmationDialog(pending?.title ?? "", isPresented: Binding(
            get: { pending != nil }, set: { shown in if !shown { pending = nil } }), titleVisibility: .visible) {
            if let action = pending {
                Button(action.button, role: .destructive) {
                    pending = nil
                    operation.run(action.work)
                }
            }
        } message: {
            Text(pending?.message ?? "")
        }
    }

    private var passwordSection: some View {
        Section {
            SecureField(tr("Current Password", comment: "A field in Password and Security for the account's password as it is now."), text: $password)
                .textContentType(.password)
            SecureField(tr("New Password", comment: "A field in Password and Security for the password the account changes to."), text: $newPassword)
                .textContentType(.newPassword)
            SecureField(tr("Confirm New Password", comment: "A field in Password and Security where the new password is typed again."),
                        text: $confirmPassword)
                .textContentType(.newPassword)
            Toggle(tr("Sign Out Other Devices", comment: "A switch in Password and Security: changing the password also signs out every other device signed in to the account."),
                   isOn: $logOutOthers)
            Button(tr("Change Password", comment: "A button in Password and Security that changes the account's password to the new one typed above it.")) {
                let current = password
                let new = newPassword
                let invalidate = logOutOthers
                operation.run {
                    try await services.client.changeAccountPassword(current: current, new: new, invalidateSessions: invalidate)
                    password = ""
                    newPassword = ""
                    confirmPassword = ""
                    if let refreshed = try? await services.client.accountDevices() { devices = refreshed }
                    try? await services.refreshAccountUser()
                    operation.message = tr("Password changed.", comment: "Shown in Password and Security once the account's password is changed.")
                }
            }
            .disabled(password.isEmpty || newPassword.count < 8 || newPassword != confirmPassword || operation.busy)
        } header: {
            Text(tr("Password", comment: "A group's title in Password and Security, over the fields that change the account's password."))
        } footer: {
            Text(tr("Use at least 8 characters.", comment: "The footer under the password fields in Password and Security."))
        }
    }

    private var keysSection: some View {
        Section {
            ForEach(keys) { key in
                Button {
                    keyEditor = AccountKeyEditorItem(key: key)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(key.name)
                            .foregroundStyle(.primary)
                        Text(permissionSummary(key))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button(tr("Delete", comment: "A button or menu item that deletes the chosen item or photos; it may ask first."), role: .destructive) {
                        confirmDeleting(key)
                    }
                }
                .contextMenu {
                    Button(tr("Rename…", comment: "A menu item that gives the API key it is on a new name."), systemImage: "pencil") { keyEditor = AccountKeyEditorItem(key: key) }
                    Button(tr("Delete…", comment: "A menu item that deletes the API key it is on, after asking."), systemImage: "trash", role: .destructive) {
                        confirmDeleting(key)
                    }
                }
            }
            Button(tr("Create API Key", comment: "A button in Password and Security that makes a new Immich API key for the account.")) { keyEditor = AccountKeyEditorItem(key: nil) }
        } header: {
            Text(tr("API Keys", comment: "A group's title in Password and Security, over the account's Immich API keys."))
        } footer: {
            Text(tr("A key lets an app or a script use your account with only the permissions you give it.",
                     comment: "The footer under the API keys in Password and Security."))
        }
    }

    private func load() async {
        do { keys = try await services.client.accountKeys() }
        catch ImmichError.http(404, _) { keysUnavailable = true }
        catch { operation.error = error.localizedDescription }
        do { devices = try await services.client.accountDevices() }
        catch ImmichError.http(404, _) { devicesUnavailable = true }
        catch { operation.error = error.localizedDescription }
    }

    private func confirmDeleting(_ key: AccountAPIKey) {
        pending = AccountRevocation(
            title: tr("Delete “{name}”?", ["name": key.name],
                      comment: "The title of the question asked before deleting an API key. {name} is the key's name, as Backup Script."),
            button: tr("Delete Key", comment: "The button in the question that deletes the API key."),
            message: tr("Apps and scripts that use this key can no longer reach your account.",
                        comment: "The message of the question asked before deleting an API key.")) {
            try await services.client.deleteAccountKey(key.id)
            keys = try await services.client.accountKeys()
        }
    }

    private func permissionSummary(_ key: AccountAPIKey) -> String {
        if key.permissions.contains("all") {
            return tr("All permissions", comment: "Under an API key's name in Password and Security, when the key may do everything the account can.")
        }
        return key.permissions.joined(separator: ", ")
    }
}

/// The devices and apps signed in to the account, in the order the server lists them: each signed out by a swipe
/// or its menu, and all but this one at once, each asking first.
struct AccountDevicesPage: View {
    let services: AccountServices
    @Binding var devices: [AccountDevice]
    @State private var operation = AccountOperation()
    @State private var pending: AccountRevocation?

    var body: some View {
        Form {
            Section {
                ForEach(devices) { device in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.title(device))
                            Text(tr("Last active {date}", ["date": accountDate(device.updatedAt)],
                                     comment: "Under a device's name on the Devices page. {date} is when it last used the account, as a date and time."))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if device.current {
                            Text(tr("This Device", comment: "Beside the device Verso runs on, in the list of devices signed in to the account."))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        if !device.current {
                            Button(tr("Sign Out", comment: "A swipe action, and the button of the question it asks, that signs a device or app out of the account."), role: .destructive) {
                                confirmSigningOut(device)
                            }
                        }
                    }
                    .contextMenu {
                        if !device.current {
                            Button(tr("Sign Out…", comment: "A menu item on a device on the Devices page that signs it out of the account, after asking."),
                                   systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                                confirmSigningOut(device)
                            }
                        }
                    }
                }
            } footer: {
                Text(tr("The devices and apps signed in to your account, with a password or single sign-on.",
                     comment: "The footer of the account's devices, in Password and Security and on the Devices page."))
            }
            if case .accessToken = services.client.credential, devices.contains(where: { !$0.current }) {
                Section {
                    Button(tr("Sign Out Other Devices…", comment: "A button on the Devices page that signs out every device but this one, after asking."),
                           role: .destructive) {
                        pending = AccountRevocation(
                            title: tr("Sign out all other devices?",
                                      comment: "The title of the question asked before signing out every other device signed in to the account."),
                            button: tr("Sign Out All", comment: "The button in the question that signs out every other device."),
                            message: tr("Every other device signed in to your account is signed out.",
                                        comment: "The message of the question asked before signing out every other device.")) {
                            try await services.client.deleteOtherAccountDevices()
                            devices = try await services.client.accountDevices()
                        }
                    }
                }
            }
            AccountOperationMessage(operation: operation)
        }
        .navigationTitle(tr("Devices", comment: "A row in Password and Security, and the title of the page it opens: the devices and apps signed in to the account."))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            if let refreshed = try? await services.client.accountDevices() { devices = refreshed }
        }
        .confirmationDialog(pending?.title ?? "", isPresented: Binding(
            get: { pending != nil }, set: { shown in if !shown { pending = nil } }), titleVisibility: .visible) {
            if let action = pending {
                Button(action.button, role: .destructive) {
                    pending = nil
                    operation.run(action.work)
                }
            }
        } message: {
            Text(pending?.message ?? "")
        }
    }

    private func confirmSigningOut(_ device: AccountDevice) {
        pending = AccountRevocation(
            title: tr("Sign out {device}?", ["device": Self.title(device)],
                      comment: "The title of the question asked before signing a device out of the account. {device} is what it is, as iPhone · iOS 26.1 · 2.1.0."),
            button: tr("Sign Out", comment: "A swipe action, and the button of the question it asks, that signs a device or app out of the account."),
            message: tr("This device is signed out of your account.",
                        comment: "The message of the question asked before signing a device out of the account.")) {
            try await services.client.deleteAccountDevice(device.id)
            devices = try await services.client.accountDevices()
        }
    }

    static func title(_ device: AccountDevice) -> String {
        let parts = [device.deviceType, device.deviceOS, device.appVersion ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty
            ? tr("Unknown Device", comment: "A device signed in to the account that does not say what it is.")
            : parts.joined(separator: " · ")
    }
}

/// Something that takes away access, asked about first.
private struct AccountRevocation {
    let title: String
    let button: String
    let message: String
    let work: @MainActor () async throws -> Void
}

private struct AccountKeyEditorItem: Identifiable {
    let id = UUID()
    let key: AccountAPIKey?
}

/// Creating an API key, with its name and permissions, or renaming one. A new key's secret is shown once, to copy.
private struct AccountKeyEditor: View {
    let services: AccountServices
    let key: AccountAPIKey?
    let onSave: @MainActor () async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var permissions: Set<String> = ["asset.read"]
    @State private var secret: String?
    @State private var copied = false
    @State private var operation = AccountOperation()

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                if let secret {
                    Section {
                        Text(secret)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                        Button(copied
                                   ? tr("Copied", comment: "The Copy Key button once the new API key is copied.")
                                   : tr("Copy Key", comment: "A button that copies the new API key, shown once, to paste elsewhere."),
                               systemImage: copied ? "checkmark" : "doc.on.doc") {
                            UIPasteboard.general.string = secret
                            copied = true
                        }
                    } header: {
                        Text(trimmed)
                    } footer: {
                        Text(tr("Copy this key now. It cannot be shown again.", comment: "The footer under a new API key, shown once."))
                    }
                } else {
                    Section {
                        TextField(tr("Name", comment: "The field where an API key's name is typed, as Backup Script."), text: $name)
                    }
                    if key == nil {
                        Section {
                            NavigationLink {
                                AccountKeyPermissionsPage(permissions: $permissions)
                            } label: {
                                LabeledContent(tr("Permissions", comment: "A row in the new API key sheet, and the title of the page it opens: what the key may do."), value: permissionsSummary)
                            }
                        } footer: {
                            Text(tr("Choose only the permissions this key needs.", comment: "The footer under Permissions in the new API key sheet."))
                        }
                    }
                    AccountOperationMessage(operation: operation)
                }
            }
            .navigationTitle(key == nil
                ? tr("New API Key", comment: "The title of the sheet that makes a new Immich API key.")
                : tr("Rename API Key", comment: "The title of the sheet that gives an API key a new name."))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if secret != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")) { dismiss() }
                    }
                }
                if secret == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Cancel", comment: "A button that closes a sheet, dialog or question without doing anything."), role: .cancel) {
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(key == nil
                               ? tr("Create", comment: "The button that makes the new API key with the name and permissions chosen.")
                               : tr("Save", comment: "A button that keeps the changes made on the sheet or page it is on."),
                               action: save)
                            .disabled(trimmed.isEmpty || trimmed == key?.name || permissions.isEmpty || operation.busy)
                    }
                }
            }
        }
        .interactiveDismissDisabled(secret != nil || operation.busy)
        .onAppear { name = key?.name ?? "" }
    }

    private var permissionsSummary: String {
        if permissions.contains("all") {
            return tr("All", comment: "Beside Permissions in the new API key sheet, when the key may do everything the account can.")
        }
        return permissions.count == 1 ? permissions.first ?? "" : permissions.count.formatted()
    }

    private func save() {
        let newName = trimmed
        let chosen = permissions.sorted()
        operation.run {
            if let key {
                try await services.client.renameAccountKey(id: key.id, name: newName)
                try await onSave()
                dismiss()
            } else {
                let created = try await services.client.createAccountKey(name: newName, permissions: chosen)
                secret = created.secret
                try await onSave()
            }
        }
    }
}

/// A new key's permissions, Immich's names for them, found by searching.
private struct AccountKeyPermissionsPage: View {
    @Binding var permissions: Set<String>
    @State private var search = ""

    var body: some View {
        let shown = AccountPermissions.all.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
        List {
            Section {
                ForEach(shown, id: \.self) { permission in
                    Toggle(permission, isOn: Binding(
                        get: { permissions.contains(permission) },
                        set: { chosen in
                            if chosen { permissions.insert(permission) } else { permissions.remove(permission) }
                        }))
                        .font(.system(.body, design: .monospaced))
                }
            } footer: {
                Text(tr("“all” gives the key everything your account can do.",
                         comment: "The footer of the API key's permissions. all is the name of Immich's permission, shown as it is in the list: keep it untranslated."))
            }
        }
        .navigationTitle(tr("Permissions", comment: "A row in the new API key sheet, and the title of the page it opens: what the key may do."))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Search Permissions", comment: "The search field's prompt on an API key's permissions page."))
    }
}
