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
            Section("Profile") {
                HStack {
                    AccountAvatar(services: session, size: 64)
                    VStack(alignment: .leading) {
                        Text(session.user?.name ?? "").font(.headline)
                        Text(session.user?.email ?? "").textSelection(.enabled)
                    }
                }
                TextField("Name", text: $name)
                Button("Save Name") {
                    operation.run {
                        _ = try await session.client.updateAccountName(name.trimmingCharacters(in: .whitespacesAndNewlines))
                        try await session.refreshAccountUser()
                        operation.message = String(localized: "Name saved.")
                    }
                }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines) == session.user?.name)
                HStack {
                    Button("Choose Profile Picture…") { importing = true }
                    Button("Remove Picture", role: .destructive) {
                        operation.run {
                            try await session.client.removeAccountPicture()
                            try await session.refreshAccountUser()
                        }
                    }.disabled(session.user?.profileImagePath?.isEmpty != false)
                }
            }
            Section("Storage") {
                if let used = session.user?.quotaUsageInBytes {
                    LabeledContent("Used", value: used.formatted(.byteCount(style: .file)))
                    if let quota = session.user?.quotaSizeInBytes, quota > 0 {
                        ProgressView(value: Double(min(max(used, 0), quota)), total: Double(quota))
                        LabeledContent("Quota", value: quota.formatted(.byteCount(style: .file)))
                    } else { LabeledContent("Quota", value: "Unlimited") }
                } else { Text("Storage usage is unavailable.").foregroundStyle(.secondary) }
            }
            Section("Server") {
                LabeledContent("Address") { Text(session.client.serverURL.absoluteString).textSelection(.enabled) }
                LabeledContent("Version", value: session.version?.description ?? "—")
                // A session from a password and one from a browser look the same afterwards, so only a key is said.
                if case .apiKey = session.client.credential {
                    LabeledContent("Signed in with") { Text("API Key") }
                }
                // The certificate trusted for the server where the Mac does not trust its own (ARCHITECTURE.md, "A
                // certificate of the server's own"), and forgetting it.
                if let certificate = session.trustedCertificate {
                    LabeledContent("Trusted Certificate (SHA-256)") {
                        VStack(alignment: .trailing, spacing: 6) {
                            Text(CertificateQuestion.lines(certificate, pairs: 8))
                                .font(.body.monospaced())
                                .multilineTextAlignment(.trailing)
                                .textSelection(.enabled)
                            Button("Forget…") { forgettingCertificate = true }
                        }
                    }
                    .confirmationDialog("Forget the Certificate?", isPresented: $forgettingCertificate) {
                        Button("Forget", role: .destructive) {
                            // Settings closes, so the question about the server's certificate shows over the library.
                            NSApp.keyWindow?.performClose(nil)
                            session.forgetCertificate()
                        }
                    } message: {
                        Text("Verso stops trusting this certificate and connects again, asking about the server's certificate, unless this Mac trusts it.")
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
            SettingsView().tabItem { Label("General", systemImage: "gearshape") }.tag("general")
            AppearanceSettingsView().tabItem { Label("Appearance", systemImage: "paintpalette") }.tag("appearance")
            if let session = app.services {
                AccountSettingsView(session: session).id("profile-\(ObjectIdentifier(session))")
                    .tabItem { Label("Account", systemImage: "person.crop.circle") }.tag("account")
                AccountPreferencesView(session: session).id("preferences-\(ObjectIdentifier(session))")
                    .tabItem { Label("Immich Features", systemImage: "switch.2") }.tag("preferences")
            }
            VersoDriveSettingsView().tabItem { Label("Verso Drive", image: "SidebarSymbol") }.tag("drive") // Verso Drive
            CrosslinkSettingsView().tabItem { Label("Other Apps", systemImage: "link") }.tag("crosslink") // Crosslink
            AISettingsView().tabItem { Label("AI", systemImage: "sparkles") }.tag("ai") // AI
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
        throw ImmichError.http(400, String(localized: "Choose a supported image smaller than 50 MB."))
    }
    let side = min(image.width, image.height)
    guard let square = image.cropping(to: CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)) else {
        throw ImmichError.http(400, String(localized: "Could not crop the profile picture."))
    }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
        throw ImmichError.http(400, String(localized: "Could not encode the profile picture."))
    }
    CGImageDestinationAddImage(destination, square, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw ImmichError.http(400, String(localized: "Could not encode the profile picture.")) }
    return data as Data
}
