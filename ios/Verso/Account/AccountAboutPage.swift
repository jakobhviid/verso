// About Verso on iOS, in the account's sheet: what the Mac's About panel says (mac/Verso/Verso/App/VersoAbout.swift).
// The version, the non-affiliation notice (Info.plist's NSHumanReadableCopyright, the copyright line on every
// platform), the credits, the AI disclosure, and the third-party notices the app carries.

import SwiftUI
import UIKit

struct AccountAboutPage: View {
    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    if let icon = UIImage.versoAppIcon {
                        Image(uiImage: icon)
                            .resizable()
                            .frame(width: 88, height: 88)
                            .clipShape(.rect(cornerRadius: 20, style: .continuous))
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: "Verso")
                        .font(.title2.weight(.semibold))
                    Text(tr("Version {version}", ["version": Self.version],
                            comment: "The line under Verso's name on the About page. {version} is the version and build, as 0.78.0 (123)."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                Text(tr("Your Immich photos and videos, on your {device}. By Jakob Hviid, under the MIT license.",
                         ["device": UIDevice.current.model],
                         comment: "What Verso is, on the About page. {device} is iPhone or iPad, the device's name, untranslated. Keep Immich's and Jakob Hviid's names."))
                Text(Self.notice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section(tr("Built from Immich Gallery", comment: "A group's title on the About page, over the credit to the app Verso on the iPhone and the Mac started from. Keep the name Immich Gallery.")) {
                Link(destination: URL(string: "https://github.com/IGOLz/ImmichGallery")!) {
                    Text(tr("Immich Gallery for the Mac, by Alessandro Craciun, with contributions by Jakob Hviid",
                             comment: "A link on the About page to the project Verso is built from. Keep the names Immich Gallery, Alessandro Craciun and Jakob Hviid."))
                }
            }
            Section(tr("The Drive and the Immich API Layer", comment: "A group's title on the About page, over the credit to the projects Verso Drive and Verso's way of talking to Immich come from.")) {
                let credit = tr("[Immich Mount](https://jakob.hviid.phd/immich-mount/), whose API layer started from [immich-rs](https://github.com/boul2gom/immich-rs)",
                                comment: "A credit on the About page: the project Verso Drive comes from, and the one its API layer started from. Keep the Markdown links: the words in brackets are shown, the address in parentheses is opened. Keep the names Immich Mount and immich-rs.")
                Text((try? AttributedString(markdown: credit)) ?? AttributedString(credit))
            }
            Section(tr("AI Disclosure", comment: "A group's title on the About page, over the sentence on how AI was used in writing Verso.")) {
                Text(tr("Parts of this project were written with the assistance of AI coding agents. All changes are reviewed by the maintainer.",
                         comment: "The AI disclosure on the About page."))
            }
            Section {
                NavigationLink(tr("Third-Party Notices", comment: "A row on the About page, and the title of the page it opens, with the licenses of the code Verso is built from.")) {
                    AccountNoticesPage()
                }
            }
        }
        .navigationTitle(tr("About Verso", comment: "The title of the About page in the account's sheet. Keep Verso's name."))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The release line's version and the build, as `--version` and the user agent say it.
    private static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "0.0.0"
        guard let build = info["CFBundleVersion"] as? String, build != version else { return version }
        return "\(version) (\(build))"
    }

    /// The non-affiliation notice the app's Info.plist carries, which SPEC.md words.
    private static var notice: String {
        Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String
            ?? "Verso is an independent, unofficial project. It is not affiliated with, endorsed by, or sponsored by the Immich project or FUTO. “Immich” is used only to describe the server this software works with, and remains the mark of its owner."  // Untranslated: a fallback; the Info.plist's notice, translated, shows
    }

}

/// THIRD-PARTY-NOTICES.md, which the app carries: the licenses of the code Verso is built from.
private struct AccountNoticesPage: View {
    @State private var notices: AttributedString?

    var body: some View {
        ScrollView {
            Group {
                if let notices {
                    Text(notices)
                } else {
                    Text(tr("The notices could not be read.", comment: "Shown on the Third-Party Notices page when the licenses' file the app carries cannot be read."))
                        .foregroundStyle(.secondary)
                }
            }
            .font(.footnote)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle(tr("Third-Party Notices", comment: "A row on the About page, and the title of the page it opens, with the licenses of the code Verso is built from."))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard let url = Bundle.main.url(forResource: "THIRD-PARTY-NOTICES", withExtension: "md"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return }
            notices = (try? AttributedString(
                markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(text)
        }
    }
}
