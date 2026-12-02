import SwiftUI
import UniformTypeIdentifiers
import ImageIO

struct AccountSettingsView: View {
    let session: AccountServices
    @State private var operation = AccountOperation()
    @State private var name = ""
    @State private var importing = false
    @State private var forgettingCertificate = false
    @State private var devicesRevision = 0

    var body: some View {
        Form {
            Section(tr("Profile", comment: "In Settings, Account: the heading of the account's name and picture.")) {
                HStack {
                    AccountAvatar(services: session, size: 64)
                    VStack(alignment: .leading) {
                        Text(session.user?.name ?? "").font(.headline)
                        Text(session.user?.email ?? "").textSelection(.enabled)
                    }
                }
                TextField(tr("Name", comment: "A label or column for an item's name."), text: $name)
                Button(tr("Save Name", comment: "In Settings, Account: a button that saves the account's name.")) {
                    operation.run {
                        _ = try await session.client.updateAccountName(name.trimmingCharacters(in: .whitespacesAndNewlines))
                        try await session.refreshAccountUser()
                        operation.message = tr("Name saved.", comment: "In Settings, Account: after the account's name was saved.")
                    }
                }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines) == session.user?.name)
                HStack {
                    Button(tr("Choose Profile Picture…", comment: "In Settings, Account: a button that chooses a picture on the Mac for the account.")) { importing = true }
                    Button(tr("Remove Picture", comment: "In Settings, Account: a button that takes the account's picture away."), role: .destructive) {
                        operation.run {
                            try await session.client.removeAccountPicture()
                            try await session.refreshAccountUser()
                        }
                    }.disabled(session.user?.profileImagePath?.isEmpty != false)
                }
            }
            Section(tr("Storage", comment: "In Settings, Account: the heading of how much room the account's photos take on the server.")) {
                if let used = session.user?.quotaUsageInBytes {
                    LabeledContent(tr("Used", comment: "In Settings, Account, Storage: the label of how much room the account's photos take."), value: used.formatted(.byteCount(style: .file)))
                    if let quota = session.user?.quotaSizeInBytes, quota > 0 {
                        ProgressView(value: Double(min(max(used, 0), quota)), total: Double(quota))
                        LabeledContent(tr("Quota", comment: "In Settings, Account, Storage: the label of how much room the account may take."), value: quota.formatted(.byteCount(style: .file)))
                    } else { LabeledContent(tr("Quota", comment: "In Settings, Account, Storage: the label of how much room the account may take."), value: tr("Unlimited", comment: "In the server's administration window, Users: an account with no storage quota.")) }
                } else { Text(tr("Storage usage is unavailable.", comment: "In Settings, Account, Storage: when the server does not say.")).foregroundStyle(.secondary) }
            }
            Section(tr("Server", comment: "In Settings, Account: the heading of the server's address, version and certificate.")) {
                LabeledContent(tr("Address", comment: "In Settings, Account, Server: the label of the server's web address.")) { Text(session.client.serverURL.absoluteString).textSelection(.enabled) }
                LabeledContent(tr("Version", comment: "In Settings, Account, Server: the label of the Immich server's version."), value: session.version?.description ?? "—") // Untranslated: a dash, nothing known
                // A session from a password and one from a browser look the same afterwards, so only a key is said.
                if case .apiKey = session.client.credential {
                    LabeledContent(tr("Signed in with", comment: "In Settings, Account, Server: the label of how Verso signed in, here with an API key.")) { Text(tr("API Key", comment: "The placeholder of the sign-in window's field for an Immich API key; also the choice of signing in with one.")) }
                }
                // The certificate trusted for the server where the Mac does not trust its own (ARCHITECTURE.md, "A
                // certificate of the server's own"), and forgetting it.
                if let certificate = session.trustedCertificate {
                    LabeledContent(tr("Trusted Certificate (SHA-256)", comment: "In Settings, Account, Server: the label of the fingerprint of the server's certificate Verso trusts.")) {
                        VStack(alignment: .trailing, spacing: 6) {
                            Text(CertificateQuestion.lines(certificate, pairs: 8))
                                .font(.body.monospaced())
                                .multilineTextAlignment(.trailing)
                                .textSelection(.enabled)
                            Button(tr("Forget…", comment: "In Settings, Account, Server: a button that stops trusting the server's certificate, after asking.")) { forgettingCertificate = true }
                        }
                    }
                    .confirmationDialog(tr("Forget the Certificate?", comment: "In Settings, Account: the question before no longer trusting the server's certificate."), isPresented: $forgettingCertificate) {
                        Button(tr("Forget", comment: "In Settings, Account: the button that stops trusting the server's certificate, in the question before."), role: .destructive) {
                            // Settings closes, so the question about the server's certificate shows over the library.
                            NSApp.keyWindow?.performClose(nil)
                            session.forgetCertificate()
                        }
                    } message: {
                        Text(tr("Verso stops trusting this certificate and connects again, asking about the server's certificate, unless this Mac trusts it.", comment: "In Settings, Account: under Forget the Certificate?"))
                    }
                }
            }
            AccountOperationStatus(operation: operation)
            // The account's security, under its profile, as on Linux: one tab for the account.
            AccountPasswordSection(session: session) { devicesRevision += 1 }
            LockedFolderUnlockSection(session: session)
            AccountKeysSection(session: session)
            AccountDevicesSection(session: session, revision: devicesRevision)
        }
        .formStyle(.grouped)
        .disabled(operation.busy)
        .task { name = session.user?.name ?? "" }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
            operation.run {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let jpeg = try await Task.detached(priority: .userInitiated) {
                    try accountProfileJPEG(url: url)
                }.value
                try await session.client.uploadAccountPicture(jpeg)
                try await session.refreshAccountUser()
            }
        }
    }
}

