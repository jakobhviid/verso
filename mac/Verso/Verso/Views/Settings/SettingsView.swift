import SwiftUI

/// Settings, General: Verso's own settings on this Mac, a few to a box. Its looks are under Appearance.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var cacheSize: Int64 = 0
    @AppStorage(WheelScroll.multiplierKey) private var wheelMultiplier = WheelScroll.defaultMultiplier
    @AppStorage(HDRPhotos.enabledKey) private var showHDR = true
    @AppStorage(GridSpaceKey.opensPhotoKey) private var spaceOpensPhoto = true
    @AppStorage(TaggedPhotos.shownKey) private var showsTags = false
    @AppStorage(SmartAlbums.enabledKey) private var smartAlbumsOn = false

    var body: some View {
        Form {
            Section("Photos") {
                Toggle(isOn: $showsTags) {
                    Text("Show Tags on Photos")
                    Text("A tag at the foot of each photo that has one or more tags, after a favorite's heart.")
                }
                Toggle(isOn: $showHDR) {
                    Text("Show Photos in High Dynamic Range")
                    Text("Full brightness on an HDR display. The viewer downloads the original of each photo you open.")
                }
                Toggle(isOn: $spaceOpensPhoto) {
                    Text("Space Opens the Photo")
                    Text("As in Photos. Turned off, Space shows Quick Look, as in Finder; ⌘Y shows it either way.")
                }
                Slider(value: $wheelMultiplier, in: 1...8, step: 0.5) {
                    Text("Mouse Wheel Speed")
                    Text("How far a notch scrolls the grid. Trackpads are not affected.")
                } minimumValueLabel: {
                    Image(systemName: "tortoise")
                } maximumValueLabel: {
                    Image(systemName: "hare")
                }
            }
            Section("Albums") {
                Toggle(isOn: $smartAlbumsOn) {
                    Text("Smart Albums")
                    Text("Searches kept under a name among the albums. They are kept in your iCloud, not on your Immich server, so Immich's own apps don't show them.")
                }
            }
            MacNotificationPreference()
            if let session = app.services {
                Section("Storage") {
                    LabeledContent {
                        Button("Clear Cache") {
                            session.pipeline.removeAll()
                            session.metadata.imageRevision += 1
                            session.invalidateGrids()
                            cacheSize = 0
                        }
                    } label: {
                        Text("Image Cache")
                        Text(cacheSize.formatted(.byteCount(style: .file)))
                    }
                }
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

    var body: some View {
        Form {
            AppIconChoiceSection()
            Section("Menu Bar Icon") {
                Toggle(isOn: $menuBarIconInColour) {
                    Text("Show the Menu Bar Icon in Color")
                    Text("The lens in its five colors, gray while the server cannot be reached or you are signed out.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity)
    }
}
