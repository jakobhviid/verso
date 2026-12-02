// The Library's question, asked once on a device, of the end its newest photos are at (GridNewestEnd): a glass card
// above the tab bar where the Library opens, as backing up's offer is (BackupInvitationCard), and before it. At the
// bottom is how Apple's Photos has them, at the top how Immich's own apps do; each choice shows a little grid with its
// newest row in the accent colour. The choice is kept, and View Options changes it later. A device that never had the
// question (an install from before it was asked) is asked once too.

import SwiftUI

struct NewestEndCard: View {
    @AppStorage(GridNewestEnd.storageKey) private var newestEnd = GridNewestEnd.bottom
    @Environment(LibraryChrome.self) private var chrome

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Where Do Your Newest Photos Go?", comment: "The title of the card at the Library's newest end that asks whether the newest photos go at the bottom or the top."))
                .font(.headline)
            Text(tr("Choose where the Library starts. You can change it later in View Options.", comment: "The line under Where Do Your Newest Photos Go? on the card at the Library's newest end."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                choice(.bottom, title: tr("At the Bottom", comment: "A choice on the card that asks where the newest photos go: at the Library's bottom."),
                       detail: tr("As in Apple Photos", comment: "Under At the Bottom on the card that asks where the newest photos go: Apple's Photos app does so."))
                choice(.top, title: tr("At the Top", comment: "A choice on the card that asks where the newest photos go: at the Library's top."),
                       detail: tr("As in Immich", comment: "Under At the Top on the card that asks where the newest photos go: Immich's own apps do so."))
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .accessibilityIdentifier("Newest End Choice")
    }

    private func choice(_ end: GridNewestEnd, title: String, detail: String)
        -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { newestEnd = end }
            chrome.landLibrary()
        } label: {
            VStack(spacing: 8) {
                NewestEndGlyph(end: end)
                VStack(spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle(radius: 18))
    }
}

/// A little grid of photos, its newest row in the accent colour at the end the choice puts it.
private struct NewestEndGlyph: View {
    let end: GridNewestEnd

    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 2) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(newest(row) ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                            .frame(width: 12, height: 12)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func newest(_ row: Int) -> Bool { end == .bottom ? row == 2 : row == 0 }
}
