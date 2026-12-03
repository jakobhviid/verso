import AppKit
import SwiftUI

/// The signed-in account and its notifications, at the bottom of the sidebar. They are about
/// who is signed in to which server, not about the page shown, so they stay out of the toolbar.
struct AccountSidebarFooter<Controls: View>: View {
    let services: AccountServices
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: 6) {
            AccountMenu(services: services)
            AccountNotificationBell(session: services)
            controls
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10).padding(.vertical, 8)
    }
}

struct AccountMenu: View {
    let services: AccountServices
    @Environment(AppModel.self) private var app
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @AppStorage(AccountSettingsTabs.selectionKey) private var settingsTab = "general"
    @State private var serverVersion: String?

    var body: some View {
        Menu {
            if let user = services.user {
                Text(user.email)
                if let storage = AccountMenu.storageText(user) { Text(storage) }
            }
            Text(services.client.serverURL.absoluteString)
            if let serverVersion { Text(verbatim: "Immich \(serverVersion)") }
            Divider()
            Button(tr("Account Settings…", comment: "In the account menu at the foot of the sidebar: opens Settings at the Account tab.")) { settingsTab = "account"; openSettings() }
            // The app's Settings, also in the app menu (⌘,), found with the account's own.
            Button(tr("Settings…", comment: "An item of the menu bar icon's menu: opens Verso's Settings window.")) { openSettings() }
            if services.user?.isAdmin == true {
                Button(tr("Administration…", comment: "A menu item that opens the window that administers the Immich server, for an administrator.")) { openWindow(id: "admin") } // Admin
            }
            Divider()
            Button(tr("Sign Out…", comment: "A menu item that signs out of the Immich server, after asking."), role: .destructive) { SignOutQuestion.ask(app) }.disabled(app.switching)
        } label: {
            AccountMenuLabel(services: services)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(tr("Account", context: "settings", comment: "The name of the Account tab of Verso's Settings window; also the account menu's tooltip."))
        .task(id: services.client.serverURL) {
            if let version = try? await services.client.serverVersion() { serverVersion = version.description }
        }
    }

    /// The storage used, and of how much where the account has a quota: under the name, and in the menu.
    static func storageText(_ user: User) -> String? {
        guard let used = user.quotaUsageInBytes else { return nil }
        let usedText = used.formatted(.byteCount(style: .file))
        if let quota = user.quotaSizeInBytes, quota > 0 {
            return tr("{used} of {quota} used", ["used": usedText, "quota": quota.formatted(.byteCount(style: .file))], comment: "In the account menu at the foot of the sidebar: the account's storage. {used} and {quota} are sizes, as 2 GB and 10 GB.")
        }
        return tr("{used} used", ["used": usedText], comment: "In the account menu at the foot of the sidebar: the account's storage, with no quota. {used} is a size, as 2 GB.")
    }
}

private struct AccountMenuLabel: View {
    let services: AccountServices

