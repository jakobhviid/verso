// The Library's offer to back up (SPEC.md, "Backing the iPhone up"): a glass card above the tab bar, by the newest
// photos where the Library opens, while backing up is off on the account's own server. Set Up opens the Backup page,
// where it is switched on and started; Not Now hides the card on this device for good, and the account's sheet still
// leads to the page.

import SwiftUI

struct BackupInvitationCard: View {
    private var center: BackupCenter { BackupCenter.shared }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "icloud.and.arrow.up")
                .font(.title2)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Back Up This {device}", ["device": DeviceWords.model], comment: "The title of the card in the Library that invites to set up backing up. {device} is iPhone or iPad, the device Verso runs on."))
                    .font(.headline)
                Text(tr("Send your photos and videos to Immich. Nothing goes until you have seen what is already there.", comment: "The line under Back Up This iPhone on the card in the Library that invites to set up backing up."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button(tr("Not Now", comment: "A button on a card in the Library (backing up's invitation, Free Up Space) that puts the card aside.")) { center.dismissInvitation() }
                        .buttonStyle(.glass)
                    Button(tr("Set Up", context: "button", comment: "A button on the card in the Library that invites to set up backing up; it opens the Backup page.")) { center.showPage() }
                        .buttonStyle(.glassProminent)
                }
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .accessibilityIdentifier("Backup Invitation")
    }
}
