import Foundation

/// The version an Apple app of Verso shows, with its build number beside it: About on the Mac, About Verso on the
/// iPhone and the iPad, and the Apple TV's Settings. A build has a version and a build number and nothing else; two
/// builds of one version differ only in the build number, the build's UTC time to the minute (mac/build-rust.sh).
enum AppVersion {
    /// This build's version with its build number beside it, "1.3.1 (build 202612271530)".
    static var shown: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return shown(version: info["CFBundleShortVersionString"] as? String ?? "0.0.0", build: info["CFBundleVersion"] as? String)
    }

    /// A version with a build number beside it; the version alone where there is no build number, or one never filled in
    /// (a `$(...)` left in the Info.plist).
    static func shown(version: String, build: String?) -> String {
        guard let build = build?.trimmingCharacters(in: .whitespaces), !build.isEmpty, !build.contains("$("),
              build != version else { return version }
        return tr("{version} (build {build})", ["version": version, "build": build],
                  comment: "The app's version with its build number, as About shows it: 1.3.1 (build 202612271530). {version} is the version and {build} the build number; keep both as they are.")
    }
}
