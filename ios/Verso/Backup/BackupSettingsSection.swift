// Backing up's row in the account's sheet (SPEC.md, "Backing the iPhone up"): how it stands ("Off", "Checking
// with Immich…", "Up to Date"), opening the Backup page, where everything about backing up happens: switching it on
// and off, Start, and its options.

import SwiftUI

struct BackupSettingsSection: View {
    let services: AccountServices

    private var center: BackupCenter { BackupCenter.shared }

    var body: some View {
        Section {
            NavigationLink {
                BackupPage(services: services)
            } label: {
                LabeledContent(tr("Backup", comment: "The Backup page's title: backing up this iPhone's or iPad's photos to Immich."), value: Self.state(center))
            }
            .accessibilityIdentifier("Backup Page")
        } footer: {
            Text(tr("Sends the photos and videos on this {device} to your Immich server, each once, and keeps them backed up.", ["device": DeviceWords.model], comment: "The line under the Backup row in the account's sheet. {device} is iPhone or iPad, the device Verso runs on."))
        }
    }

    private static func state(_ center: BackupCenter) -> String {
        guard center.settings.isOn else { return tr("Off", comment: "A setting's value when it is turned off, shown beside its name.") }
        if let line = BackupLibraryLine.line(center.snapshot) { return line }
        return center.snapshot.phase == .upToDate ? tr("Up to Date", comment: "The Backup row's value in the account's sheet when every photo is in Immich.") : tr("On", comment: "A setting's value when it is turned on, shown beside its name.")
    }
}
