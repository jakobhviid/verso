// Settings on the Apple TV, at the sidebar's foot, laid out as tvOS's own Settings: the app's icon large on the left,
// with its name and version, and a list on the right, a row at a time under the remote's focus, each saying its value
// and opening a page of its own where it holds more than a switch.
// - Library: the Top Shelf's rows (TVTopShelf has what each holds, and its order), the Locked Folder in Collections,
//   off until turned on, which the iPhone opens each time (TVLockedFolder), and Manage Photos, off until the iPhone
//   allows it (TVManagePhotos).
// - Appearance: the app's icon, Day or Night, as the iPhone's App Icon page offers its designs (tvOS keeps one icon in
//   light and dark alike, so the person chooses), once the app carries its Night icon.
// - Language: Verso's own, once it is in more than one (TVLanguagePage), as tvOS has no language for an app of its own.
// - Account: who is signed in, to which server, what this Apple TV may do, and Sign Out.
// - About Verso: the version, the credit, the non-affiliation notice every platform's About carries, and the AI line.

import SwiftUI
import UIKit

struct TVSettings: View {
    @Environment(TVModel.self) private var tv
    @State private var icon = TVAppIcon.current
    @State private var confirmingSignOut = false
    @State private var user: User?
    /// The Top Shelf's rows turned on, read again as Settings comes back from their page.
    @State private var shelf = ""
    @AppStorage(TVLockedFolderSetting.key) private var showsLockedFolder = false

    var body: some View {
        HStack(alignment: .top, spacing: 80) {
            VStack(spacing: 20) {
                Image(icon.preview)
                    .resizable()
                    .aspectRatio(5 / 3, contentMode: .fit)
                    .frame(width: 520)
                    .clipShape(.rect(cornerRadius: 32, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                Text(verbatim: "Verso").font(.title2.bold())
                Text(Self.version).font(.callout).foregroundStyle(.secondary)
            }
            .frame(width: 620)
            .padding(.top, 140)
            Form {
                Section {
                    NavigationLink { TVTopShelfSettings() } label: { LabeledContent(tr("Top Shelf", comment: "The Apple TV's Top Shelf: the row of pictures above Verso when it is in the top row of the Home Screen, as a settings row and a page's title."), value: shelf) }
                    Toggle(tr("Show Locked Folder in Collections", comment: "A switch in the Apple TV's Settings that puts the Locked Folder in the sidebar's Collections."),
                           isOn: $showsLockedFolder)
                    NavigationLink { TVManagePhotos() } label: {
                        LabeledContent(tr("Manage Photos", comment: "The Apple TV's setting that lets a photo's menu favorite, archive, move or delete it, as a settings row and a page's title."),
                                       value: tv.changes == nil
                                           ? tr("Off", comment: "A setting's value when it is turned off, shown beside its name.")
                                           : tr("On", comment: "A setting's value when it is turned on, shown beside its name."))
                    }
                } header: {
                    Text(tr("Library", comment: "The Apple TV's settings group for what the library shows: the Top Shelf, the Locked Folder and Manage Photos."))
                } footer: {
                    Text(tr("The Locked Folder opens only from your iPhone, with Face ID or your PIN, each time. Manage Photos lets a press and hold on a photo favorite, archive, delete or lock it, once your iPhone allows it.",
                            comment: "The footer of the Apple TV's Library settings group. Keep Face ID's name; Manage Photos is the setting above."))
                }
                if TVAppIcon.offered {
                    Section(tr("Appearance", comment: "The Apple TV's settings group for how the app looks.")) {
                        NavigationLink { TVAppIconPage(icon: $icon) } label: { LabeledContent(tr("App Icon", comment: "The setting that chooses the app's icon on the Home Screen, as a settings row and a page's title."), value: icon.title) }
                    }
                }
                if TVLanguage.offered {
                    Section {
                        NavigationLink { TVLanguagePage() } label: {
                            LabeledContent(TVLanguage.title, value: TVLanguage.chosenName)
                        }
                    }
                }
                Section {
                    if let user {
                        LabeledContent(tr("Name", comment: "A row of the Account settings group: the signed-in person's name in Immich, shown beside it."),
                                       value: user.name)
                        LabeledContent(tr("Email", comment: "A row of the Account settings group: the signed-in person's email address, shown beside it."),
                                       value: user.email)
                    }
                    LabeledContent(tr("Server", comment: "A row of the Account settings group: the Immich server's host name, shown beside it."),
                                   value: tv.client?.serverURL.host() ?? "")
                    LabeledContent(tr("This Apple TV", comment: "A row of the Account settings group: what this Apple TV may do with the photos, shown beside it."),
                                   value: tv.changes == nil
                                       ? tr("Can view", comment: "What this Apple TV may do, beside This Apple TV in Settings: look at the photos only.")
                                       : tr("Can view and change", comment: "What this Apple TV may do, beside This Apple TV in Settings: look at the photos and change them (Manage Photos)."))
                    // White as the rows around it, as in tvOS's own Settings; the question it asks is the destructive one.
                    Button(tr("Sign Out", comment: "A button or menu item that signs out of the Immich server on this device.")) { confirmingSignOut = true }
                } header: {
                    Text(tr("Account", comment: "The Apple TV's settings group for the signed-in Immich account."))
                } footer: {
                    if tv.isDemo {
                        Text(tr("Immich's public demo, shared by everyone who tries Immich. To see your own library, sign out, then set up Verso with your iPhone.",
                                comment: "The footer of the Apple TV's Account settings group when signed in to Immich's demo. Keep Verso's name."))
                    } else {
                        Text(tr("Set up from your iPhone with a key of its own. It stays in Immich until you forget this Apple TV on your iPhone (Account, Apple TV), or delete it in Immich.",
                                comment: "The footer of the Apple TV's Account settings group. A key is the Immich API key the iPhone made; Account and Apple TV name the iPhone app's pages."))
                    }
                }
                Section {
                    NavigationLink(tr("About Verso", comment: "A settings row and a page's title: the app's version, credits and notices. Keep Verso's name.")) { TVAboutPage() }
                }
            }
            // A row grows under the focus, past the list's edge: drawn whole, not cut off there.
            .scrollClipDisabled()
            // tvOS draws a switch's and a link's title in the accent, the system blue the TV's asset catalog sets; the
            // rows are in the text's own colour, as in tvOS's own Settings.
            .tint(.primary)
        }
        .task { user = try? await tv.client?.currentUser() }
        .onAppear { shelf = TVTopShelf.summary }
        .confirmationDialog(tr("Sign out of this Apple TV?", comment: "The question asked in the Apple TV's Settings before it signs out."),
                            isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button(tr("Sign Out", comment: "A button or menu item that signs out of the Immich server on this device."), role: .destructive) { tv.signOut() }
        } message: {
            Text(tr("Set it up with your iPhone again to come back.", comment: "The message under the question before the Apple TV signs out."))
        }
    }

    /// The release line's version and the build, as the iPhone's About says it.
    static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "0.0.0"
        guard let build = info["CFBundleVersion"] as? String, build != version else { return version }
        return "\(version) (\(build))"
    }

    /// The non-affiliation notice the app's Info.plist carries, which SPEC.md words.
    static var notice: String {
        Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String
            ?? tr("Verso is an independent, unofficial project. It is not affiliated with, endorsed by, or sponsored by the Immich project or FUTO.",
                  comment: "The non-affiliation notice in About Verso. Keep the names Verso, Immich and FUTO.")
    }
}

/// The Top Shelf's rows, a switch each, with what decides their order.
private struct TVTopShelfSettings: View {
    @Environment(TVModel.self) private var tv

