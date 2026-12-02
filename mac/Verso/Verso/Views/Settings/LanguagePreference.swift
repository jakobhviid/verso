import AppKit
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
enum VersoRestart {
    /// The launch argument that names the Verso to wait for, by its process id.
    static let waitArgument = "-VersoRestartAfter"
    @MainActor private static var requested = false

    @MainActor static func restart() {
        requested = true
        NSApp.terminate(nil)
    }

    /// As Verso quits (`applicationWillTerminate`): when the quit is a restart, opens Verso again, and waits until the
    /// system has taken the request, at most a few seconds, before this one ends.
    @MainActor static func openAgainIfRequested() {
        guard requested else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = [waitArgument, String(ProcessInfo.processInfo.processIdentifier)]
        let opened = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in opened.signal() }
        _ = opened.wait(timeout: .now() + 5)
    }

    /// In a Verso a restart opened: waits, before anything starts, until the Verso before it has gone, at most ten
    /// seconds.
    static func waitForThePrevious() {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: waitArgument), index + 1 < arguments.count,
              let previous = pid_t(arguments[index + 1]) else { return }
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline, let running = NSRunningApplication(processIdentifier: previous), !running.isTerminated {
            Thread.sleep(forTimeInterval: 0.05)
        }
    }
}
