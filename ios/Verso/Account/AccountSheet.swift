// The account's sheet on iOS, opened from its picture in Collections' toolbar (ARCHITECTURE.md, "Verso on the iPhone":
// Preferences live here): first the notifications while there are any (AccountNotifications.swift), where the Mac and
// Linux have the bell; then the profile with its picture, name and email, the storage used and the server (with the
// certificate trusted for it, and Forget), the account's Immich features, its password and security (with the Locked
// Folder's Unlock with Face ID, the API keys and the devices signed in, a page of their own), Administration for an
// admin, backing this iPhone up (BackupSettingsSection), Verso Settings (AccountVersoSettingsPage: what Verso itself
// does on this device, as the Mac's General and Appearance), About Verso, and Sign Out. A list of iOS's own, as
// Settings has the Apple Account; what each page does is the Mac's Settings'. The server's notifications and the
// account are read again as it opens and on a pull.

import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct AccountSheet: View {
    let services: AccountServices
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingSignOut = false
    @State private var forgettingCertificate = false
    /// The files in Verso Drive's Upload that have not reached Immich, which signing out removes with the drive.
    @State private var filesWaitingInUpload = 0

    var body: some View {
        NavigationStack {
            List {
                AccountNotificationsSections(services: services)
                Section {
                    AccountProfileHeader(services: services)
                        .listRowBackground(Color.clear)
                }
                Section {
                    NavigationLink {
                        AccountNamePage(services: services)
                    } label: {
                        LabeledContent(tr("Name", comment: "The account's name, as a row in the account's sheet, the title of the page that changes it, and that page's field."),
                                       value: services.user?.name ?? "")
                    }
                    LabeledContent(tr("Email", comment: "A row in the account's sheet beside the account's email address.")) {
                        Text(services.user?.email ?? "").textSelection(.enabled)
                    }
                    storage
                }
                Section(tr("Server", comment: "A group's title in the account's sheet, over the Immich server's address and version.")) {
                    LabeledContent(tr("Address", comment: "A row in the account's sheet, Server, beside the server's address.")) {
                        Text(services.client.serverURL.absoluteString).textSelection(.enabled)
                    }
                    LabeledContent(String("Immich"),
                                   value: services.version?.description
                                       ?? tr("Unknown", comment: "Beside Immich in the account's sheet when the server's version is not known."))
                    // A session from a password and one from a browser look the same afterwards, so only a key is said.
                    if case .apiKey = services.client.credential {
                        LabeledContent(tr("Signed In With", comment: "A row in the account's sheet, Server, beside how Verso signed in, shown only for an API key."),
                                       value: tr("API Key", comment: "Beside Signed In With in the account's sheet: Verso signed in with an Immich API key."))
                    }
                    // The certificate trusted for the server where this device does not trust its own (ARCHITECTURE.md,
                    // "A certificate of the server's own"), and forgetting it, which closes the sheet: the question
                    // about the server's certificate then comes over the library.
                    if let certificate = services.trustedCertificate {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("Trusted Certificate (SHA-256)", comment: "A row in the account's sheet, Server, over the fingerprint of the server's certificate trusted on this device."))
                            Text(CertificateQuestion.lines(certificate, pairs: 8))
                                .font(.footnote.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("trustedCertificate")
                        Button(tr("Forget Certificate…", comment: "A button in the account's sheet that stops trusting the server's certificate trusted on this device; it asks first."),
                               role: .destructive) { forgettingCertificate = true }
                            .confirmationDialog(tr("Forget the Certificate?", comment: "The title of the question asked before forgetting the server's trusted certificate."),
                                                isPresented: $forgettingCertificate,
                                                titleVisibility: .visible) {
                                Button(tr("Forget", comment: "The button in the question that forgets the server's trusted certificate."), role: .destructive) {
                                    dismiss()
                                    services.forgetCertificate()
                                }
                            } message: {
                                Text(tr("Verso stops trusting this certificate and connects again, asking about the server's certificate, unless this {device} trusts it.",
                                         ["device": UIDevice.current.model],
                                         comment: "The message of the question before forgetting the server's trusted certificate. {device} is iPhone or iPad, the device's name, untranslated."))
                            }
                    }
                }
                Section {
                    NavigationLink {
                        AccountPreferencesPage(services: services)
                    } label: {
                        Label(tr("Immich Features", comment: "The title of the page in the account's sheet with the account's features and settings kept on the Immich server. Keep Immich's name."),
                              systemImage: "switch.2")
                    }
                    NavigationLink {
                        AccountSecurityPage(services: services)
                    } label: {
                        Label(tr("Password and Security", comment: "A row in the account's sheet, and the title of its page: the account's password, Face ID for the Locked Folder, API keys and devices."),
                              systemImage: "lock")
                    }
                    NavigationLink {
                        AccountAppleTVPage(services: services)
                    } label: {
                        Label(tr("Set Up Apple TV", comment: "A row in the account's sheet, and the title of its page, that signs an Apple TV in to this account. Keep Apple TV's name."),
                              systemImage: "appletv")
                    }
                    if services.user?.isAdmin == true {
                        NavigationLink {
                            AccountAdministrationPage(services: services)
                        } label: {
                            Label(tr("Administration", comment: "A row in the account's sheet for an administrator, and the title of its page: the Immich server's users and jobs."),
                                  systemImage: "server.rack")
                        }
                    }
                }
                BackupSettingsSection(services: services)
                Section {
                    NavigationLink {
                        AccountVersoSettingsPage(services: services)
                    } label: {
                        Label(tr("Verso Settings", comment: "The title of the page in the account's sheet with what Verso itself does on this device. Keep Verso's name."),
                              systemImage: "gearshape")
                    }
                }
                Section {
                    NavigationLink {
                        AccountAboutPage()
                    } label: {
                        Label(tr("About Verso", comment: "The title of the About page in the account's sheet. Keep Verso's name."), systemImage: "info.circle")
                    }
                }
                Section {
                    Button(tr("Sign Out", comment: "A button or menu item that signs out of the Immich server on this device."), role: .destructive) {
                        Task {
                            filesWaitingInUpload = await VersoDrive.shared.filesWaitingInUpload()
                            confirmingSignOut = true
                        }
                    }
                        .frame(maxWidth: .infinity)
                        .disabled(app.switching)
                        .confirmationDialog(tr("Sign out of {server}?", ["server": serverName],
                                               comment: "The title of the question asked before signing out. {server} is the server's host name, as photos.example.org."),
                                            isPresented: $confirmingSignOut,
                                            titleVisibility: .visible) {
                            Button(tr("Sign Out", comment: "A button or menu item that signs out of the Immich server on this device."), role: .destructive) {
                                Task { await app.signOut() }
                            }
                        } message: {
                            Text(signOutMessage)
                        }
                }
            }
            .refreshable { await reload() }
            .navigationTitle(tr("Account", comment: "The title of the account's sheet, with its notifications, profile, settings and Sign Out."))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .task { await reload() }
    }

    /// The server's notifications, then the storage used and the picture, as they are now.
    private func reload() async {
        await services.reloadNotificationsNow()
        try? await services.refreshAccountUser()
    }

    @ViewBuilder
    private var storage: some View {
        if let used = services.user?.quotaUsageInBytes {
            if let quota = services.user?.quotaSizeInBytes, quota > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent(tr("Storage", comment: "A row in the account's sheet: how much room the account's photos take on the Immich server."),
                                   value: tr("{used} of {quota}", ["used": used.formatted(.byteCount(style: .file)),
                                                                   "quota": quota.formatted(.byteCount(style: .file))],
                                             comment: "Beside Storage in the account's sheet. {used} is the room the account's photos take, as 12.3 GB; {quota} is the most the server allows it, as 100 GB."))
                    ProgressView(value: Double(min(max(used, 0), quota)), total: Double(quota))
                        .tint(Double(used) / Double(quota) > 0.9 ? .orange : .accentColor)
                }
            } else {
                LabeledContent(tr("Storage", comment: "A row in the account's sheet: how much room the account's photos take on the Immich server."),
                               value: tr("{used} used", ["used": used.formatted(.byteCount(style: .file))],
                                         comment: "Beside Storage in the account's sheet, where the server sets no limit. {used} is the room the account's photos take, as 12.3 GB."))
            }
        }
    }

    private var serverName: String {
        services.client.serverURL.host() ?? services.client.serverURL.absoluteString
    }

    private var signOutMessage: String {
        let forgets = tr("Verso forgets this account on this {device}. Your photos and videos stay in your Immich library.",
                         ["device": UIDevice.current.model],
                         comment: "The message of the question asked before signing out. {device} is iPhone or iPad, the device's name, untranslated.")
        let importing = services.upload.isRunning
            ? " " + tr("The import under way stops.",
                       comment: "Added to the message of the question asked before signing out while photos are being imported.")
            : ""
        let waiting = AccountDrivePage.waitingMessage(filesWaitingInUpload)
        return forgets + importing + (waiting.isEmpty ? "" : " " + waiting)
    }

}