    var body: some View {
        Form {
            Section {
                ForEach(TVShelfData.Row.allCases, id: \.self) { row in
                    TVTopShelfRowSwitch(row: row) { Task { await tv.refreshTopShelf() } }
                }
            } footer: {
                Text(tr("Above Verso when it is in the top row of the Home Screen, in this order. Albums come with the newest photos first, as Albums shows them; people as People does.",
                        comment: "The footer under the Top Shelf's row switches in the Apple TV's Settings. Albums and People name the app's pages."))
            }
        }
        .scrollClipDisabled()
        // Its switches' titles in the text's colour, as on the Settings page.
        .tint(.primary)
        .frame(maxWidth: 1200)
        .navigationTitle(tr("Top Shelf", comment: "The Apple TV's Top Shelf: the row of pictures above Verso when it is in the top row of the Home Screen, as a settings row and a page's title."))
    }
}

/// The app's icon, Day or Night, as cards with a tick under the one on the Home Screen.
private struct TVAppIconPage: View {
    @Binding var icon: TVAppIcon

    var body: some View {
        HStack(spacing: TVMetrics.cardSpacing) {
            ForEach(TVAppIcon.allCases) { choice in
                Button { choose(choice) } label: {
                    TVAppIconChoice(icon: choice, chosen: choice == icon)
                }
                .buttonStyle(TVLiftStyle(cornerRadius: TVMetrics.cardRadius))
                .tvLifts()
            }
        }
        .navigationTitle(tr("App Icon", comment: "The setting that chooses the app's icon on the Home Screen, as a settings row and a page's title."))
    }

    private func choose(_ choice: TVAppIcon) {
        guard choice != icon, UIApplication.shared.supportsAlternateIcons else { return }
        UIApplication.shared.setAlternateIconName(choice.alternateName) { error in
            if error == nil { Task { @MainActor in icon = choice } }
        }
    }
}

/// Who made Verso, from what, the notice every platform's About carries, and the AI line.
private struct TVAboutPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(verbatim: "Verso \(TVSettings.version)").font(.title3.bold())
            Text(tr("By Jakob Hviid, under the MIT license. Built from Immich Gallery for the Mac, by Alessandro Craciun, with contributions by Jakob Hviid.",
                    comment: "The credit in About Verso. Keep the names of the people and of Immich Gallery as they are."))
            Text(TVSettings.notice).foregroundStyle(.secondary)
            Text(tr("Parts of this project were written with the assistance of AI coding agents. All changes are reviewed by the maintainer.",
                    comment: "The disclosure of AI use in About Verso."))
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .frame(maxWidth: 1200, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(tr("About Verso", comment: "A settings row and a page's title: the app's version, credits and notices. Keep Verso's name."))
    }
}

