import AppKit
import OSLog
import SwiftUI

/// Settings, General, Language: the language of Verso's windows, menus and menu bar item (ARCHITECTURE.md,
/// "Translations"). The choice is Apple's own per-app language, which System Settings, General, Language & Region,
/// Applications, also sets, so the two always agree; a Mac takes it when Verso starts, so a change offers to restart
/// Verso. Shown while Verso offers a language besides English (`po/i18n.py languages`), or one is chosen, so it can
/// be set back to System.
struct LanguagePreference: View {
    @State private var chosen = Translation.chosen

    var body: some View {
        if Translation.languages.count > 1 || Translation.chosen != nil {
            Section(tr("Language", comment: "In Settings, General: the heading of the box with Verso's language.")) {
                Picker(selection: $chosen) {
                    Text(tr("System ({language})", ["language": Translation.name(of: Translation.system)],
                            comment: "In Settings, General, the first choice of language: Verso follows the Mac's language. {language} is the language that is, in its own name, as Dansk."))
                        .tag(String?.none)
                    Divider()
                    ForEach(offered, id: \.self) { code in
                        Text(verbatim: Translation.name(of: code)).tag(String?.some(code))
                    }
                } label: {
                    Text(tr("Language", comment: "In Settings, General: the label of the menu of languages Verso's windows and menus can be in."))
                    Text(tr("Verso's windows and menus. Its widgets and Verso Drive in Finder follow the Mac's language.",
                            comment: "The line under Language in Settings, General: what the choice changes, and what follows the Mac's own language instead."))
                }
                .onChange(of: chosen) { Translation.chosen = chosen }
                if (chosen ?? Translation.system) != Translation.current {
                    LabeledContent {
                        Button(tr("Restart Verso", comment: "A button in Settings, General, under Language: quits Verso and starts it again, so the language chosen takes effect.")) {
                            VersoRestart.restart()
                        }
                    } label: {
                        Text(tr("Verso changes its language when it starts again.",
                                comment: "In Settings, General, after another language is chosen, beside the Restart Verso button."))
                    }
                }
            }
        }
    }

    /// The languages, each by its own name, in the order of those names.
    private var offered: [String] {
        Set(Translation.languages + [Translation.chosen].compactMap { $0 })
            .sorted { Translation.name(of: $0).localizedCompare(Translation.name(of: $1)) == .orderedAscending }
    }
}

/// Quits Verso and starts it again, for a language chosen in Settings. The quit is the one Quit Verso in the menu bar
/// item makes; as it ends, a new Verso is opened, which waits for this one to be gone before it starts, so the two
/// never run together.
///
/// The old Verso names itself to the new one in a file of the app's own container, not in a launch argument: a
/// sandboxed app's `NSWorkspace.OpenConfiguration.arguments` are ignored (NSWorkspace.h), so an argument never
/// reaches the new Verso.
enum VersoRestart {
    @MainActor private static var requested = false
    private static let log = Logger(subsystem: "dev.hviid.Verso", category: "app")

    /// The file that holds the process id of the Verso to wait for, in the container's temporary folder, which the
    /// two share.
    private static var handoff: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("VersoRestartAfter")
    }

    @MainActor static func restart() {
        requested = true
        NSApp.terminate(nil)
    }

    /// As Verso quits (`applicationWillTerminate`): when the quit is a restart, names this Verso in the handoff file,
    /// opens Verso again, and waits until the new Verso has taken the file, at most five seconds, before this one
    /// ends. Not until the system's answer to the request: that comes once the new Verso has started, which it does
    /// only after this one has gone.
    @MainActor static func openAgainIfRequested() {
        guard requested else { return }
        let pid = ProcessInfo.processInfo.processIdentifier
        let file = handoff
        do {
            try Data(String(pid).utf8).write(to: file, options: .atomic)
        } catch {
            log.error("restart: the handoff was not written: \(error.localizedDescription, privacy: .public)")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            guard let error else { return }
            log.error("restart: Verso did not open again: \(error.localizedDescription, privacy: .public)")
            try? FileManager.default.removeItem(at: file) // nobody comes for it: stop waiting
        }
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, FileManager.default.fileExists(atPath: file.path) {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if FileManager.default.fileExists(atPath: file.path) {
            log.error("restart: Verso \(pid) quits before the new Verso took the handoff")
        } else {
            log.info("restart: Verso \(pid) quits, the new Verso waiting for it")
        }
    }

    /// In a Verso a restart opened: waits, before anything starts, until the Verso before it has gone, at most ten
    /// seconds. The handoff file is taken once, and only when written in the last half minute, so a Verso started
    /// later never waits.
    static func waitForThePrevious() {
        let file = handoff
        guard let modified = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        else { return }
        let text = try? String(contentsOf: file, encoding: .utf8)
        try? FileManager.default.removeItem(at: file)
        guard Date().timeIntervalSince(modified) < 30, let previous = text.flatMap({ pid_t($0) }), previous != getpid()
        else { return }
        let started = Date()
        let deadline = started.addingTimeInterval(10)
        while Date() < deadline, let running = NSRunningApplication(processIdentifier: previous), !running.isTerminated {
            Thread.sleep(forTimeInterval: 0.05)
        }
        let waited = Int(Date().timeIntervalSince(started) * 1000)
        log.info("restart: waited \(waited) ms for Verso \(previous) to quit")
    }
}
