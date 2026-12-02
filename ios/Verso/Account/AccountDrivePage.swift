// Verso Drive on iOS, a page of the account's Verso Settings (AccountVersoSettingsPage.swift): the library as folders
// in the Files app, through the Mac's File Provider extension (ARCHITECTURE.md, "Verso Drive on the Mac"). The switch,
// off until the person switches it on; while on, the status, Show in Files, and the drive's settings from the core's
// settings table, as the Mac's Settings, Verso Drive (VersoDriveSettingsView.swift), without Open in Immich and Copy
// Immich Link, which Files does not offer. A new location waits, as on the Mac, until the person turns it on in Files,
// which asks as it is first opened there; the page says how meanwhile. iOS removes a location whole, so switching off
// while files wait in Upload asks first (VersoDrive.filesWaitingInUpload).

import SwiftUI
import UIKit
import VersoCore

struct AccountDrivePage: View {
    let services: AccountServices
    @State private var drive = VersoDrive.shared
    @State private var panes: SettingsPanes?
    /// The files in Upload that have not reached Immich, while switching off waits for the person's answer.
    @State private var waitingFiles = 0
    @State private var confirmingOff = false

    var body: some View {
        Form {
            Section {
                Toggle(tr("Verso Drive", comment: "Verso Drive's name, as a row, switch or page title: the library as folders in the Files app. Keep the name."),
                       isOn: Binding(get: { drive.isOn }, set: { on in switchTo(on) }))
                    .disabled(drive.busy)
            } footer: {
                Text(tr("Your library as folders in the Files app and in every app that opens files. Photos download only when you open them, and what you copy into Upload is added to your library.",
                         comment: "The footer under Verso Drive's switch: what the drive is. Upload is the name of the drive's folder for uploads, which stays in English."))
            }
            if drive.isOn {
                Section(tr("Status", comment: "A group's title on the Verso Drive page, over the server it is connected to and Immich's version.")) {
                    LabeledContent(tr("Server", comment: "A row on the Verso Drive page, beside whether the drive reaches the Immich server."), value: serverLine)
                    if let version = drive.status?.version { LabeledContent(String("Immich"), value: version) }
                    if drive.locationSwitchedOff {
                        // Files names the location after the app, and shows its contents only once turned on.
                        Label(tr("Turn it on in the Files app: under Browse, tap {location}, then Turn On.", ["location": locationName],
                                 comment: "On the Verso Drive page while the Files app has not turned the drive's location on. Browse and Turn On are the Files app's own words. {location} is the app's name, as Verso."),
                              systemImage: "exclamationmark.circle")
                            .foregroundStyle(.secondary)
                    } else {
                        Button(tr("Show in Files", comment: "A button on the Verso Drive page that opens the drive in the Files app.")) { Task { await drive.showInFiles() } }
                    }
                }
                if let panes {
                    Section(tr("Folders", comment: "A group's title on the Verso Drive page, over the switches for each of the drive's folders and their date folders.")) {
                        ForEach(panes.sections, id: \.name) { section in
                            row(section.shown, title: section.name)
                            if let dateFolders = section.dateFolders { row(dateFolders) }
                        }
                    }
                    Section(tr("Names and Uploads", comment: "A group's title on the Verso Drive page, over how album folders and files are named and what a folder copied into Upload becomes.")) {
                        row(panes.albumLayout)
                        row(panes.fileNaming)
                        row(panes.uploadFolders)
                    }
                }
            }
            if let error = drive.error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle(tr("Verso Drive", comment: "Verso Drive's name, as a row, switch or page title: the library as folders in the Files app. Keep the name."))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(tr("Turn Off Verso Drive?", comment: "The title of the question asked before switching Verso Drive off while files in its Upload folder have not reached Immich."),
                            isPresented: $confirmingOff, titleVisibility: .visible) {
            Button(tr("Turn Off", comment: "The button in the question before switching Verso Drive off that switches it off, losing the files waiting in Upload."),
                   role: .destructive) {
                Task { await drive.setOn(false) }
            }
        } message: {
            Text(AccountDrivePage.waitingMessage(waitingFiles))
        }
        .task {
            panes = try? DriveCore.panes()
            await drive.refreshState()
        }
        // Back from Files, where the location may have been turned on.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await drive.refreshState() }
        }
    }

    /// The location's name in Files: the app's.
    private var locationName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Verso"  // Untranslated: the app's name
    }

    /// What signing out or switching off costs while files wait in Upload; empty while none do.
    static func waitingMessage(_ files: Int) -> String {
        switch files {
        case 0: ""
        default:
            tr(one: "{count} file in Verso Drive's Upload folder has not reached Immich yet, and goes with the drive.",
               other: "{count} files in Verso Drive's Upload folder have not reached Immich yet, and go with the drive.",
               count: files,
               comment: "The message of the question asked before signing out or switching Verso Drive off while files wait in its Upload folder. {count} is how many. Upload is the folder's name, which stays in English.")
        }
    }

    private var serverLine: String {
        let host = services.client.serverURL.host() ?? ""
        guard let status = drive.status else { return host }
        return status.online
            ? tr("Connected to {server}", ["server": host],
                 comment: "Beside Server on the Verso Drive page, when the drive reaches the server. {server} is the server's host name, as photos.example.org.")
            : (status.problem ?? tr("{server} is not reachable", ["server": host],
                                     comment: "Beside Server on the Verso Drive page, when the drive cannot reach the server. {server} is the server's host name, as photos.example.org."))
    }

    /// Switching on goes at once; switching off asks first while files wait in Upload.
    private func switchTo(_ on: Bool) {
        Task {
            if !on {
                waitingFiles = await drive.filesWaitingInUpload()
                if waitingFiles > 0 {
                    confirmingOff = true
                    return
                }
            }
            await drive.setOn(on)
            panes = try? DriveCore.panes()
        }
    }

    /// One setting: a switch, or a menu of its choices.
    @ViewBuilder
    private func row(_ preference: Preference, title: String? = nil) -> some View {
        switch preference.kind {
        case .toggle:
            // The core's settings' descriptions and choices' labels are marked where it writes them (settings.rs); a
            // section's folder name (`title`) stays as the drive shows it.
            Toggle(title ?? tr(preference.title, comment: "A setting of Verso Drive, from the core's table."), isOn: Binding(get: { preference.value == "true" },
                                                           set: { on in change(preference, to: on ? "true" : "false") }))
        case .choice(let options):
            Picker(title ?? tr(preference.title, comment: "A setting of Verso Drive, from the core's table."), selection: Binding(get: { preference.value }, set: { change(preference, to: $0) })) {
                ForEach(options, id: \.value) { option in Text(tr(option.label, comment: "A choice of a setting of Verso Drive, from the core's table.")).tag(option.value) }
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
