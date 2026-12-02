// The welcome's frame on the Mac, the iPhone and the iPad: each page a title, one line, its content, and Continue (Done
// on the last), with Back. On the Mac a sheet over the main window whose pages change in place, never sliding; on the
// iPhone and the iPad a sheet. WelcomeCenter decides when it shows: once on a device, and from Welcome to Verso….

import SwiftUI

/// The welcome a window shows, with the window it is for.
struct WelcomeRequest: Identifiable {
    let id = UUID()
    let model: WelcomeModel
    /// The window (its library session) the welcome shows in, where several are open.
    let owner: ObjectIdentifier
}

/// When the welcome shows: once on each device, the pages it has not seen, after the first sign-in or at the first start
/// of a version that has them; and every page whenever Welcome to Verso… asks.
@MainActor @Observable final class WelcomeCenter {
    static let shared = WelcomeCenter()

    var request: WelcomeRequest?
    /// Shown once in a run at most by itself, so closing it never brings it back before the next start.
    @ObservationIgnored private var offered = false

    /// The pages this device has not seen, in the first window that asks, if any.
    func offer(services: AccountServices, owner: ObjectIdentifier, signedInThisRun: Bool, backup: Bool) {
        guard !offered, request == nil else { return }
        offered = true
        let pages = WelcomeModel.unseen(backup: backup)
        guard !pages.isEmpty else { return }
        // A new device: nothing seen yet, signed in just now.
        let choiceNeeded = signedInThisRun && pages.count == WelcomeModel.all(backup: backup).count
        let model = WelcomeModel(services: services, pages: pages, choiceNeeded: choiceNeeded)
        #if DEBUG
        // `-welcomePage drive` opens it at that page, for looking at each page in a check.
        if let code = UserDefaults.standard.string(forKey: "welcomePage"),
           let index = pages.firstIndex(where: { $0.rawValue == code }) { model.index = index }
        #endif
        request = WelcomeRequest(model: model, owner: owner)
    }

    /// Welcome to Verso…: every page, with the settings as they are.
    func showAll(services: AccountServices, owner: ObjectIdentifier, backup: Bool) {
        request = WelcomeRequest(model: WelcomeModel(services: services, pages: WelcomeModel.all(backup: backup),
                                                     choiceNeeded: false),
                                 owner: owner)
    }

    /// Closed or done: its pages count as seen.
    func close() {
        request?.model.finish()
        request = nil
    }
}

struct WelcomeView: View {
    @Bindable var model: WelcomeModel
    /// Done, or closed; true where the person chose to set up backing up, which opens once the welcome has gone.
    let finish: (_ setUpBackup: Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            #if os(iOS)
            ScrollView {
                VStack(spacing: 24) {
                    header
                    content
                }
                .padding(.horizontal, 20)
                .padding(.top, 28)
                .padding(.bottom, 12)
            }
            #else
            VStack(spacing: 22) {
                header
                content
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 36)
            .padding(.top, 32)
            #endif
            footer
        }
        #if os(macOS)
        .frame(width: 680, height: 600)
        #endif
        .task { await model.loadNewest() }
        .task { await model.loadPreferences() }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Text(title)
                #if os(iOS)
                .font(.largeTitle.bold())
                #else
                .font(.title.bold())
                #endif
            Text(line)
                .font(.title3)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 520)
    }

    @ViewBuilder
    private var content: some View {
        switch model.page {
        case .look: WelcomeLookPage(model: model)
        case .more: WelcomeMorePage(model: model)
        case .drive: WelcomeDrivePage(model: model)
        case .backup:
            #if os(iOS)
            WelcomeBackupPage(setUp: { finish(true) })
            #else
            EmptyView()
            #endif
        case nil: EmptyView()
        }
    }

    private var title: String {
        switch model.page {
        case .look: tr("How Should Your Library Look?", comment: "The title of the page of Welcome to Verso, the pages shown once on each device after the first sign-in that offers Like Apple Photos or Like Immich.")
        case .more: tr("More in Your Library", comment: "The title of the page of Welcome to Verso, the pages shown once on each device after the first sign-in that offers folders, tags and smart albums.")
        case .drive: tr("Verso Drive", comment: "Verso Drive, Verso's name for the library as files in Finder or the Files app, as a switch, a tab, a menu item or a title. A name: keep it unless your language writes names in another script.")
        case .backup:
            #if os(iOS)
            tr("Back Up This {device}", ["device": DeviceWords.model], comment: "The title of the page of Welcome to Verso, the pages shown once on each device after the first sign-in about backing up the phone's photos. {device} is iPhone or iPad.")
            #else
            ""
            #endif
        case nil: ""
        }
    }

    private var line: String {
        switch model.page {
        case .look: tr("Choose the way you know. View Options changes each part of it later.", comment: "Under the title of the page of Welcome to Verso, the pages shown once on each device after the first sign-in that offers Like Apple Photos or Like Immich. View Options is the name of a menu in Verso.")
        case .more: tr("Turn on what you would like to see. Settings has each of these too.", comment: "Under the title of the page of Welcome to Verso, the pages shown once on each device after the first sign-in that offers folders, tags and smart albums.")
        #if os(iOS)
        case .drive: tr("Your library as a place in the Files app: open photos in any app, and copy photos into its Upload folder to add them to Immich.", comment: "Under the title of the page of Welcome to Verso, the pages shown once on each device after the first sign-in about Verso Drive, on the iPhone and the iPad. Upload is the name of a folder and stays as it is.")
        #else
        case .drive: tr("Your library as a drive in Finder: open photos in any app, and copy photos into its Upload folder to add them to Immich.", comment: "Under the title of the page of Welcome to Verso, the pages shown once on each device after the first sign-in about Verso Drive, on the Mac. Upload is the name of a folder and stays as it is.")
        #endif
        case .backup: tr("Send your photos and videos to Immich. Nothing goes until you have seen what is already there.", comment: "Under the title of the page of Welcome to Verso, the pages shown once on each device after the first sign-in about backing up the phone's photos.")
        case nil: ""
        }
    }

    private var footer: some View {
        #if os(iOS)
        VStack(spacing: 12) {
            pageDots
            Button { goOn() } label: {
                Text(model.isLast ? tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.") : tr("Continue", comment: "A button that goes on to the next step."))
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(!model.canContinue)
            if model.index > 0 {
                Button(tr("Back", comment: "A button that goes back to the previous page, here of Welcome to Verso.")) { model.index -= 1 }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        #else
        HStack {
            Button(tr("Back", comment: "A button that goes back to the previous page, here of Welcome to Verso.")) { model.index -= 1 }
                .opacity(model.index > 0 ? 1 : 0)
                .disabled(model.index == 0)
            Spacer()
            pageDots
            Spacer()
            Button(model.isLast ? tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.") : tr("Continue", comment: "A button that goes on to the next step.")) { goOn() }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canContinue)
        }
        .padding(20)
        #endif
    }

    /// Where the person is among the pages.
    private var pageDots: some View {
        HStack(spacing: 7) {
            ForEach(model.pages.indices, id: \.self) { index in
                Circle()
                    .fill(index == model.index ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary))
                    .frame(width: 7, height: 7)
            }
        }
        .opacity(model.pages.count > 1 ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(tr("Page {page} of {count}", ["page": (model.index + 1).formatted(), "count": model.pages.count.formatted()], comment: "The accessibility label of the dots that show which page of Welcome to Verso is shown.")))
    }

    private func goOn() {
        if model.isLast { finish(false) } else { model.index += 1 }
    }
}