/// The top of the account's sheet: the picture large, with Edit under it to choose another or remove it, then the
/// name and email.
private struct AccountProfileHeader: View {
    let services: AccountServices
    @State private var operation = AccountOperation()
    @State private var choosingPicture = false
    @State private var pickedPicture: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 8) {
            AccountCircle(user: services.user, picture: services.profilePicture, size: 88)
                .overlay {
                    if operation.busy {
                        Circle().fill(.black.opacity(0.35))
                        ProgressView().tint(.white)
                    }
                }
            Menu {
                Button(tr("Choose Photo…", comment: "A menu item under the account's picture that chooses a photo from the device as the profile picture."),
                       systemImage: "photo.on.rectangle") { choosingPicture = true }
                if services.user?.profileImagePath?.isEmpty == false {
                    Button(tr("Remove Photo", comment: "A menu item under the account's picture that removes the profile picture."),
                           systemImage: "trash", role: .destructive) {
                        operation.run {
                            try await services.client.removeAccountPicture()
                            try await services.refreshAccountUser()
                        }
                    }
                }
            } label: {
                Text(tr("Edit", comment: "A button or menu item that starts editing the item it is on."))
                    .font(.footnote.weight(.semibold))
            }
            .disabled(operation.busy)
            if let user = services.user {
                Text(user.name.isEmpty ? user.email : user.name)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                if !user.name.isEmpty {
                    Text(user.email)
                        .foregroundStyle(.secondary)
                }
                if user.isAdmin == true {
                    Text(tr("Administrator", comment: "Under the account's name in the account's sheet when the account is an administrator of the Immich server."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if let error = operation.error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .photosPicker(isPresented: $choosingPicture, selection: $pickedPicture, matching: .images)
        .onChange(of: pickedPicture) { _, item in
            guard let item else { return }
            pickedPicture = nil
            operation.run {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw ImmichError.http(400, tr("The photo could not be read.",
                                                     comment: "An error in the account's sheet when the photo chosen as the profile picture cannot be read."))
                }
                let jpeg = try await Task.detached(priority: .userInitiated) {
                    try accountPictureJPEG(from: data)
                }.value
                try await services.client.uploadAccountPicture(jpeg)
                try await services.refreshAccountUser()
            }
        }
    }
}

/// The account's name, as Immich shows it to the people albums are shared with.
private struct AccountNamePage: View {
    let services: AccountServices
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var operation = AccountOperation()
    @FocusState private var focused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                TextField(tr("Name", comment: "The account's name, as a row in the account's sheet, the title of the page that changes it, and that page's field."), text: $name)
                    .textContentType(.name)
                    .submitLabel(.done)
                    .focused($focused)
                    .onSubmit(save)
            } footer: {
                if let error = operation.error {
                    Text(error).foregroundStyle(.red)
                } else {
                    Text(tr("The name people see when you share albums with them.", comment: "The footer under the name field on the account's Name page."))
                }
            }
        }
        .navigationTitle(tr("Name", comment: "The account's name, as a row in the account's sheet, the title of the page that changes it, and that page's field."))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if operation.busy {
                    ProgressView()
                } else {
                    Button(tr("Save", comment: "A button that keeps the changes made on the sheet or page it is on."), action: save)
                        .disabled(trimmed.isEmpty || trimmed == services.user?.name)
                }
            }
        }
        .onAppear {
            name = services.user?.name ?? ""
            focused = true
        }
    }

    private func save() {
        guard !trimmed.isEmpty, trimmed != services.user?.name else { return }
        let newName = trimmed
        operation.run {
            _ = try await services.client.updateAccountName(newName)
            try await services.refreshAccountUser()
            dismiss()
        }
    }
}

