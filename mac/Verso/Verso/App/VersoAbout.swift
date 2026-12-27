import AppKit
import SwiftUI

/// About Verso: the standard About panel with the version and build number, what Verso is, the credits and the AI
/// disclosure. The non-affiliation notice is its copyright line (Info.plist), which the panel always shows.
struct AboutCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(tr("About Verso", comment: "The Verso menu's item that opens the About window.")) { showAbout() }
        }
    }
}

/// Help > Welcome to Verso…: the welcome's every page again, in the front window, with the settings as they are.
struct WelcomeCommands: Commands {
    @FocusedValue(\.librarySession) private var session

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button(tr("Welcome to Verso…", comment: "A Help menu item that shows the pages of Welcome to Verso again.")) {
                guard let session else { return }
                WelcomeCenter.shared.showAll(services: session.services, owner: ObjectIdentifier(session), backup: false)
            }
            .disabled(session == nil)
        }
    }
}

@MainActor
private func showAbout() {
    let credits = NSMutableAttributedString()
    let body: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                                               .foregroundColor: NSColor.labelColor]
    let heading: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize),
                                                  .foregroundColor: NSColor.labelColor]
    func add(_ text: String, _ attributes: [NSAttributedString.Key: Any], link: String? = nil) {
        var attributes = attributes
        if let link { attributes[.link] = URL(string: link) }
        credits.append(NSAttributedString(string: text, attributes: attributes))
    }
    /// A translated sentence whose `{name}` values are links, in the places the translation puts them.
    func addLinked(_ text: String, _ links: [String: (label: String, address: String)]) {
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            add(String(rest[..<open]), body)
            let name = String(rest[rest.index(after: open)..<close])
            if let link = links[name] { add(link.label, body, link: link.address) } else { add(String(rest[open...close]), body) }
            rest = rest[rest.index(after: close)...]
        }
        add(String(rest), body)
    }
    add(tr("Your Immich photos and videos, on your Mac. By Jakob Hviid, under the MIT license.", comment: "In Verso's About window: what Verso is, who made it and its license. Keep the name as it is.") + "\n\n", body)
    add(tr("Built from Immich Gallery", comment: "In Verso's About window: the heading of the credit to Immich Gallery, the app Verso on the Mac starts from. Immich Gallery is a name.") + "\n", heading)
    add(tr("Immich Gallery for the Mac, by Alessandro Craciun, with contributions by Jakob Hviid", comment: "In Verso's About window: the credit to Immich Gallery, a link to it. Keep the names, and Alessandro Craciun before Jakob Hviid."), body,
        link: "https://github.com/IGOLz/ImmichGallery")
    add("\n\n" + tr("The drive and the Immich API layer", comment: "In Verso's About window: the heading of the credit to Immich Mount, where Verso Drive and the code that talks to Immich come from.") + "\n", heading)
    addLinked(tr("{mount}, whose API layer started from {library}",
                 comment: "In Verso's About window: the credit to Immich Mount and immich-rs, each a link. {mount} is Immich Mount and {library} immich-rs, names that stay as they are."),
              ["mount": ("Immich Mount", "https://jakob.hviid.phd/immich-mount/"),
               "library": ("immich-rs", "https://github.com/boul2gom/immich-rs")])
    add("\n\n" + tr("AI disclosure", comment: "In Verso's About window: the heading of the note that AI coding agents helped write Verso.") + "\n", heading)
    add(tr("Parts of this project were written with the assistance of AI coding agents. All changes are reviewed by the maintainer.", comment: "In Verso's About window: the note that AI coding agents helped write Verso."), body)
    NSApplication.shared.activate()
    // The version with its build number beside it (AppVersion.shown); the empty `.version` keeps the panel from adding
    // the build number in brackets a second time.
    NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits, .applicationVersion: AppVersion.shown,
                                                                .version: ""])
}
