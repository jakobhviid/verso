import SwiftUI

/// Settings, General: Verso's own settings on this Mac, a few to a box, and in a release how it updates. Its looks are
/// under Appearance.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var cacheSize: Int64 = 0
    @AppStorage(WheelScroll.multiplierKey) private var wheelMultiplier = WheelScroll.defaultMultiplier
    @AppStorage(HDRPhotos.enabledKey) private var showHDR = true
    @AppStorage(GridSpaceKey.opensPhotoKey) private var spaceOpensPhoto = true
    @AppStorage(TaggedPhotos.shownKey) private var showsTags = false
    @AppStorage(SmartAlbums.enabledKey) private var smartAlbumsOn = false
    /// Get Beta Versions: nil until the feed has been read once (`UpdateChannel`).
    @AppStorage(UpdateChannel.key) private var getBetaVersions: Bool?

    var body: some View {
        Form {
            LanguagePreference()
            Section(tr("Photos", context: "settings", comment: "In Settings, General: the heading of the box of settings for how photos show and open.")) {
                Toggle(isOn: $showsTags) {
                    Text(tr("Show Tags on Photos", comment: "A switch in Settings, General: show a tag mark on each photo in the grid that has tags."))
                    Text(tr("A tag at the foot of each photo that has one or more tags, after a favorite's heart.", comment: "The line under Show Tags on Photos in Settings, General."))
                }
                Toggle(isOn: $showHDR) {
                    Text(tr("Show Photos in High Dynamic Range", comment: "A switch in Settings, General: show HDR photos at full brightness on a display that can."))
                    Text(tr("Full brightness on an HDR display. The viewer downloads the original of each photo you open.", comment: "The line under Show Photos in High Dynamic Range in Settings, General."))
                }
                Toggle(isOn: $spaceOpensPhoto) {
                    Text(tr("Space Opens the Photo", comment: "A switch in Settings, General: whether the Space bar opens the selected photo in Verso's viewer."))
                    Text(tr("As in Photos. Turned off, Space shows Quick Look, as in Finder; ⌘Y shows it either way.", comment: "The line under Space Opens the Photo in Settings, General. Photos is Apple's Photos app; Quick Look and Finder are the Mac's."))
                }
                Slider(value: $wheelMultiplier, in: 1...8, step: 0.5) {
                    Text(tr("Mouse Wheel Speed", comment: "A slider in Settings, General: how far one notch of a mouse wheel scrolls the photo grid."))
                    Text(tr("How far a notch scrolls the grid. Trackpads are not affected.", comment: "The line under Mouse Wheel Speed in Settings, General."))
                } minimumValueLabel: {
                    Image(systemName: "tortoise")
                } maximumValueLabel: {
                    Image(systemName: "hare")
                }
            }
            Section(tr("Albums", context: "settings", comment: "In Settings, General: the heading of the box of settings for albums.")) {
                Toggle(isOn: $smartAlbumsOn) {
                    Text(tr("Smart Albums", comment: "Verso's name for saved searches shown among the albums; here a switch in Settings that turns them on."))
                    Text(tr("Searches kept under a name among the albums. They are kept in your iCloud, not on your Immich server, so Immich's own apps don't show them.", comment: "The line under the Smart Albums switch in Settings, General."))
                }
            }
            MacNotificationPreference()
            if let session = app.services {
                Section(tr("Storage", comment: "In Settings, General: the heading of the box about what Verso keeps on this Mac.")) {
                    LabeledContent {
                        Button(tr("Clear Cache", comment: "A button in Settings, General, Storage: deletes the photos Verso keeps on this Mac to show them faster.")) {
                            session.pipeline.removeAll()
                            session.metadata.imageRevision += 1
                            session.invalidateGrids()
                            cacheSize = 0
                        }
                    } label: {
                        Text(tr("Image Cache", comment: "In Settings, General, Storage: the label of the space taken by the photos Verso keeps on this Mac to show them faster; the size shows under it."))
                        Text(cacheSize.formatted(.byteCount(style: .file)))
                    }
                }
            }
            // Sparkle's channel (Updates): the releases, and the betas before each where it is on. Its default waits for
            // the feed, read as the tab opens where it has not been yet.
            if Updates.enabled {
                Section(tr("Updates", comment: "In Settings, General: the heading of the box about how Verso updates itself.")) {
                    Toggle(isOn: Binding(get: { getBetaVersions ?? false }, set: { getBetaVersions = $0 })) {
                        Text(tr("Get Beta Versions", comment: "A switch in Settings, General, Updates: whether Verso updates to betas too, as macOS apps name it."))
                        Text(tr("Betas come before each release, to try what is coming. Turned off, the next release replaces a beta.", comment: "The line under Get Beta Versions in Settings, General."))
                    }
                    .disabled(getBetaVersions == nil)
                }
                .onAppear { Updates.readFeedForDefault() }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity)
        .onAppear {
            cacheSize = Int64(app.services?.client.session.configuration.urlCache?.currentDiskUsage ?? 0)
        }
    }
}

/// Settings, Appearance: how Verso looks on this Mac, its app icon and its menu bar icon.
struct AppearanceSettingsView: View {
    @AppStorage(VersoMenuBar.colourKey) private var menuBarIconInColour = false
    @AppStorage(VersoMenuBar.shownKey) private var menuBarIconShown = true

    var body: some View {
        Form {
            AppIconChoiceSection()
            Section(tr("Menu Bar Icon", comment: "In Settings, Appearance: the heading of the box about Verso's icon in the Mac's menu bar.")) {
                Toggle(isOn: $menuBarIconShown) {
                    Text(tr("Show the Menu Bar Icon", comment: "A switch in Settings, Appearance: whether Verso's icon shows in the Mac's menu bar while Verso Drive is on."))
                    Text(tr("While Verso Drive is on. Hidden, ⌘Q quits Verso as other apps quit, and Verso Drive's status and switch are in Settings, Verso Drive.", comment: "The line under Show the Menu Bar Icon in Settings, Appearance. ⌘Q is the keyboard shortcut Command-Q."))
                }
                Toggle(isOn: $menuBarIconInColour) {
                    Text(tr("Show the Menu Bar Icon in Color", comment: "A switch in Settings, Appearance: draw Verso's menu bar icon in its colors rather than in one."))
                    Text(tr("The lens in its five colors, gray while the server cannot be reached or you are signed out.", comment: "The line under Show the Menu Bar Icon in Color in Settings, Appearance. The lens is Verso's icon, a camera lens in five colors."))
                }
                .disabled(!menuBarIconShown)
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity)
    }
}
