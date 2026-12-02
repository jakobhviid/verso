// What backing up waits for, in the person's words, the same on the Backup page, the Library's line and the Live
// Activity (ARCHITECTURE.md, "Backing the iPhone up", on errors): a state Verso goes on from by itself, said calmly in
// grey, never as an error. Only what the person must put right is a stop (BackupStop) or Needs a Look.

import Foundation

enum BackupStatus {
    /// What backing up waits for now, or nil when it waits for nothing.
    static func waiting(_ snapshot: BackupSnapshot, settings: BackupSettings = .current) -> String? {
        if let needed = snapshot.needsSpace {
            return tr("Needs {size} free on this {device}",
                      ["size": needed.formatted(.byteCount(style: .file)), "device": DeviceWords.model],
                      comment: "What backing up waits for, on the Backup page, the Library and the Live Activity. {size} is the space needed, as 1.2 GB; {device} is iPhone or iPad.")
        }
        if !snapshot.connected {
            return tr("Waiting for a connection",
                      comment: "What backing up waits for when the device has no network, on the Backup page, the Library and the Live Activity.")
        }
        let going = snapshot.going > 0
        if going && snapshot.constrained {
            return tr("Paused for Low Data Mode",
                      comment: "What backing up waits for while the system's Low Data Mode is on, on the Backup page, the Library and the Live Activity. Use the system's name for Low Data Mode.")
        }
        if going && snapshot.onCellular && !(settings.cellularPhotos && settings.cellularVideos) {
            return tr("Waiting for Wi-Fi",
                      comment: "What backing up waits for while the device is on mobile data and the settings keep uploads to Wi-Fi, on the Backup page, the Library and the Live Activity.")
        }
        if case .stopped(.unreachable) = snapshot.phase {
            if let until = snapshot.pausedUntil {
                return tr("Waiting for Immich, trying again at {time}",
                          ["time": until.formatted(date: .omitted, time: .shortened)],
                          comment: "What backing up waits for when the Immich server cannot be reached, on the Backup page, the Library and the Live Activity. {time} is a time of day, as 14:32.")
            }
            return waitingForImmich
        }
        if snapshot.immichOutOfReachSince != nil { return waitingForImmich }
        return nil
    }

    private static var waitingForImmich: String {
        tr("Waiting for Immich",
           comment: "What backing up waits for when the Immich server cannot be reached, on the Backup page, the Library and the Live Activity.")
    }

    /// What waits to be tried again, and when, while no pass runs: "1 waits, trying again at 11:35", "3 still to check,
    /// trying again at 14:32"; nil where nothing waits.
    static func retry(_ snapshot: BackupSnapshot) -> String? {
        guard let next = snapshot.nextRetry, snapshot.onTheirWay == 0 else { return nil }
        let time = next.formatted(date: .omitted, time: .shortened)
        let toCheck = snapshot.tally.total - snapshot.tally.checked
        if snapshot.going > 0 {
            return tr(one: "{count} waits, trying again at {time}", other: "{count} wait, trying again at {time}",
                      count: snapshot.going, ["time": time],
                      comment: "Backing up's status while photos that failed to upload wait to be tried again. {count} is how many photos and videos wait; {time} is a time of day, as 11:35.")
        }
        guard toCheck > 0 else { return nil }
        return tr(one: "{count} still to check, trying again at {time}", other: "{count} still to check, trying again at {time}",
                  count: toCheck, ["time": time],
                  comment: "Backing up's status while photos not yet checked with Immich wait to be tried again. {count} is how many photos and videos; {time} is a time of day, as 14:32.")
    }

    /// "3,523 items", "1 item".
    static func itemCount(_ count: Int) -> String {
        tr(one: "{count} item", other: "{count} items", count: count,
           comment: "A count of photos and videos, on the Backup page, the Library and the Live Activity, as 3,523 items.")
    }

    /// "3 need a look", "1 needs a look".
    static func needLook(_ count: Int) -> String {
        tr(one: "{count} needs a look", other: "{count} need a look", count: count,
           comment: "How many photos or videos could not be backed up and need the person to look at them, on the Backup page and the Live Activity.")
    }

    /// How much is left to go: "69 items · 403 MB".
    static func toGo(_ count: Int, bytes: Int64) -> String {
        let items = itemCount(count)
        return bytes > 0 ? "\(items) · \(bytes.formatted(.byteCount(style: .file)))" : items
    }
}
