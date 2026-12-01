// Verso Settings on iOS, a page of the account's sheet: what Verso itself does on this device, apart from the account,
// as the Mac's Settings have General and Appearance beside the account's tabs and Linux's Preferences their pages. Its
// groups have the same names on every platform: Photos, Albums and Storage, then Verso Drive and the app icon.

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
                Toggle("Show Tags on Photos", isOn: $showsTags)
                Toggle("Look Up Place Names with Apple Maps", isOn: $looksUpPlaceNames)
            } header: {
                Text("Photos")
            } footer: {
                Text("Place names come from Apple Maps, which is sent the photo's location; off, from your Immich server alone.")
            }
            Section {
                Toggle("Smart Albums", isOn: $smartAlbumsOn)
            } header: {
                Text("Albums")
            } footer: {
                Text("Searches saved as albums, kept in your iCloud, not on your Immich server.")
            }
            Section {
                LabeledContent("Image Cache", value: cacheSize.formatted(.byteCount(style: .file)))
                Button("Clear Image Cache", action: clearCache)
                    .disabled(cacheSize == 0)
            } header: {
                Text("Storage")
            } footer: {
                Text("Thumbnails and photos kept to show them again quickly.")
            }
            Section {
                // Verso Drive belongs to this device: its location is in this device's Files app, and its switch and
                // settings are kept here, not on the server.
                NavigationLink {
                    AccountDrivePage(services: services)
                } label: {
                    LabeledContent("Verso Drive",
                                   value: VersoDrive.shared.isOn ? String(localized: "On") : String(localized: "Off"))
                }
            }
            Section("Appearance") {
                // The Home Screen's icon is this device's too (AccountAppIconPage).
                AccountAppIconRow()
            }
            Section {
                Button("Welcome to Verso…") {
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
        .navigationTitle("Verso Settings")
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