/// A square JPEG of at most 512 pixels from the chosen photo, as the Mac makes a profile picture.
nonisolated private func accountPictureJPEG(from data: Data) throws -> Data {
    guard data.count <= 50 * 1024 * 1024,
          let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceThumbnailMaxPixelSize: 512,
          ] as CFDictionary) else {
        throw ImmichError.http(400, tr("Choose a supported photo smaller than 50 MB.",
                                       comment: "An error in the account's sheet when the photo chosen as the profile picture is too large or cannot be read."))
    }
    let side = min(image.width, image.height)
    let square = CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)
    let output = NSMutableData()
    guard let cropped = image.cropping(to: square),
          let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
        throw ImmichError.http(400, tr("The profile picture could not be made.",
                                       comment: "An error in the account's sheet when the chosen photo cannot be made into a profile picture."))
    }
    CGImageDestinationAddImage(destination, cropped, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
        throw ImmichError.http(400, tr("The profile picture could not be made.",
                                       comment: "An error in the account's sheet when the chosen photo cannot be made into a profile picture."))
    }
    return output as Data
}

/// What an account operation came to, under the form that ran it: a spinner while it runs, then its message or error.
struct AccountOperationMessage: View {
    let operation: AccountOperation

    var body: some View {
        if operation.busy {
            ProgressView()
                .frame(maxWidth: .infinity)
        }
        if let error = operation.error {
            Text(error)
                .foregroundStyle(.red)
                .textSelection(.enabled)
        }
        if let message = operation.message {
            Text(message)
                .foregroundStyle(.secondary)
        }
    }
}
