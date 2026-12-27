// Get Beta Versions' default (UpdateChannel), decided the first time the feed is read: on for a build newer than the
// feed's newest release, a beta tester's, off otherwise; and the version as About shows it (AppVersion). Sparkle's order
// of build numbers is the app's; here Foundation's numeric order stands in for it, which agrees on build numbers of
// digits and dots, the only kind Verso's builds have.
import Foundation

@main
struct UpdateChannelChecks {
    static func newer(_ build: String, than other: String) -> Bool {
        build.compare(other, options: .numeric) == .orderedDescending
    }

    static func defaultOn(running: String, feed: [(build: String, channel: String?)]) -> Bool {
        UpdateChannel.defaultOn(running: running, newestRelease: UpdateChannel.newestRelease(feed, newer: newer), newer: newer)
    }

    static func main() {
        let release = (build: "202612201200", channel: String?.none)
        let beta = (build: "202612271530", channel: Optional("beta"))
        precondition(UpdateChannel.newestRelease([beta, release, (build: "202611301000", channel: nil)], newer: newer) == release.build,
                     "the newest release is the newest item on no channel, never a beta's")

        precondition(defaultOn(running: beta.build, feed: [release, beta]), "a beta's build, newer than the release, is on")
        precondition(!defaultOn(running: release.build, feed: [release, beta]), "the release's build is off")
        precondition(!defaultOn(running: "202611301000", feed: [release]), "a build older than the release is off")
        // A beta that became the release: its build is the release's, so an install that reads the feed only then is
        // off, and one that read it while the build was a beta keeps the choice it made then.
        precondition(!defaultOn(running: beta.build, feed: [(build: beta.build, channel: nil)]), "the build that is the release is off")
        // The build numbers older builds carry, the UTC time with a dot (20261227.937), come before the 12-digit ones.
        precondition(newer("202612271530", than: "20261227.937"), "a 12-digit build number comes after a dotted one")
        precondition(defaultOn(running: beta.build, feed: [(build: "20261220.1435", channel: nil)]),
                     "a new beta's build, where the feed's release has a dotted build number, is on")
        precondition(!defaultOn(running: "20261220.1435", feed: [(build: "202612201200", channel: nil)]),
                     "a dotted build older than the release is off")
        precondition(defaultOn(running: beta.build, feed: [beta]), "a feed with no release yet leaves it on")

        precondition(AppVersion.shown(version: "1.3.1", build: "202612271530") == "1.3.1 (build 202612271530)",
                     "the version with its build number")
        precondition(AppVersion.shown(version: "1.3.1", build: nil) == "1.3.1", "the version alone without a build number")
        precondition(AppVersion.shown(version: "1.3.1", build: "$(CURRENT_PROJECT_VERSION)") == "1.3.1",
                     "a build number never filled in is left out")
        print("Update channel checks passed: a beta's build is on by default, a release's and older ones off; About's version")
    }
}
