// Verso Settings on iOS, a page of the account's sheet: what Verso itself does on this device, apart from the account,
// as the Mac's Settings have General and Appearance beside the account's tabs and Linux's Preferences their pages. Its
// groups have the same names on every platform: Photos, Albums and Storage, then Verso Drive and the app icon, then
// Language once Verso is in more than one.

import SwiftUI
import UIKit

struct AccountVersoSettingsPage: View {
    let services: AccountServices
    @State private var cacheSize: Int64 = 0
    /// The viewer's place names from Apple's maps (ViewerPlaceNames), a choice of this device's alone.
    @AppStorage(ViewerPlaceNames.appleMapsKey) private var looksUpPlaceNames = false
    @AppStorage(TaggedPhotos.shownKey) private var showsTags = false
    @AppStorage(SmartAlbums.enabledKey) private var smartAlbumsOn = false
    /// Welcome to Verso…: every page again, over the account's sheet.
    @State private var welcome: WelcomeModel?

    var body: some View {
        Form {
            Section {
                Toggle(tr("Show Tags on Photos", comment: "A switch in Verso Settings, Photos: shows the tags Immich has on a photo with its details."),
                       isOn: $showsTags)
                Toggle(tr("Look Up Place Names with Apple Maps", comment: "A switch in Verso Settings, Photos: asks Apple Maps for the names of the places photos were taken. Keep Apple Maps' name."),
                       isOn: $looksUpPlaceNames)
            } header: {
                Text(tr("Photos", context: "page", comment: "Photos the page: the library's photos and videos by date, as a tab, title or settings group."))
            } footer: {
                Text(tr("Place names come from Apple Maps, which is sent the photo's location; off, from your Immich server alone.",
                         comment: "The footer under the Look Up Place Names with Apple Maps switch in Verso Settings."))
            }
            Section {
                Toggle(tr("Smart Albums", comment: "A switch in Verso Settings, Albums: turns on smart albums, searches saved as albums."), isOn: $smartAlbumsOn)
            } header: {
                Text(tr("Albums", context: "page", comment: "Albums the page or group: the library's albums, as a tab, title or settings group."))
            } footer: {
                Text(tr("Searches saved as albums, kept in your iCloud, not on your Immich server.",
                         comment: "The footer under the Smart Albums switch in Verso Settings: what smart albums are and where they are kept."))
            }
            Section {
                LabeledContent(tr("Image Cache", comment: "A row in Verso Settings, Storage, beside how much room the thumbnails and photos kept on the device take."),
                               value: cacheSize.formatted(.byteCount(style: .file)))
                Button(tr("Clear Image Cache", comment: "A button in Verso Settings, Storage, that deletes the thumbnails and photos kept on the device."),
                       action: clearCache)
                    .disabled(cacheSize == 0)
            } header: {
                Text(tr("Storage", comment: "A group's title in Verso Settings, over the image cache's size and the button that clears it."))
            } footer: {
                Text(tr("Thumbnails and photos kept to show them again quickly.", comment: "The footer of Verso Settings' Storage group: what the image cache is."))
            }
            Section {
                // Verso Drive belongs to this device: its location is in this device's Files app, and its switch and
                // settings are kept here, not on the server.
                NavigationLink {
                    AccountDrivePage(services: services)
                } label: {
                    LabeledContent(tr("Verso Drive", comment: "Verso Drive's name, as a row, switch or page title: the library as folders in the Files app. Keep the name."),
                                   value: VersoDrive.shared.isOn
                                       ? tr("On", comment: "A setting's value when it is turned on, shown beside its name.")
                                       : tr("Off", comment: "A setting's value when it is turned off, shown beside its name."))
                }
            }
            Section(tr("Appearance", comment: "A group's title in Verso Settings, over the choice of the app's icon.")) {
                // The Home Screen's icon is this device's too (AccountAppIconPage).
                AccountAppIconRow()
            }
            if AccountLanguageRow.offered {
                Section {
                    AccountLanguageRow()
                } footer: {
                    Text(tr("Verso can show another language than the {device}. Its page in Settings has the choice.",
                            ["device": DeviceWords.model],
                            comment: "The footer under Language in Verso Settings, whose row opens Verso's page in the system's Settings. {device} is iPhone or iPad."))
                }
            }
            Section {
                Button(tr("Welcome to Verso…", comment: "A button in Verso Settings that shows the welcome pages, met at the first sign-in, again.")) {
                    welcome = WelcomeModel(services: services,
                                           pages: WelcomeModel.all(backup: !BackupCenter.isPublicDemo(services.client.serverURL)),
                                           choiceNeeded: false)
                }
            }
        }
        .sheet(item: $welcome) { model in
            WelcomeView(model: model) { setUpBackup in
                model.finish()
                welcome = nil
                if setUpBackup { BackupCenter.shared.showPage() }
            }
        }
        .navigationTitle(tr("Verso Settings", comment: "The title of the page in the account's sheet with what Verso itself does on this device. Keep Verso's name."))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { cacheSize = currentCacheSize }
    }

    private var currentCacheSize: Int64 {
        Int64(services.client.session.configuration.urlCache?.currentDiskUsage ?? 0)
    }

    /// As the Mac's Clear Cache: the images go, and every grid reads its own again.
    private func clearCache() {
        services.pipeline.removeAll()
        services.client.session.configuration.urlCache?.removeAllCachedResponses()
        services.metadata.imageRevision += 1
        services.invalidateGrids()
        cacheSize = currentCacheSize
    }
}

/// Language: the language Verso shows, which opens Verso's page in the system's Settings, where iOS keeps an app's
/// language of its own (ARCHITECTURE.md, "Translations"), as Apple asks of an app rather than a list of its own.
struct AccountLanguageRow: View {
    /// Shown once Verso is in more than one language, as iOS's page offers a choice only then.
    static var offered: Bool { Translation.languages.count > 1 }

    var body: some View {
        Button {
            if let settings = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(settings) }
        } label: {
            LabeledContent(tr("Language", comment: "The setting that chooses the language Verso shows its texts in, as a settings row and a page's title."),
                           value: Translation.name(of: Translation.current))
        }
        .tint(.primary)
        .accessibilityHint(tr("Opens Verso's page in Settings", comment: "VoiceOver's hint for the Language row in Verso Settings, which opens the system's Settings."))
    }
}