struct AccountOperationStatus: View {
    let operation: AccountOperation
    var body: some View {
        if operation.busy { ProgressView().controlSize(.small) }
        if let error = operation.error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
        if let message = operation.message { Text(message).foregroundStyle(.secondary) }
    }
}

struct AccountSettingsTabs: View {
    /// Stored so the account menu can open Settings on the Account tab.
    static let selectionKey = "settingsTab"
    @Environment(AppModel.self) private var app
    @AppStorage(selectionKey) private var tab = "general"
    var body: some View {
        TabView(selection: $tab) {
            // The same pages, by the same names, as Linux's Preferences and the iPhone's: Verso's own settings, its
            // looks, the account, the account's settings in Immich, the drive and the other apps.
            SettingsView().tabItem { Label(tr("General", comment: "The name of the General tab of Verso's Settings window."), systemImage: "gearshape") }.tag("general")
            AppearanceSettingsView().tabItem { Label(tr("Appearance", comment: "The name of the Appearance tab of Verso's Settings window."), systemImage: "paintpalette") }.tag("appearance")
            if let session = app.services {
                AccountSettingsView(session: session).id("profile-\(ObjectIdentifier(session))")
                    .tabItem { Label(tr("Account", context: "settings", comment: "The name of the Account tab of Verso's Settings window; also the account menu's tooltip."), systemImage: "person.crop.circle") }.tag("account")
                AccountPreferencesView(session: session).id("preferences-\(ObjectIdentifier(session))")
                    .tabItem { Label(tr("Immich Features", comment: "The name of the tab of Verso's Settings window with the account's settings in Immich."), systemImage: "switch.2") }.tag("preferences")
            }
            VersoDriveSettingsView().tabItem { Label(tr("Verso Drive", comment: "Verso Drive, Verso's name for the library as files in Finder or the Files app, as a switch, a tab, a menu item or a title. A name: keep it unless your language writes names in another script."), image: "SidebarSymbol") }.tag("drive") // Verso Drive
            CrosslinkSettingsView().tabItem { Label(tr("Other Apps", comment: "The name of the tab of Verso's Settings window about Immich Crosslink and Immich's web app."), systemImage: "link") }.tag("crosslink") // Crosslink
            AISettingsView().tabItem { Label(tr("AI", comment: "The name of the tab of Verso's Settings window about AI agents using Verso."), systemImage: "sparkles") }.tag("ai") // AI
        }
        .frame(width: 640, height: tab == "general" ? 640 : tab == "crosslink" ? 420 : tab == "appearance" ? 520 : tab == "ai" ? 560 : 650)
        // The window changes height with the tab, as the system's settings windows do.
        .animation(.smooth(duration: 0.25), value: tab)
        .onChange(of: app.services == nil, initial: true) { _, signedOut in
            // `security`, kept by a build with a tab of that name, is Account's.
            if tab == "security" { tab = "account" }
            if signedOut, !["general", "appearance", "crosslink", "drive", "ai"].contains(tab) { tab = "general" }
        }
    }
}

nonisolated func accountProfileJPEG(url: URL) throws -> Data {
    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    guard size <= 50 * 1024 * 1024,
          let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512
          ] as CFDictionary) else {
        throw ImmichError.http(400, tr("Choose a supported image smaller than 50 MB.", comment: "In Settings, Account: when the picture chosen for the account cannot be used."))
    }
    let side = min(image.width, image.height)
    guard let square = image.cropping(to: CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)) else {
        throw ImmichError.http(400, tr("Could not crop the profile picture.", comment: "In Settings, Account: when the picture chosen for the account could not be cut to a square."))
    }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
        throw ImmichError.http(400, tr("Could not encode the profile picture.", comment: "In Settings, Account: when the picture chosen for the account could not be prepared for the server."))
    }
    CGImageDestinationAddImage(destination, square, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw ImmichError.http(400, tr("Could not encode the profile picture.", comment: "In Settings, Account: when the picture chosen for the account could not be prepared for the server.")) }
    return data as Data
}
