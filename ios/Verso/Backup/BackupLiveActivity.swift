// Backing up's own Live Activity (ARCHITECTURE.md, "Backing the iPhone up"), drawn by the widget extension
// (ios/Widgets), for what backing up does on its own: the first run's check, and a run of at least `smallestRun` items.
// iOS lets an app start one only while it is open, so it starts while Verso is in front and is kept up to date from
// the background; a run iOS starts overnight with Verso closed cannot put one up. It stays away while a run the person
// started shows with the system's own progress (BackupScheduler), so there are never two, and takes over once that
// one is gone, as after Verso was ended mid-check. It ends with how the run ended, left on the Lock Screen a while.

import ActivityKit
import Foundation

@MainActor
enum BackupLiveActivity {
    /// The fewest items on their way worth an activity: fewer go in seconds, and their tiles' rings show them.
    static let smallestRun = 5

    private static var activity: Activity<BackupActivityAttributes>?
    private static var shown: BackupActivityAttributes.ContentState?
    /// The most items on their way since the activity started, so it can say how far the run has gone.
    private static var runTotal = 0

    /// Follows the snapshot: starts, updates or ends the activity.
    static func follow(_ snapshot: BackupSnapshot, foreground: Bool, systemShowsRun: Bool) {
        // One left from before Verso was ended goes on being kept.
        if activity == nil { activity = Activity<BackupActivityAttributes>.activities.first }
        if systemShowsRun {
            end(nil, after: nil)
            return
        }
        // The run's size counts from when an activity follows it.
        runTotal = activity != nil || (foreground && worthOne(snapshot)) ? max(runTotal, snapshot.going) : 0
        guard let state = state(snapshot) else {
            end(nil, after: nil)
            return
        }
        let finished = state.stage == .done || state.stage == .stopped
        if let activity {
            if finished {
                end(state, after: 15 * 60)
            } else if state != shown {
                shown = state
                // ActivityKit's own object, which it updates from any thread.
                nonisolated(unsafe) let updating = activity
                Task { await updating.update(ActivityContent(state: state, staleDate: nil)) }
            }
        } else if foreground, !finished, worthOne(snapshot), ActivityAuthorizationInfo().areActivitiesEnabled {
            do {
                activity = try Activity.request(attributes: BackupActivityAttributes(),
                                                content: ActivityContent(state: state, staleDate: nil), pushType: nil)
                shown = state
            } catch {
                // Not allowed now (Live Activities switched off for Verso, or too many): the page says it all.
            }
        }
    }

    private static func worthOne(_ snapshot: BackupSnapshot) -> Bool {
        switch snapshot.phase {
        case .reading, .checking: true
        case .backingUp: snapshot.going >= smallestRun
        default: false
        }
    }