/// A Top Shelf row's switch, kept in the app's settings (TVShelfData.Row.settingKey); the shelf is written again as it
/// changes.
private struct TVTopShelfRowSwitch: View {
    let row: TVShelfData.Row
    let changed: () -> Void
    @AppStorage private var shown: Bool

    init(row: TVShelfData.Row, changed: @escaping () -> Void) {
        self.row = row
        self.changed = changed
        _shown = AppStorage(wrappedValue: row.shownByDefault, row.settingKey)
    }

    var body: some View {
        Toggle(row.title, isOn: $shown)
            .onChange(of: shown) { changed() }
    }
}

/// The TV's two icons (ios/TV/make-tv-icons.py): Day, the app's own, and Night, its alternate.
enum TVAppIcon: String, CaseIterable, Identifiable {
    case day, night

    var id: Self { self }

    /// Whether the app carries its Night icon as an alternate (Info.plist's CFBundleAlternateIcons, which the asset
    /// catalog writes for the project's alternate icons).
    static var offered: Bool {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        return (icons?["CFBundleAlternateIcons"] as? [String: Any])?["AppIconNight"] != nil
    }

    @MainActor static var current: TVAppIcon { UIApplication.shared.alternateIconName == nil ? .day : .night }

    /// The alternate icon's name, as the asset catalog has it; nil for the app's own.
    var alternateName: String? { self == .day ? nil : "AppIconNight" }

    var title: String {
        self == .day
            ? tr("Day", comment: "The name of the Apple TV's light app icon, among the icons to choose in Settings.")
            : tr("Night", comment: "The name of the Apple TV's dark app icon, among the icons to choose in Settings.")
    }

    /// Its picture, flat, as the Home Screen shows it.
    var preview: String { self == .day ? "TV Icon Day" : "TV Icon Night" }
}

/// An icon to choose: its picture, its name, and a tick under the one on the Home Screen.
private struct TVAppIconChoice: View {
    let icon: TVAppIcon
    let chosen: Bool

    var body: some View {
        VStack(spacing: 16) {
            Image(icon.preview)
                .resizable()
                .aspectRatio(5 / 3, contentMode: .fit)
                .frame(width: 400)
                .clipShape(.rect(cornerRadius: 24, style: .continuous))
            Label(icon.title, systemImage: chosen ? "checkmark.circle.fill" : "circle")
                .font(.headline)
                .foregroundStyle(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
        .padding(20)
    }
}

/// Verso's own language on the Apple TV (ARCHITECTURE.md, "Translations"): tvOS's Settings choose a language for the
/// whole device and none for an app, so Verso's Settings offer the languages it is in, each by its own name, and write
/// Apple's per-app setting (Translation.chosen), which the system reads as Verso starts.
enum TVLanguage {
    /// Shown when there is a choice, as on the Mac and Linux: a language besides English, or one already chosen, which
    /// System undoes. With English alone there is nothing to choose.
    static var offered: Bool { Translation.languages.count > 1 || Translation.chosen != nil }

    static var title: String {
        tr("Language", comment: "The setting that chooses the language Verso shows its texts in, as a settings row and a page's title.")
    }

    /// System, naming the language the Apple TV's own gives Verso, in its own name.
    static var system: String {
        tr("System ({language})", ["language": Translation.name(of: Translation.system)],
           comment: "The first choice of Verso's language on the Apple TV: the Apple TV's own language. {language} is that language, in its own name, as Dansk.")
    }

    /// The choice made, by the language's own name, or System.
    static var chosenName: String { Translation.chosen.map(Translation.name(of:)) ?? system }
}

/// The languages to choose from, System first, each by its own name, with a tick on the one chosen. A choice is kept
/// at once and taken the next time Verso opens: a tvOS app does not quit itself.
private struct TVLanguagePage: View {
    @State private var chosen = Translation.chosen

    var body: some View {
        Form {
            Section {
                row(nil, name: TVLanguage.system)
                ForEach(Translation.languages, id: \.self) { code in
                    row(code, name: Translation.name(of: code))
                }
            } footer: {
                Text(tr("Verso shows the language chosen the next time it opens.",
                        comment: "The footer of the Apple TV's Language page: a new choice takes effect when Verso is opened again."))
            }
        }
        .scrollClipDisabled()
        // The rows in the text's colour, as on the Settings page.
        .tint(.primary)
        .frame(maxWidth: 1200)
        .navigationTitle(TVLanguage.title)
    }

    private func row(_ code: String?, name: String) -> some View {
        Button {
            Translation.chosen = code
            chosen = code
        } label: {
            HStack {
                Text(name)
                Spacer()
                if chosen == code { Image(systemName: "checkmark") }
            }
        }
    }
}
