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
                Label("Backing up is on", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.tint)
            } else {
                Button(action: setUp) {
                    Text("Set Up Backup")
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                Text("Or later, from the card in your Library, or from your account.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }
}
