// Backing up under the Library's title (SPEC.md, "Backing the iPhone up"), in the place an import's progress
// has (LibraryImportLine), which it gives way to while an import shows: while photos go, a small cloud and how many,
// as Photos says "Syncing 1 Item…" ("Backing Up 3 Items…"); otherwise the ring with "Checking with Immich" on the
// first run, what it waits for (Wi-Fi, a connection, Immich, free space: calm, as it goes on by itself), the photos that
// need a look, or why it stopped. A tap opens the Backup page (BackupCenter.showPage). It shows only while there is
// something to say: never while backing up is off or everything is in Immich.

import SwiftUI

struct BackupLibraryLine: View {
    let services: AccountServices

    /// Whether backing up has something to say under the Library's title.
    @MainActor static var isShown: Bool { line(BackupCenter.shared.snapshot) != nil }

    var body: some View {
        let snapshot = BackupCenter.shared.snapshot
        Button {
            BackupCenter.shared.showPage()
        } label: {
            HStack(spacing: 6) {
                if Self.isBackingUp(snapshot) {
                    Image(systemName: "icloud.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityHidden(true)
                } else {
                    ImportRing(progress: Self.ring(snapshot), size: 17)
                }
                Text(Self.line(snapshot) ?? "")
                    .lineLimit(1)
            }
            .font(.headline)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("Backup Line")
        .accessibilityHint(tr("Shows the backup", comment: "VoiceOver's hint for backing up's line under the Library's title, which opens the Backup page."))
    }

    /// What the line says, or nil when backing up has nothing to say.
    static func line(_ snapshot: BackupSnapshot) -> String? {
        let going = snapshot.going
        let needsLook = snapshot.tally.needsLook
        switch snapshot.phase {
        case .off, .signedOut, .publicDemo: return nil
        case .upToDate:
            guard needsLook > 0 else { return nil }
            return tr(one: "{count} Needs a Look", other: "{count} Need a Look", count: needsLook, comment: "Backing up's short line under the Library's title: how many photos could not be backed up and need the person to look at them on the Backup page.")
        case .noAccess: return tr("Backup Needs All Photos", comment: "Backing up's short line under the Library's title when Verso may not read every photo of the device.")
        case .reading: return tr("Reading Your Library…", comment: "Backing up's short line under the Library's title while it reads the device's photo library.")
        case .checking: return snapshot.immichOutOfReachSince != nil ? tr("Waiting for Immich", comment: "Backing up's short line under the Library's title, and its state in Settings, while the Immich server cannot be reached; it goes on by itself.") : tr("Checking with Immich…", comment: "Backing up's short line under the Library's title while it asks the server which photos it already has.")
        case .waitingForStart: return tr("Ready to Back Up", comment: "Backing up's short line under the Library's title once the first check is done and it waits for Start on the Backup page.")
        case .backingUp:
            if let waiting = waiting(snapshot) { return waiting }
            if BackupStatus.retry(snapshot) != nil { return tr("Waiting to Try Again", comment: "Backing up's short line under the Library's title while it waits before trying failed uploads again.") }
            guard going > 0 else {
                let toCheck = snapshot.tally.total - snapshot.tally.checked
                return toCheck > 0 ? tr("Checking with Immich…", comment: "Backing up's short line under the Library's title while it asks the server which photos it already has.") : nil
            }
            return BackupOnItsWay.line(going: going)
        case .stopped(.unauthorized): return tr("Backup Needs Sign-In", comment: "Backing up's short line under the Library's title when the server no longer takes the sign-in.")
        case .stopped(.notAllowed): return tr("Backup Not Allowed", comment: "Backing up's short line under the Library's title when the account's key may not upload.")
        case .stopped(.unreachable): return tr("Waiting for Immich", comment: "Backing up's short line under the Library's title, and its state in Settings, while the Immich server cannot be reached; it goes on by itself.")
        case .stopped(.full): return tr("Immich Is Full", comment: "Backing up's short line under the Library's title when the server or the account has no room left.")
        case .stopped(.mostGone): return tr("Backup Stopped", comment: "Backing up's short line under the Library's title when it stopped by itself to keep the photos safe; the Backup page says why.")
        }
    }

    /// What backing up waits for, in the line's own short words (BackupStatus has the page's).
    private static func waiting(_ snapshot: BackupSnapshot) -> String? {
        guard BackupStatus.waiting(snapshot) != nil else { return nil }
        if snapshot.needsSpace != nil { return tr("Needs Free Space", comment: "Backing up's short line under the Library's title while the device has too little free space to prepare uploads.") }
        if !snapshot.connected { return tr("Waiting for a Connection", comment: "Backing up's short line under the Library's title while the device is offline.") }
        if snapshot.constrained { return tr("Paused for Low Data Mode", comment: "Backing up's short line under the Library's title while the system's Low Data Mode is on. Low Data Mode is the name of the system's setting.") }
        if snapshot.onCellular { return tr("Waiting for Wi-Fi", comment: "Backing up's short line under the Library's title while it waits for Wi-Fi, as it uses no cellular data.") }
        return tr("Waiting for Immich", comment: "Backing up's short line under the Library's title, and its state in Settings, while the Immich server cannot be reached; it goes on by itself.")
    }

    /// Photos are going, which the cloud says beside their count, as Photos' line has it.
    private static func isBackingUp(_ snapshot: BackupSnapshot) -> Bool {
        guard case .backingUp = snapshot.phase, snapshot.going > 0 else { return false }
        return waiting(snapshot) == nil
    }

    /// The import's ring, filling as the library is backed up, or with a warning when it stopped.
    private static func ring(_ snapshot: BackupSnapshot) -> ImportProgress {
        var progress = ImportProgress(backupPhase: .working)
        let tally = snapshot.tally
        switch snapshot.phase {
        case .stopped(.unreachable):
            progress.progress = tally.total == 0 ? nil : Double(tally.alreadyInImmich) / Double(tally.total)
        case .stopped, .noAccess:
            progress.phase = .attention
        case .reading:
            progress.phase = .looking
        case .checking, .waitingForStart:
            progress.progress = tally.total == 0 ? nil : Double(tally.checked) / Double(tally.total)
        default:
            progress.progress = tally.total == 0 ? nil : Double(tally.alreadyInImmich) / Double(tally.total)
        }
        return progress
    }
}

extension ImportProgress {
    /// The ring's state for backing up, which has no import behind it.
    init(backupPhase: Phase, progress: Double? = nil) {
        phase = backupPhase
        title = ""
        detail = nil
        self.progress = progress
    }
}

/// Backing up's word after the Library's number of items at its newest end, while nothing more urgent is said: "· Backed
/// Up", or "· 2.3 GB to Free" in the tint once Free Up Space has a period and photos to free. A tap opens the Backup
/// page, or the review where there is something to free.
struct BackupCountAccessory: View {
    @MainActor static var isShown: Bool {
        let center = BackupCenter.shared
        return center.settings.isOn && center.snapshot.phase == .upToDate
    }

    var body: some View {
        let center = BackupCenter.shared
        let toFree = Self.toFree(center.snapshot)
        Button {
            if toFree { center.showFreeUp() } else { center.showPage() }
        } label: {
            Text(Self.words(center.snapshot))
                .font(.headline)
                .foregroundStyle(toFree ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("Backup Count Line")
        .accessibilityHint(toFree ? tr("Reviews what can go", comment: "VoiceOver's hint for the backup words after the Library's count when photos can be freed: it opens Free Up Space's review.") : tr("Shows the backup", comment: "VoiceOver's hint for backing up's line under the Library's title, which opens the Backup page."))
    }

    /// Something is ready to free: the words are a link, in the tint, to the review.
    private static func toFree(_ snapshot: BackupSnapshot) -> Bool {
        (snapshot.freeable?.count ?? 0) > 0
    }

    static func words(_ snapshot: BackupSnapshot) -> String {
        if let freeable = snapshot.freeable, freeable.count > 0 {
            return tr(" · {size} to Free", ["size": freeable.bytes.formatted(.byteCount(style: .file))], comment: "Backing up's words after the Library's count of photos, as ' · 2.3 GB to Free': the space Free Up Space can give back on the device. Keep the leading space and dot. {size} is a size, as 2.3 GB.")
        }
        return tr(" · Backed Up", comment: "Backing up's words after the Library's count of photos when everything is in Immich, as '3,204 Photos · Backed Up'. Keep the leading space and dot.")
    }
}