    var body: some View {
        HStack(spacing: 8) {
            AccountAvatar(services: services, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(displayName).lineLimit(1)
                // The storage used, which says more at a glance than the server's address, now in the menu.
                if let storage = services.user.flatMap(AccountMenu.storageText) {
                    Text(storage).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            // Says that it opens, and where: the account's menu, with Settings, opens upward from the sidebar's foot.
            Image(systemName: "chevron.up").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var displayName: String {
        guard let user = services.user else { return tr("Account", context: "settings", comment: "The name of the Account tab of Verso's Settings window; also the account menu's tooltip.") }
        return user.name.isEmpty ? user.email : user.name
    }
}

/// The question Sign Out… asks, from the account menu at the sidebar's foot and from Verso's menu: whether to sign out
/// of the server, what goes with the account, and what stays. Nothing is signed out without Sign Out.
@MainActor
enum SignOutQuestion {
    static func ask(_ app: AppModel) {
        guard let services = app.services, !app.switching else { return }
        let alert = NSAlert()
        alert.messageText = tr("Sign out of {server}?", ["server": services.client.serverURL.host() ?? ""],
                               comment: "The title of the question asked before signing out. {server} is the server's host name, as photos.example.org.")
        var message = [tr("Verso forgets this account on this Mac and removes the thumbnails, photos and videos it downloaded. Your library on the server stays as it is.",
                          comment: "The message of the question asked on the Mac before signing out.")]
        if VersoDrive.shared.isOn {
            message.append(tr("Verso Drive leaves Finder. Files in its Upload folder that have not reached Immich stay on this Mac, and Finder shows where.",
                              comment: "Added to the message of the question asked on the Mac before signing out, while Verso Drive is on. Upload is the folder's name, which stays in English."))
        }
        if services.upload.isRunning {
            message.append(tr("The import under way stops.",
                              comment: "Added to the message of the question asked before signing out while photos are being imported."))
        }
        alert.informativeText = message.joined(separator: " ")
        alert.addButton(withTitle: tr("Sign Out", comment: "A button or menu item that signs out of the Immich server in Verso on this device."))
            .hasDestructiveAction = true
        alert.addButton(withTitle: tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything."))
            .keyEquivalent = "\u{1b}"
        let answered = { (response: NSApplication.ModalResponse) in
            guard response == .alertFirstButtonReturn else { return }
            Task { await app.signOut() }
        }
        // A sheet on the window it was asked from; from Verso's menu with no window open, a window of its own.
        if let window = NSApp.keyWindow ?? NSApp.mainWindow, window.styleMask.contains(.titled), window.attachedSheet == nil {
            alert.beginSheetModal(for: window, completionHandler: answered)
        } else {
            NSApp.activate()
            answered(alert.runModal())
        }
    }
}

/// The profile picture, or Immich-style initials on the user's avatar colour.
struct AccountAvatar: View {
    let services: AccountServices
    let size: CGFloat

    var body: some View {
        Group {
            if let picture = services.profilePicture {
                Image(nsImage: picture).resizable().scaledToFill()
            } else {
                UserInitials(name: services.user?.name ?? "", email: services.user?.email ?? "", avatarColor: services.user?.avatarColor, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// Another user's picture (an album's members): any signed-in user may load it, as Immich's web app does. Users
/// without one, or whose picture can't be loaded, show their initials.
struct UserAvatar: View {
    @Environment(LibrarySession.self) private var session
    let user: User
    let size: CGFloat
    @State private var picture: NSImage?

    @MainActor private static let cache = NSCache<NSString, NSImage>()

    var body: some View {
        Group {
            if let picture {
                Image(nsImage: picture).resizable().scaledToFill()
            } else {
                UserInitials(name: user.name, email: user.email, avatarColor: user.avatarColor, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: user.profileImagePath) { await load() }
    }

    private func load() async {
        guard let path = user.profileImagePath, !path.isEmpty else { picture = nil; return }
        let key = "\(session.client.serverURL.absoluteString)|\(user.id)|\(path)" as NSString
        if let cached = Self.cache.object(forKey: key) { picture = cached; return }
        guard let request = try? session.client.request("users/\(user.id)/profile-image"),
              let data = try? await session.client.data(for: request),
              let image = NSImage(data: data), !Task.isCancelled else { return }
        Self.cache.setObject(image, forKey: key)
        withAnimation(.easeOut(duration: 0.2)) { picture = image }
    }
}

/// Immich-style initials on the user's avatar colour.
struct UserInitials: View {
    let name: String
    let email: String
    let avatarColor: String?
    let size: CGFloat

    var body: some View {
        Circle().fill(color).overlay {
            Text(initials).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }

    private var initials: String {
        let words = name.split(separator: " ")
        let letters = [words.first, words.count > 1 ? words.last : nil].compactMap { $0?.first }
        return letters.isEmpty ? String(email.first ?? "?").uppercased() : String(letters).uppercased()
    }

    private var color: Color {
        switch avatarColor {
        case "pink": .pink
        case "red": .red
        case "yellow": .yellow
        case "blue": .blue
        case "green": .green
        case "purple": .purple
        case "orange": .orange
        case "gray": .gray
        case "amber": Color(red: 1, green: 0.75, blue: 0)
        default: .accentColor
        }
    }
}