    /// The activity's words for the snapshot, or nil where there is nothing to follow.
    private static func state(_ snapshot: BackupSnapshot) -> BackupActivityAttributes.ContentState? {
        let tally = snapshot.tally
        let backingUp = tr("Backing up to Immich",
                           comment: "The Live Activity's title on the Lock Screen while photos are backed up to the Immich server.")
        let checking = tr("Checking with Immich",
                          comment: "The Live Activity's title on the Lock Screen while Verso checks which of the device's photos Immich has.")
        switch snapshot.phase {
        case .off, .noAccess, .signedOut, .publicDemo:
            return nil
        case .reading(let count):
            return .init(stage: .checking,
                         title: tr("Reading your library",
                                   comment: "The Live Activity's title on the Lock Screen while Verso reads the device's photo library for the first time."),
                         detail: tr(one: "{count} item so far", other: "{count} items so far", count: count,
                                    comment: "The line under Reading your library on the Backup page: how many photos and videos are read so far."),
                         done: 0, total: 0)
        case .checking:
            if let waiting = BackupStatus.waiting(snapshot) ?? BackupStatus.retry(snapshot) {
                return .init(stage: .waiting, title: checking, detail: waiting,
                             done: tally.checked, total: tally.total)
            }
            return .init(stage: .checking, title: checking,
                         detail: tr("{checked} of {total} checked",
                                    ["checked": tally.checked.formatted(), "total": tally.total.formatted()],
                                    comment: "The line under Checking with Immich on the Backup page. {checked} is how many photos are checked so far, {total} how many there are, as 120 of 3,523."),
                         done: tally.checked, total: tally.total)
        case .waitingForStart:
            return .init(stage: .done,
                         title: tr("Ready to back up",
                                   comment: "The Live Activity's title on the Lock Screen once the library is checked, before backing up first starts."),
                         detail: tr("{amount} to upload",
                                    ["amount": BackupStatus.toGo(tally.toUpload, bytes: tally.toUploadBytes)],
                                    comment: "The line under Ready to back up on the Backup page. {amount} is how many photos and videos, and how big, as 69 items · 403 MB."),
                         done: 1, total: 1)
        case .backingUp:
            let total = max(runTotal, snapshot.going)
            let done = total - snapshot.going
            if let waiting = BackupStatus.waiting(snapshot) ?? BackupStatus.retry(snapshot) {
                return .init(stage: .waiting, title: backingUp, detail: waiting, done: done, total: total)
            }
            return .init(stage: .backingUp, title: backingUp,
                         detail: tr("{amount} to go", ["amount": BackupStatus.toGo(snapshot.going, bytes: tally.toUploadBytes)],
                                    comment: "The line under Backing up on the Backup page. {amount} is how many photos and videos are still to upload, and how big, as 69 items · 403 MB."),
                         done: done, total: total)
        case .upToDate:
            let sent = runTotal
            let title = sent == 0
                ? tr("Backup is up to date",
                     comment: "The Live Activity's title on the Lock Screen when a backup run ends and nothing was left to upload.")
                : tr(one: "Backed up {count} item", other: "Backed up {count} items", count: sent,
                     comment: "The Live Activity's title on the Lock Screen when a backup run ends. {count} is how many photos and videos it uploaded.")
            let detail = tally.needsLook > 0 ? BackupStatus.needLook(tally.needsLook)
                : tr("Everything is in Immich",
                     comment: "The line under the Live Activity's title when a backup run ends with every photo of the device in Immich.")
            return .init(stage: .done, title: title, detail: detail, done: 1, total: 1)
        case .stopped(.unreachable):
            return .init(stage: .waiting, title: backingUp, detail: BackupStatus.waiting(snapshot) ?? "", done: 0, total: 0)
        case .stopped(let stop):
            let title = switch stop {
            case .unauthorized:
                tr("Sign in again to back up",
                   comment: "The Live Activity's title on the Lock Screen when the Immich server no longer accepts the sign-in.")
            case .notAllowed:
                tr("Immich doesn't let Verso upload", comment: "The Backup page's headline when the Immich server refuses uploads.")
            case .full:
                tr("Your Immich server is full",
                   comment: "The Live Activity's title on the Lock Screen when the Immich server or the account's quota has no room left.")
            case .mostGone:
                tr("Backing up stopped",
                   comment: "The Live Activity's title on the Lock Screen when backing up stopped and waits for the person, as when many backed-up photos are suddenly gone from Immich.")
            case .unreachable: backingUp
            }
            return .init(stage: .stopped, title: title,
                         detail: tr("Open the Backup page to see why",
                                    comment: "The line under the Live Activity's title when backing up stopped and the person must look at it in Verso."),
                         done: 0, total: 0)
        }
    }

    /// Ends the activity: with how the run ended, left on the Lock Screen for `after` seconds, or at once.
    private static func end(_ state: BackupActivityAttributes.ContentState?, after seconds: TimeInterval?) {
        guard let activity else { return }
        nonisolated(unsafe) let ending = activity
        self.activity = nil
        shown = nil
        runTotal = 0
        let content = state.map { ActivityContent(state: $0, staleDate: nil) }
        let policy: ActivityUIDismissalPolicy = seconds.map { .after(Date().addingTimeInterval($0)) } ?? .immediate
        Task { await ending.end(content, dismissalPolicy: policy) }
    }
}
