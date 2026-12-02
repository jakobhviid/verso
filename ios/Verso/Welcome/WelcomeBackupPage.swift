// The welcome's page for backing up on the iPhone and the iPad (WelcomeView): what it does, in the Library's card's
// words (BackupInvitationCard), and Set Up Backup, which opens the Backup page once the welcome has gone. Nothing moves
// here: the card and the account's sheet still lead to the same page.

import SwiftUI

struct WelcomeBackupPage: View {
    let setUp: () -> Void
    private var center: BackupCenter { BackupCenter.shared }

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "icloud.and.arrow.up")
                .font(.system(size: 54))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
                .padding(.vertical, 12)
            if center.settings.isOn {
                Label(tr("Backing up is on", comment: "On the welcome's backing up page, in place of Set Up Backup, when backing up is already on."), systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.tint)
            } else {
                Button(action: setUp) {
                    Text(tr("Set Up Backup", comment: "The button on the welcome's backing up page that opens the Backup page once the welcome has closed."))
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                Text(tr("Or later, from the card in your Library, or from your account.", comment: "The line under Set Up Backup on the welcome's backing up page: where else backing up is set up."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }
}
