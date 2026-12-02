import SwiftUI
import VersoCore

/// Settings ▸ Verso Drive: the switch, the drive's status, and its settings from the core's settings table, as Verso's
/// Preferences on Linux have them (ARCHITECTURE.md, "Verso on the Mac").
struct VersoDriveSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var drive = VersoDrive.shared
    @State private var panes: SettingsPanes?

    @AppStorage(VersoDrive.disconnectOnQuitKey) private var disconnectOnQuit = true

    var body: some View {
        Form {
            Section {
                Toggle(tr("Verso Drive", context: "switch", comment: "The switch in Settings, Verso Drive, that turns Verso Drive on: the library as a location in Finder. Verso Drive is a name; keep it as it is unless your language writes product names in another script."), isOn: Binding(get: { drive.isOn }, set: { on in Task { await drive.setOn(on) } }))
                    .disabled(app.services == nil || drive.busy)
                if drive.isOn {
                    Toggle(tr("Disconnect When Verso Quits", comment: "A switch in Settings, Verso Drive: take Verso Drive out of Finder when Verso quits."), isOn: $disconnectOnQuit)
                }
            } footer: {
                Text(tr("Your library as a location in Finder's sidebar, and in every app's Open and Save dialogs. Photos download only when you open them.", comment: "The line under the Verso Drive switch in Settings, Verso Drive."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if app.services == nil {
                Section { Text(tr("Sign in to use Verso Drive.", comment: "In Settings, Verso Drive, while Verso is signed out.")).foregroundStyle(.secondary) }
            } else if drive.isOn {
                Section(tr("Status", comment: "In Settings: the heading of the box that says the state of something, here Verso Drive's.")) {
                    LabeledContent(tr("Server", comment: "In Settings, Verso Drive, Status: the label of the row that says which server Verso Drive is connected to, and whether it answers."), value: serverLine)
                    if let version = drive.status?.version { LabeledContent(tr("Immich", context: "version", comment: "In Settings, Verso Drive, Status: the label of the row with the Immich server's version. Immich is a name."), value: version) }
                    if drive.locationSwitchedOff {
                        Label(tr("Switch it on with Enable at the top of its Finder window, or in System Settings ▸ General ▸ Login Items & Extensions ▸ File Providers.", comment: "In Settings, Verso Drive, while the Mac has Verso Drive's location switched off. Enable is the button Finder shows; use the names your language's macOS gives Enable and the System Settings path."),
                              systemImage: "exclamationmark.circle")
                            .foregroundStyle(.secondary)
                    }
                    Button(tr("Show in Finder", comment: "A button or menu item that opens a Finder window at the item, here Verso Drive.")) { Task { await drive.showInFinder() } }
                }
                if let panes {
                    Section(tr("Folders", comment: "In Settings, Verso Drive: the heading of the box of switches for which folders Verso Drive shows.")) {
                        ForEach(panes.sections, id: \.name) { section in
                            row(section.shown, title: tr(marked: section.name))
                            if let dateFolders = section.dateFolders { row(dateFolders) }
                        }
                    }
                    Section(tr("Names and Uploads", comment: "In Settings, Verso Drive: the heading of the box of settings for how files and albums are named and where uploads go.")) {
                        row(panes.albumLayout)
                        row(panes.fileNaming)
                        row(panes.uploadFolders)
                        row(panes.webLinks)
                    }
                }
            }
            if let error = drive.error {
                Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red).textSelection(.enabled) }
            }
        }
        .formStyle(.grouped)
        .task {
            panes = try? DriveCore.panes()
            await drive.refreshState()
        }
    }

    private var serverLine: String {
        let host = app.services?.client.serverURL.host() ?? ""
        guard let status = drive.status else { return host }
        return status.online ? tr("Connected to {server}", ["server": host], comment: "In Settings, Verso Drive, Status: Verso Drive reaches the server. {server} is the server's address, as photos.example.org.") : (status.problem ?? tr("{server} is not reachable", ["server": host], comment: "In Settings, Verso Drive, Status: Verso Drive cannot reach the server. {server} is the server's address, as photos.example.org."))
    }

    /// One setting: a switch, or a menu of its choices.
    @ViewBuilder
    private func row(_ preference: Preference, title: String? = nil) -> some View {
        switch preference.kind {
        case .toggle:
            Toggle(title ?? tr(marked: preference.title), isOn: Binding(get: { preference.value == "true" },
                                                           set: { on in change(preference, to: on ? "true" : "false") }))
        case .choice(let options):
            Picker(title ?? tr(marked: preference.title), selection: Binding(get: { preference.value }, set: { change(preference, to: $0) })) {
                ForEach(options, id: \.value) { option in Text(tr(marked: option.label)).tag(option.value) }
            }
        }
    }

    private func change(_ preference: Preference, to value: String) {
        Task {
            await drive.setPreference(preference.key, to: value)
            panes = try? DriveCore.panes()
        }
    }
}
