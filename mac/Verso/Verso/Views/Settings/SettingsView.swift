import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var cacheSize: Int64 = 0
    @AppStorage(WheelScroll.multiplierKey) private var wheelMultiplier = WheelScroll.defaultMultiplier
    @AppStorage(HDRPhotos.enabledKey) private var showHDR = true
    @AppStorage(VersoMenuBar.colourKey) private var menuBarIconInColour = false
    @AppStorage(GridSpaceKey.opensPhotoKey) private var spaceOpensPhoto = true
    @AppStorage(TaggedPhotos.shownKey) private var showsTags = false
    @AppStorage(SmartAlbums.enabledKey) private var smartAlbumsOn = false

    var body: some View {
        Form {
            if let session = app.services {
                Section {
                    Slider(value: $wheelMultiplier, in: 1...8, step: 0.5) {
                        Text("Mouse Wheel Speed")
                    } minimumValueLabel: {
                        Image(systemName: "tortoise")
                    } maximumValueLabel: {
                        Image(systemName: "hare")
                    }
                } footer: {
                    Text("How far each notch of a mouse wheel scrolls the photo grid. Trackpads are not affected.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Show Photos in High Dynamic Range", isOn: $showHDR)
                } footer: {
                    Text("On an HDR display, photos with HDR highlights are shown at their full brightness. To find them, the viewer downloads the original of each photo you open.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Space Opens the Photo", isOn: $spaceOpensPhoto)
                } footer: {
                    Text("Space opens the selected photo and closes it again, as in Photos. Turned off, Space shows it in Quick Look, as in Finder. ⌘Y shows Quick Look either way.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Show Tags on Photos", isOn: $showsTags)
                } footer: {
                    Text("A tag at the foot of each photo in the grids that has one or more tags, after a favorite's heart. Verso finds them with a search as a grid opens, and again as you refresh.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Smart Albums", isOn: $smartAlbumsOn)
                } footer: {
                    Text("Searches saved under a name, shown among the albums and filled again each time one opens. They are kept in your iCloud, on your Apple devices, not on your Immich server, so Immich's own apps don't show them.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                MacNotificationPreference()
                Section {
                    LabeledContent("Image Cache", value: cacheSize.formatted(.byteCount(style: .file)))
                    Button("Clear Cache") {
                        session.pipeline.removeAll()
                        session.metadata.imageRevision += 1
                        session.invalidateGrids()
                        cacheSize = 0
                    }
                }
            } else {
                Text("Not signed in.").foregroundStyle(.secondary)
            }
            AppIconChoiceSection()
            Section {
                Toggle("Show the Menu Bar Icon in Color", isOn: $menuBarIconInColour)
            } footer: {
                Text("The lens in its five colors, gray while the server cannot be reached or you are signed out.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity)
        .onAppear {
            cacheSize = Int64(app.services?.client.session.configuration.urlCache?.currentDiskUsage ?? 0)
        }
    }
}
