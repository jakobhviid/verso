// The Backup page on iOS (SPEC.md, "Backing the iPhone up"; DESIGN.md, "The Backup page"), where everything about
// backing up happens: every way to it (the Library's card and line, the account's row, a notification, a Live
// Activity) opens this one page (BackupCenter.showPage). Each section has one subject, what needs the person first:
// - The top says what goes on, with one bar for the whole library split by what each photo is waiting for, as iPhone
//   Storage splits the device, and the one action the moment needs. A stop the person must put right is said there,
//   with what can be done (the answers to most of the library gone included), and so is an error that has lasted.
//   What Verso waits for (Wi-Fi, a connection, Immich, free space) is said calmly under the title (BackupStatus).
// - On This iPhone: the bar's parts as rows, each with its colour, its count, and its photos a tap away: In Immich, To
//   Upload, Needs a Look, In Another Form, Missing from Immich, Left Out (a page of its own: In Immich's Trash,
//   Deleted in Immich, those the person chose not to send, and screenshots), To Check.
// - On Its Way, the newest photos going; Free Up Space, a row opening its page (FreeUpSpacePage), where the Library's
//   card for a phone short of space leads; Checked with Immich, what Verso sent and when it last checked.
// - Uploading and Included, the options, which come under the top until the first run's Start, since what is
//   included changes what goes; Turn Off Backup at the foot.
// A list of iOS's own; only the title's symbol moves, while work goes on.

import Photos
import SwiftUI
import UIKit

struct BackupPage: View {
    let services: AccountServices
    @State private var confirmingMostGone: BackupMostGoneAnswer?
    @State private var confirmingOff = false
    #if DEBUG
    @State private var confirmingReset = false
    #endif
    /// On Its Way's newest photos, and the one open from the phone.
    @State private var waiting: [BackupWaitingPhoto] = []
    @State private var openedWaiting: OpenedAsset?
    @Namespace private var zoomNamespace
    @Environment(\.openURL) private var openURL

    private var center: BackupCenter { BackupCenter.shared }

    var body: some View {
        let snapshot = center.snapshot
        let tally = snapshot.tally
        List {
            Section {
                BackupHead(snapshot: snapshot, settings: center.settings, personRunActive: center.personRunActive) { action in
                    act(action)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            }
            // Until Start, what is included is chosen before the photos that go are looked through.
            if !snapshot.firstRunStarted && Self.offersOptions(snapshot.phase) {
                options
            }
            if Self.followsLibrary(snapshot.phase) {
                photos(tally, snapshot: snapshot)
            }
            if !waiting.isEmpty {
                BackupOnItsWaySection(photos: waiting, zoomNamespace: zoomNamespace) { photo in
                    openedWaiting = OpenedAsset(id: photo.localID)
                }
            }
            if center.settings.isOn && snapshot.firstRunStarted && Self.followsLibrary(snapshot.phase) {
                Section {
                    FreeUpRow()
                }
                checked(snapshot)
            }
            if snapshot.firstRunStarted && Self.offersOptions(snapshot.phase) {
                options
            }
            if center.settings.isOn {
                Section {
                    Button(tr("Turn Off Backup", comment: "A button at the foot of the Backup page that switches backing up off; it asks first."),
                           role: .destructive) { confirmingOff = true }
                }
            }
            #if DEBUG
            if !Self.forPictures {
            Section {
                Button(tr("Reset Backup", comment: "A button on the Backup page of a development build (Verso Dev) that forgets all that backing up knows; it asks first."),
                       role: .destructive) { confirmingReset = true }
            } footer: {
                Text(tr("Verso Dev only: forgets everything backing up knows on this {device} and switches it off, to walk the first run again from the Library's card. Nothing in Immich changes.",
                        ["device": DeviceWords.model],
                        comment: "The footer under Reset Backup, in a development build only. {device} is iPhone or iPad. Keep Verso Dev's name."))
            }
            }
            #endif
        }
        .navigationTitle(tr("Backup", comment: "The Backup page's title: backing up this iPhone's or iPad's photos to Immich."))
        .navigationBarTitleDisplayMode(.inline)
        // Free Up Space's review, asked for by the Library's card and line, or its reminder.
        .navigationDestination(isPresented: Binding(get: { center.reviewRequested }, set: { center.reviewRequested = $0 })) {
            if let months = center.settings.keepMonths { FreeUpReviewPage(months: months) }
        }
        // Free Up Space's page, asked for by the Library's card for a phone short of space.
        .navigationDestination(isPresented: Binding(get: { center.freeUpPageRequested }, set: { center.freeUpPageRequested = $0 })) {
            FreeUpSpacePage()
        }
        .task { await center.refresh() }
        .task(id: center.snapshot) {
            let fresh = await BackupOnItsWaySection.load()
            if fresh != waiting { waiting = fresh }
        }
        .fullScreenCover(item: $openedWaiting) { opened in
            PhoneViewer(session: nil, photos: waiting, startID: opened.id)
                .navigationTransition(.zoom(sourceID: opened.id, in: zoomNamespace))
        }
        .refreshable { await center.refresh() }
        // Back from Settings, where the person may have given Verso all of their photos.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            center.libraryAccessMayHaveChanged()
        }
        .confirmationDialog(mostGoneTitle, isPresented: mostGoneAsked, titleVisibility: .visible,
                            presenting: confirmingMostGone) { answer in
            Button(answer == .deleted
                   ? tr("Let Them Go", comment: "A button that counts the photos gone from Immich as deleted there, so Verso never sends them again.")
                   : tr("Send Them Again", comment: "A button that uploads the photos gone from Immich to the server again."),
                   role: answer == .deleted ? .destructive : nil) {
                center.answerMostGone(answer)
            }
        } message: { answer in
            Text(answer == .deleted
                 ? tr("Verso counts them as deleted in Immich and never sends them again on its own.",
                      comment: "The message of the question before letting the photos gone from Immich go.")
                 : tr("Verso uploads them to your server again.",
                      comment: "The message of the question before sending the photos gone from Immich again."))
        }
        .confirmationDialog(tr("Turn off backup?", comment: "The title of the question before switching backing up off."),
                            isPresented: $confirmingOff, titleVisibility: .visible) {
            Button(tr("Turn Off Backup", comment: "A button at the foot of the Backup page that switches backing up off; it asks first."),
                   role: .destructive) { Task { await center.setOn(false) } }
        } message: {
            Text(tr("Backing up stops. Nothing is deleted, on this {device} or in Immich, and turning it on again goes on from where it stopped.",
                    ["device": DeviceWords.model],
                    comment: "The message of the question before switching backing up off. {device} is iPhone or iPad."))
        }
        #if DEBUG
        .confirmationDialog(tr("Reset backup?", comment: "The title of the question before Reset Backup, in a development build only."),
                            isPresented: $confirmingReset, titleVisibility: .visible) {
            Button(tr("Reset Backup", comment: "A button on the Backup page of a development build (Verso Dev) that forgets all that backing up knows; it asks first."),
                   role: .destructive) { Task { await center.resetForWalk() } }
        } message: {
            Text(tr("Verso forgets every fingerprint and the first run, and the Library's card comes back. Nothing in Immich changes.",
                    comment: "The message of the question before Reset Backup, in a development build only."))
        }
        #endif
    }

    #if DEBUG
    /// Verso Dev taking the App Store's and the website's pictures (`-screenshots YES`): its own rows stay out, so the
    /// page is the release's.
    private static let forPictures = UserDefaults.standard.bool(forKey: "screenshots")
    #endif

    /// The phases with options to set: all but those with no account to back up to.
    private static func offersOptions(_ phase: BackupSnapshot.Phase) -> Bool {
        phase != .signedOut && phase != .publicDemo
    }

    /// The phases with a library to account for, past what is read and checked.
    private static func followsLibrary(_ phase: BackupSnapshot.Phase) -> Bool {
        switch phase {
        case .off, .noAccess, .signedOut, .publicDemo: false
        default: true
        }
    }

    private func act(_ action: BackupHead.Action) {
        switch action {
        case .turnOn: Task { await center.setOn(true) }
        case .openSettings: if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        case .start: center.startFirstRun()
        case .backUpNow: center.backUpNow()
        case .checkAgain: center.answerMostGone(.checkAgain)
        case .sendAgain: confirmingMostGone = .sendAgain
        case .letGo: confirmingMostGone = .deleted
        }
    }

    // MARK: Checked with Immich

    /// What Verso did, for trust: what it sent, and the last check with Immich, with Check Again.
    private func checked(_ snapshot: BackupSnapshot) -> some View {
        Section {
            LabeledContent(tr("Sent by Verso", comment: "A row's name on the Backup page; its value is how many photos and videos Verso has uploaded."),
                           value: BackupStatus.itemCount(snapshot.sentByVerso))
            #if DEBUG
            // Verso Dev: iCloud originals known through Immich's own app's metadata, rather than downloaded.
            if !Self.forPictures {
                LabeledContent(tr("Known by iCloud Identifier", comment: "A row's name on the Backup page of a development build only; its value is how many photos were matched with Immich by their iCloud identifier."),
                               value: snapshot.borrowedFingerprints.formatted())
            }
            #endif
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Last Checked with Immich", comment: "A row's name on the Backup page; under it, how long ago Verso last checked that what it sent is still in Immich."))
                    Text(snapshot.lastChecked.map { $0.formatted(.relative(presentation: .named)) }
                         ?? tr("Not yet", comment: "Under Last Checked with Immich on the Backup page, when Verso has not checked yet."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(tr("Check Again", comment: "A button on the Backup page that checks with Immich again, now.")) { center.checkNow() }
                    .buttonStyle(.bordered)
            }
        } header: {
            Text(tr("Checked with Immich", comment: "A group's header on the Backup page: what Verso sent and when it last checked that it is still in Immich."))
        } footer: {
            Text(tr("Verso checks each week that what it sent is still in Immich.", comment: "The footer of the Checked with Immich group on the Backup page."))
        }
    }

    // MARK: Options

    /// When photos go, and which go.
    @ViewBuilder
    private var options: some View {
        let settings = center.settings
        Section {
            Toggle(tr("Use Cellular for Photos", comment: "A switch on the Backup page: photos may be uploaded over the mobile network, not only Wi-Fi."),
                   isOn: binding(BackupSettings.Key.cellularPhotos, settings.cellularPhotos))
            Toggle(tr("Use Cellular for Videos", comment: "A switch on the Backup page: videos may be uploaded over the mobile network, not only Wi-Fi."),
                   isOn: binding(BackupSettings.Key.cellularVideos, settings.cellularVideos))
            Toggle(tr("Only While Charging", comment: "A switch on the Backup page: backing up on its own waits until the device is charging."),
                   isOn: binding(BackupSettings.Key.onlyWhileCharging, settings.onlyWhileCharging))
        } header: {
            Text(tr("Uploading", comment: "A group's header on the Backup page: the switches for when photos are uploaded."))
        } footer: {
            Text(tr("Low Data Mode is always respected. Only While Charging is for backing up on its own; Back Up Now goes at once.",
                    comment: "The footer of the Uploading group on the Backup page. Low Data Mode is iOS's setting; Only While Charging and Back Up Now are Verso's switch and button: use their translations."))
        }
        Section {
            Toggle(tr("Screenshots", comment: "A switch on the Backup page, in the Included group: screenshots are backed up too."),
                   isOn: binding(BackupSettings.Key.screenshots, settings.screenshots))
            Toggle(tr("Hidden Photos", comment: "A switch on the Backup page, in the Included group: the photos hidden in Photos are backed up too."),
                   isOn: binding(BackupSettings.Key.hiddenPhotos, settings.hiddenPhotos))
        } header: {
            Text(tr("Included", comment: "A group's header on the Backup page: the switches for which photos are backed up."))
        } footer: {
            Text(tr("Hidden photos go to Immich's Locked Folder, never your timeline. iOS shows them to Verso only while Use Face ID is off for Photos' hidden album: Settings, Apps, Photos. Shared Albums and photos synced from a computer are never backed up.",
                    comment: "The footer of the Included group on the Backup page. Locked Folder is Immich's; Use Face ID, Settings, Apps and Photos are iOS's own names: use the ones iOS shows in the language."))
        }
    }

    private func binding(_ key: String, _ value: Bool) -> Binding<Bool> {
        Binding(get: { value }, set: { center.set(key, $0) })
    }

    // MARK: Most of the library gone

    private var mostGoneTitle: String {
        confirmingMostGone == .deleted
            ? tr("Let the photos gone from Immich go?", comment: "The title of the question before counting the photos gone from Immich as deleted there.")
            : tr("Send the photos gone from Immich again?", comment: "The title of the question before uploading the photos gone from Immich again.")
    }

    private var mostGoneAsked: Binding<Bool> {
        Binding(get: { confirmingMostGone != nil }, set: { if !$0 { confirmingMostGone = nil } })
    }

    // MARK: On this iPhone

    /// The bar's parts as rows, in its order and colours, each opening its photos: In Immich, To Upload, what needs the
    /// person (Needs a Look, In Another Form, Missing from Immich), Left Out, and To Check.
    private func photos(_ tally: BackupTally, snapshot: BackupSnapshot) -> some View {
        let toCheck = tally.total - tally.checked
        let leftOut = BackupLeftOutPage.count(tally, snapshot: snapshot)
        return Section {
            BackupGroupRow(title: tr("In Immich", comment: "A row on the Backup page, beside its colour in the bar: how many of the device's photos are in Immich already."),
                           value: tally.alreadyInImmich.formatted(), color: BackupBar.inImmich)
            if tally.toUpload > 0 {
                NavigationLink {
                    BackupPhotosPage(services: services, kind: .toUpload)
                } label: {
                    BackupGroupRow(title: tr("To Upload", comment: "A row on the Backup page, and the title of its page: the photos that are still to be uploaded to Immich."),
                                  value: BackupStatus.toGo(tally.toUpload, bytes: tally.toUploadBytes),
                                  color: BackupBar.toUpload)
                }
            }
            BackupGroupLink(services: services, kind: .needsLook, count: tally.needsLook, color: BackupBar.needsYou)
            BackupGroupLink(services: services, kind: .anotherForm, count: tally.anotherForm, color: BackupBar.needsYou)
            BackupGroupLink(services: services, kind: .missing, count: tally.missingFromImmich, color: BackupBar.needsYou)
            if leftOut > 0 {
                NavigationLink {
                    BackupLeftOutPage(services: services)
                } label: {
                    BackupGroupRow(title: tr("Left Out", comment: "A row on the Backup page, and the title of its page: the photos Verso leaves out of backing up on purpose."),
                                  value: leftOut.formatted(), color: BackupBar.leftOut)
                }
            }
            BackupGroupLink(services: services, kind: .toCheck, count: toCheck, color: BackupBar.toCheck)
        } header: {
            Text(tr("On This {device}", ["device": DeviceWords.model],
                    comment: "A group's header on the Backup page, followed by how many photos and videos the device has. {device} is iPhone or iPad.")
                 + " · " + BackupStatus.itemCount(tally.total))
        } footer: {
            if !snapshot.firstRunStarted {
                Text(tr("Look through what goes before you say Start. Don't Send keeps a photo on this {device} alone, as one you deleted in Immich long ago and kept here: once Immich's trash is emptied, nothing tells it from a new photo.",
                        ["device": DeviceWords.model],
                        comment: "The footer of the device's group on the Backup page, before backing up first starts. {device} is iPhone or iPad. Start and Don't Send are buttons: use their translations."))
            } else if tally.anotherForm > 0 {
                Text(tr(one: "{count} looks like it is in Immich already, in another form: taken at the same second under the same name, with other bytes, such as an export or an edit sent alone. It goes only if you send it.",
                        other: "{count} look like they are in Immich already, in another form: taken at the same second under the same name, with other bytes, such as an export or an edit sent alone. They go only if you send them.",
                        count: tally.anotherForm,
                        comment: "The footer of the device's group on the Backup page. {count} is how many photos or videos, as 3."))
            } else if tally.missingFromImmich > 0 {
                Text(tr("Photos Verso backed up that are no longer in Immich. Verso never sends one again without your yes.",
                        comment: "The footer of the device's group on the Backup page, when some photos Verso sent are gone from Immich."))
            }
        }
    }
}

/// A part of the library as a row: the bar's colour, its name and its count.
private struct BackupGroupRow: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        LabeledContent {
            Text(value)
                .monospacedDigit()
        } label: {
            Label {
                Text(title)
            } icon: {
                Circle().fill(color).frame(width: 10, height: 10)
            }
        }
    }
}

/// A group's row, opening its photos; none where it has none.
private struct BackupGroupLink: View {
    let services: AccountServices
    let kind: BackupPhotosPage.Kind
    let count: Int
    var color: Color?

    var body: some View {
        if count > 0 {
            NavigationLink {
                BackupPhotosPage(services: services, kind: kind)
            } label: {
                if let color {
                    BackupGroupRow(title: kind.title, value: count.formatted(), color: color)
                } else {
                    LabeledContent(kind.title, value: count.formatted())
                }
            }
        }
    }
}

/// Left Out: what Verso leaves out on purpose, each group opening its photos, and the screenshots left out while
/// Screenshots is off.
private struct BackupLeftOutPage: View {
    let services: AccountServices

    private var center: BackupCenter { BackupCenter.shared }

    /// How many are left out, the screenshots included.
    static func count(_ tally: BackupTally, snapshot: BackupSnapshot) -> Int {
        tally.inImmichTrash + tally.deletedInImmich + tally.skipped + snapshot.screenshotsLeftOut
    }

    var body: some View {
        let snapshot = center.snapshot
        let tally = snapshot.tally
        List {
            Section {
                BackupGroupLink(services: services, kind: .trash, count: tally.inImmichTrash)
                BackupGroupLink(services: services, kind: .deleted, count: tally.deletedInImmich)
                BackupGroupLink(services: services, kind: .skipped, count: tally.skipped)
                if snapshot.screenshotsLeftOut > 0 {
                    LabeledContent(tr("Screenshots", comment: "A row on the Left Out page; its value is how many screenshots are left out while the Screenshots switch is off."),
                                   value: snapshot.screenshotsLeftOut.formatted())
                }
            } footer: {
                Text(tr("Verso leaves these out on purpose: deleted in Immich, or kept off it by you. Nothing here is uploaded unless you say so. Screenshots go once Screenshots is on, under Included.",
                        comment: "The footer of the Left Out page. The second Screenshots and Included are a switch and a group of the Backup page: use their translations."))
            }
        }
        .overlay {
            if Self.count(tally, snapshot: snapshot) == 0 {
                ContentUnavailableView(tr("None", comment: "Shown in place of an empty list of photos in one of the Backup page's groups."),
                                       systemImage: "checkmark.circle")
            }
        }
        .navigationTitle(tr("Left Out", comment: "A row on the Backup page, and the title of its page: the photos Verso leaves out of backing up on purpose."))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The page's top: a symbol, what goes on and one line on it, an error that has lasted; the bar for the whole library;
/// and the one action the moment needs (Turn On Backup, Start, Back Up Now, Try Now), with a word under it where it
/// helps, or, with most of the library gone from Immich, the three answers.
private struct BackupHead: View {
    enum Action { case turnOn, openSettings, start, backUpNow, checkAgain, sendAgain, letGo }

    let snapshot: BackupSnapshot
    let settings: BackupSettings
    let personRunActive: Bool
    let act: (Action) -> Void

    var body: some View {
        let words = Self.words(snapshot, settings: settings)
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                Image(systemName: words.symbol)
                    .font(.system(size: 44, weight: .regular))
                    .foregroundStyle(words.tint)
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: words.working)
                    .accessibilityHidden(true)
                Text(words.headline)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                if let line = words.line {
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                if let error = snapshot.error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            if Self.showsBar(snapshot.phase), snapshot.tally.total > 0 {
                BackupBar(tally: snapshot.tally)
            }
            if let action = action {
                Button {
                    act(action.kind)
                } label: {
                    Text(action.title)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(action.disabled)
                if let note = action.note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            if snapshot.phase == .stopped(.mostGone) {
                Button {
                    act(.checkAgain)
                } label: {
                    Text(tr("Check Again", comment: "A button on the Backup page that checks with Immich again, now.")).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                HStack(spacing: 12) {
                    Button { act(.sendAgain) } label: {
                        Text(tr("Send Them Again", comment: "A button that uploads the photos gone from Immich to the server again."))
                            .frame(maxWidth: .infinity)
                    }
                    Button(role: .destructive) { act(.letGo) } label: {
                        Text(tr("Let Them Go", comment: "A button that counts the photos gone from Immich as deleted there, so Verso never sends them again."))
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }
        }
    }

    private static func showsBar(_ phase: BackupSnapshot.Phase) -> Bool {
        switch phase {
        case .off, .noAccess, .signedOut, .publicDemo, .reading: false
        default: true
        }
    }

    private var action: (kind: Action, title: String, disabled: Bool, note: String?)? {
        let tally = snapshot.tally
        switch snapshot.phase {
        case .off:
            return (.turnOn, tr("Turn On Backup", comment: "The big button at the top of the Backup page that switches backing up on."), false,
                    tr("Verso asks for all of your photos, and for notifications to say when it needs you.",
                       comment: "A line under Turn On Backup on the Backup page."))
        case .noAccess:
            return (.openSettings, tr("Open Settings", comment: "A button on the Backup page that opens iOS's Settings for Verso, to give it all photos."),
                    false, nil)
        case .reading, .checking:
            return (.start, start, tally.checked == 0,
                    tr("You can start now: photos already in Immich are never sent, and the check goes on.",
                       comment: "A line under Start on the Backup page, while Verso still checks the library with Immich."))
        case .waitingForStart:
            return (.start, start, tally.checked == 0,
                    tr("Nothing is uploaded until you say Start.", comment: "A line under Start on the Backup page. Start is the button above it: use its translation."))
        case .backingUp, .upToDate:
            return (.backUpNow, tr("Back Up Now", comment: "The big button at the top of the Backup page that backs up at once, whatever the switches say."),
                    personRunActive, nil)
        case .stopped(.unreachable), .stopped(.full), .stopped(.notAllowed):
            return (.backUpNow, tr("Try Now", comment: "The big button at the top of the Backup page that tries uploading again at once after it stopped."),
                    personRunActive, nil)
        case .stopped, .signedOut, .publicDemo:
            return nil
        }
    }

    private var start: String {
        tr("Start", comment: "The big button at the top of the Backup page that starts backing up for the first time.")
    }

    struct Words {
        var symbol: String
        var tint: Color
        var headline: String
        var line: String?
        var working = false
    }

    static func words(_ snapshot: BackupSnapshot, settings: BackupSettings) -> Words {
        let tally = snapshot.tally
        let backingUp = tr("Backing up", comment: "The Backup page's headline while photos are being backed up to Immich.")
        let waiting = BackupStatus.waiting(snapshot, settings: settings)
        switch snapshot.phase {
        case .off:
            return Words(symbol: "icloud.and.arrow.up", tint: .accentColor,
                         headline: tr("Back Up This {device}", ["device": DeviceWords.model],
                                      comment: "The Backup page's headline while backing up is off. {device} is iPhone or iPad."),
                         line: tr("Send the photos and videos on this {device} to Immich, each once. Nothing goes until you have seen what is already there and said Start.",
                                  ["device": DeviceWords.model],
                                  comment: "The line under the Backup page's headline while backing up is off. {device} is iPhone or iPad. Start is a button: use its translation."))
        case .noAccess:
            return Words(symbol: "photo.badge.exclamationmark", tint: .orange, headline: tr("Verso needs all of your photos", comment: "The Backup page's headline when Verso may not see all of the photos."),
                         line: tr("Backing up needs access to all of your photos, so that none is missed. Choose Full Access for Verso under Photos in Settings.",
                                  comment: "The line under the Backup page's headline when Verso may not see all of the photos. Full Access, Photos and Settings are iOS's own names: use the ones iOS shows in the language."))
        case .signedOut:
            return Words(symbol: "icloud", tint: .secondary, headline: tr("Sign in to back up", comment: "The Backup page's headline when no one is signed in to an Immich server."))
        case .publicDemo:
            return Words(symbol: "hand.raised", tint: .secondary, headline: tr("Not for Immich's demo", comment: "The Backup page's headline when signed in to Immich's public demo server, which Verso does not back up to."),
                         line: tr("This is Immich's public demo server, where anyone can see what is sent, so Verso does not back up to it. Sign in to your own server to back up.",
                                  comment: "The line under the Backup page's headline when signed in to Immich's public demo server."))
        case .reading(let count):
            return Words(symbol: "photo.stack", tint: .accentColor, headline: tr("Reading your library", comment: "The Backup page's headline while Verso reads the device's photo library for the first time."),
                         line: tr(one: "{count} item so far", other: "{count} items so far", count: count,
                                  comment: "The line under Reading your library on the Backup page: how many photos and videos are read so far."),
                         working: true)
        case .checking:
            return Words(symbol: "icloud.and.arrow.up", tint: .accentColor, headline: tr("Checking with Immich", comment: "The Backup page's headline while Verso checks which of the device's photos Immich has."),
                         line: waiting ?? tr("{checked} of {total} checked", ["checked": tally.checked.formatted(), "total": tally.total.formatted()],
                                             comment: "The line under Checking with Immich on the Backup page. {checked} is how many photos are checked so far, {total} how many there are, as 120 of 3,523."),
                         working: waiting == nil)
        case .waitingForStart:
            var line = tr("{amount} to upload", ["amount": BackupStatus.toGo(tally.toUpload, bytes: tally.toUploadBytes)],
                          comment: "The line under Ready to back up on the Backup page. {amount} is how many photos and videos, and how big, as 69 items · 403 MB.")
            if let retry = BackupStatus.retry(snapshot) { line += " · " + retry }
            return Words(symbol: "icloud.and.arrow.up", tint: .accentColor, headline: tr("Ready to back up", comment: "The Backup page's headline once the library is checked, before backing up first starts."),
                         line: line)
        case .backingUp:
            if let waiting = waiting ?? BackupStatus.retry(snapshot) {
                return Words(symbol: "icloud", tint: .secondary, headline: backingUp, line: waiting)
            }
            let toCheck = tally.total - tally.checked
            if snapshot.going == 0 && toCheck > 0 {
                return Words(symbol: "icloud.and.arrow.up", tint: .accentColor, headline: backingUp,
                             line: tr(one: "{count} still to check", other: "{count} still to check", count: toCheck,
                                      comment: "The line under Backing up on the Backup page: how many photos and videos are not checked with Immich yet."),
                             working: true)
            }
            return Words(symbol: "icloud.and.arrow.up", tint: .accentColor, headline: backingUp,
                         line: snapshot.going > 0
                             ? tr("{amount} to go", ["amount": BackupStatus.toGo(snapshot.going, bytes: tally.toUploadBytes)],
                                  comment: "The line under Backing up on the Backup page. {amount} is how many photos and videos are still to upload, and how big, as 69 items · 403 MB.")
                             : nil,
                         working: true)
        case .upToDate:
            let line = tally.needsLook > 0 ? BackupStatus.needLook(tally.needsLook)
                : tr("{done} of {total} in Immich", ["done": tally.alreadyInImmich.formatted(), "total": tally.total.formatted()],
                     comment: "The line under Backed up on the Backup page. {done} is how many of the device's photos and videos are in Immich, {total} how many it has, as 3,520 of 3,523.")
            return Words(symbol: "checkmark.icloud", tint: .green,
                         headline: tr("Backed up", comment: "The Backup page's headline when everything on the device is in Immich."), line: line)
        case .stopped(.unreachable):
            let line = snapshot.pausedUntil.map { until in
                tr("Uploads failed several times in a row, so Verso waits rather than reading photo after photo for nothing. It tries again at {time}, and when the connection changes.",
                   ["time": until.formatted(date: .omitted, time: .shortened)],
                   comment: "The line under Waiting for Immich on the Backup page. {time} is the time of day it tries again, as 14:30.")
            } ?? tr("Uploads failed several times in a row, so Verso waits rather than reading photo after photo for nothing. It tries again soon, and when the connection changes.",
                    comment: "The line under Waiting for Immich on the Backup page, when the time it tries again is not known.")
            return Words(symbol: "icloud", tint: .secondary,
                         headline: tr("Waiting for Immich", comment: "The Backup page's headline while uploads keep failing and Verso waits before it tries again."),
                         line: line)
        case .stopped(.unauthorized):
            return Words(symbol: "exclamationmark.icloud", tint: .orange, headline: tr("Sign in again", comment: "The Backup page's headline when the Immich server no longer accepts the sign-in."),
                         line: tr("Your Immich server no longer accepts this sign-in. Sign out and in again in your account; backing up goes on from where it stopped.",
                                  comment: "The line under Sign in again on the Backup page."))
        case .stopped(.notAllowed):
            let reason = snapshot.stopReason
                ?? tr("no reason given", comment: "Filled into a sentence on the Backup page in place of the server's reason for refusing uploads, when it gave none.")
            return Words(symbol: "exclamationmark.icloud", tint: .orange,
                         headline: tr("Immich doesn't let Verso upload", comment: "The Backup page's headline when the Immich server refuses uploads."),
                         line: tr("Your Immich server refused: {reason}. An API key needs permission to upload as well as to read your library, and a proxy in front of Immich may refuse too. Sign in again with a key that has it, or try again once it is put right; backing up goes on from where it stopped.",
                                  ["reason": reason],
                                  comment: "The line under Immich doesn't let Verso upload on the Backup page. {reason} is the server's own message, in English as it gives it, as Forbidden."))
        case .stopped(.full):
            return Words(symbol: "exclamationmark.icloud", tint: .orange, headline: tr("Your server is full", comment: "The Backup page's headline when the Immich server or the account's quota has no room left."),
                         line: tr("Backing up stopped. Verso tries again each day; free space on the server, or raise your quota.",
                                  comment: "The line under Your server is full on the Backup page."))
        case .stopped(.mostGone):
            let line = snapshot.mostGone.map { mostGone in
                tr(one: "{gone} of the {count} photo Verso backed up is gone from Immich at once. That looks like a problem with the server, such as another server or account, or its storage offline, rather than deletions. Nothing changes until you answer.",
                   other: "{gone} of the {count} photos Verso backed up are gone from Immich at once. That looks like a problem with the server, such as another server or account, or its storage offline, rather than deletions. Nothing changes until you answer.",
                   count: mostGone.of, ["gone": mostGone.gone.formatted()],
                   comment: "The line under Most of your backup is gone from Immich on the Backup page. {count} is how many photos Verso backed up, {gone} how many of them are gone, as 2,900 of the 3,000.")
            }
            return Words(symbol: "exclamationmark.icloud", tint: .orange,
                         headline: tr("Most of your backup is gone from Immich", comment: "The Backup page's headline when most photos Verso backed up are suddenly gone from Immich."),
                         line: line)
        }
    }
}

/// One bar for the whole library, split by what each photo is waiting for, as iPhone Storage splits the device: In Immich
/// (green), To upload (the accent), Needs a look (orange: the person's call, also photos in another form or missing from
/// Immich), Left out (on purpose: in Immich's trash, deleted in Immich, or kept off it by the person) and To check
/// (grey). The page's On This iPhone has its parts as rows, in the same colours, so the bar needs no legend.
struct BackupBar: View {
    static let inImmich = Color.green
    static let toUpload = Color.accentColor
    static let needsYou = Color.orange
    static let leftOut = Color(.systemGray)
    static let toCheck = Color(.systemGray4)

    let tally: BackupTally

    private struct Part: Identifiable {
        var id: Int
        var count: Int
        var color: Color
    }

    private var parts: [Part] {
        let needsYou = tally.needsLook + tally.anotherForm + tally.missingFromImmich
        let leftAsIs = tally.skipped + tally.deletedInImmich + tally.inImmichTrash
        return [
            Part(id: 0, count: tally.alreadyInImmich, color: Self.inImmich),
            Part(id: 1, count: tally.toUpload, color: Self.toUpload),
            Part(id: 2, count: needsYou, color: Self.needsYou),
            Part(id: 3, count: leftAsIs, color: Self.leftOut),
            Part(id: 4, count: tally.total - tally.checked, color: Self.toCheck),
        ]
    }

    var body: some View {
        GeometryReader { geometry in
            let filled = parts.filter { $0.count > 0 }
            let gaps = CGFloat(max(0, filled.count - 1)) * 2
            HStack(spacing: 2) {
                ForEach(filled) { part in
                    Rectangle()
                        .fill(part.color)
                        .frame(width: max(3, (geometry.size.width - gaps) * CGFloat(part.count) / CGFloat(max(tally.total, 1))))
                }
            }
            .frame(width: geometry.size.width, alignment: .leading)
        }
        .frame(height: 10)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }
}

/// A list of photos in one of the page's groups, each with its thumbnail from Photos, its date and its reason, and the
/// group's actions on one photo (a swipe) or all.
struct BackupPhotosPage: View {
    enum Kind {
        case toUpload, toCheck, anotherForm, needsLook, missing, trash, deleted, skipped

        var title: String {
            switch self {
            case .toUpload:
                tr("To Upload", comment: "A row on the Backup page, and the title of its page: the photos that are still to be uploaded to Immich.")
            case .toCheck:
                tr("To Check", comment: "A row on the Backup page, and the title of its page: the photos not yet checked with Immich.")
            case .anotherForm:
                tr("In Immich in Another Form", comment: "A row on the Backup page, and the title of its page: photos Immich seems to have already, with other bytes (an export or an edit).")
            case .needsLook:
                tr("Needs a Look", comment: "A row on the Backup page, and the title of its page: photos that failed to upload for a while and need the person to decide.")
            case .missing:
                tr("Missing from Immich", comment: "A row on the Backup page, and the title of its page: photos Verso backed up that are gone from Immich without being deleted there.")
            case .trash:
                tr("In Immich's Trash", comment: "A row on the Left Out page, and the title of its page: photos deleted in Immich and still in its trash.")
            case .deleted:
                tr("Deleted in Immich", comment: "A row on the Left Out page, and the title of its page: photos deleted in Immich, which Verso does not send again.")
            case .skipped:
                tr("You Chose Not to Send", comment: "A row on the Left Out page, and the title of its page: the photos the person chose to keep out of backing up.")
            }
        }

        var states: [BackupPhotoState] {
            switch self {
            case .toUpload: [.toUpload]
            case .toCheck: [.unchecked]
            case .anotherForm: [.anotherForm]
            case .needsLook: [.needsLook]
            case .missing: [.missingFromImmich]
            case .trash: [.inImmichTrash]
            case .deleted: [.deletedInImmich]
            case .skipped: [.skipped]
            }
        }

        var explanation: String {
            switch self {
            case .toCheck:
                tr("Not checked with Immich yet. Each says what it waits for, and Verso goes on with it by itself. Don't Send keeps one on this {device} alone.",
                   ["device": DeviceWords.model],
                   comment: "The footer of the To Check page. {device} is iPhone or iPad. Don't Send is a button: use its translation.")
            case .toUpload:
                tr("What goes once you say Start, or next while backing up runs. Don't Send keeps a photo on this {device} alone, as after one you deleted in Immich long ago and kept here; it waits under You Chose Not to Send, where you can still send it.",
                   ["device": DeviceWords.model],
                   comment: "The footer of the To Upload page. {device} is iPhone or iPad. Start, Don't Send and You Chose Not to Send are a button, a button and a page: use their translations.")
            case .anotherForm:
                tr("Immich has a photo taken at the same second under the same name, with other bytes. Send one to upload it as well, or skip it.",
                   comment: "The footer of the In Immich in Another Form page.")
            case .needsLook:
                tr("Verso tried these by itself for a while and needs you: each says why. Retry tries again now; Don't Send leaves it on the phone alone, which you can change under You Chose Not to Send.",
                   comment: "The footer of the Needs a Look page. Retry, Don't Send and You Chose Not to Send are two buttons and a page: use their translations.")
            case .missing:
                tr("Verso backed these up and they are gone from Immich without being deleted there, as after a server restored from an older backup.",
                   comment: "The footer of the Missing from Immich page.")
            case .trash:
                tr("Deleted in Immich, and still in its trash for up to 30 days. Restore one in Immich to have it back; Verso doesn't upload them again, which would undo the deletion.",
                   comment: "The footer of the In Immich's Trash page.")
            case .deleted:
                tr("These were deleted in Immich. Verso never sends them again on its own.", comment: "The footer of the Deleted in Immich page.")
            case .skipped:
                tr("You chose not to send these. Send one to upload it.", comment: "The footer of the You Chose Not to Send page. Send is a button: use its translation.")
            }
        }
    }

    let services: AccountServices
    let kind: Kind
    @State private var identifiers: [String] = []
    @State private var loaded = false
    /// Select chooses several photos for one action, in the bar at the foot.
    @State private var selection = Set<String>()
    @State private var editMode: EditMode = .inactive

    private var center: BackupCenter { BackupCenter.shared }

    var body: some View {
        List(selection: $selection) {
            Section {
                ForEach(identifiers, id: \.self) { identifier in
                    BackupPhotoRowView(services: services, identifier: identifier, kind: kind)
                        .swipeActions(edge: .trailing) { actions(for: [identifier]) }
                        .contextMenu { actions(for: [identifier]) }
                }
            } footer: {
                Text(kind.explanation)
            }
        }
        .overlay {
            if loaded && identifiers.isEmpty {
                ContentUnavailableView(tr("None", comment: "Shown in place of an empty list of photos in one of the Backup page's groups."),
                                       systemImage: "checkmark.circle")
            }
        }
        .environment(\.editMode, $editMode)
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !identifiers.isEmpty && kind != .trash {
                ToolbarItem(placement: .primaryAction) {
                    Button(editMode.isEditing
                           ? tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")
                           : tr("Select", comment: "A button in a page's bar that starts choosing photos or items on the page.")) {
                        editMode = editMode.isEditing ? .inactive : .active
                        selection = []
                    }
                }
                if !editMode.isEditing {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            actions(for: identifiers, all: true)
                        } label: {
                            Label(tr("All", comment: "A menu in the bar of a page of the Backup page's photos, whose items act on every photo on the page."),
                                  systemImage: "ellipsis")
                        }
                    }
                } else if !selection.isEmpty {
                    ToolbarItemGroup(placement: .bottomBar) {
                        actions(for: Array(selection))
                            .labelStyle(.titleAndIcon)
                    }
                }
            }
        }
        .task(id: center.snapshot.tally) { await load() }
    }

    private func load() async {
        identifiers = await center.identifiers(in: kind.states, limit: 500)
        // Those an action moved to another group leave the selection with the list.
        selection.formIntersection(identifiers)
        loaded = true
    }

    @ViewBuilder
    private func actions(for chosen: [String], all: Bool = false) -> some View {
        switch kind {
        case .toUpload, .toCheck:
            dontSend(chosen, all: all)
        case .anotherForm, .skipped:
            Button(all
                   ? tr("Send All", comment: "A menu item on a page of the Backup page's photos that uploads every photo on the page.")
                   : tr("Send", comment: "A button or menu item on a page of the Backup page's photos that uploads the chosen photos."),
                   systemImage: "arrow.up.circle") { center.decide(chosen, .send) }
            if kind == .anotherForm {
                Button(all
                       ? tr("Skip All", comment: "A menu item on the In Immich in Another Form page that keeps every photo on it from being uploaded.")
                       : tr("Skip", comment: "A button or menu item on the In Immich in Another Form page that keeps the chosen photos from being uploaded."),
                       systemImage: "xmark.circle") { center.decide(chosen, .skip) }
            }
        case .needsLook:
            Button(all
                   ? tr("Retry All", comment: "A menu item on the Needs a Look page that tries to upload every photo on it again, now.")
                   : tr("Retry", comment: "A button or menu item on the Needs a Look page that tries to upload the chosen photos again, now."),
                   systemImage: "arrow.clockwise") { center.retry(chosen) }
            dontSend(chosen, all: all)
        case .missing:
            sendAgain(chosen, all: all)
            Button(all
                   ? tr("Let All Go", comment: "A menu item on the Missing from Immich page that counts every photo on it as deleted in Immich, so Verso never sends them again.")
                   : tr("Let Go", comment: "A button or menu item on the Missing from Immich page that counts the chosen photos as deleted in Immich, so Verso never sends them again."),
                   systemImage: "trash", role: .destructive) { center.decide(chosen, .letGo) }
        case .deleted:
            sendAgain(chosen, all: all)
        case .trash:
            // Uploading a photo in Immich's trash would only meet it there: it comes back by a restore in Immich.
            EmptyView()
        }
    }

    private func dontSend(_ chosen: [String], all: Bool) -> some View {
        Button(all
               ? tr("Don't Send Any", comment: "A menu item on a page of the Backup page's photos that keeps every photo on the page on the device alone, never uploaded.")
               : tr("Don't Send", comment: "A button or menu item on a page of the Backup page's photos that keeps the chosen photos on the device alone, never uploaded."),
               systemImage: "xmark.circle") { center.decide(chosen, .skip) }
    }

    private func sendAgain(_ chosen: [String], all: Bool) -> some View {
        Button(all
               ? tr("Send All Again", comment: "A menu item on a page of the Backup page's photos that uploads every photo on the page to Immich again.")
               : tr("Send Again", comment: "A button or menu item on a page of the Backup page's photos that uploads the chosen photos to Immich again."),
               systemImage: "arrow.up.circle") { center.decide(chosen, .sendAgain) }
    }
}

/// One photo in a list: its thumbnail from Photos, when it was taken, and why it is there; for one in another form, the
/// one Immich has beside it. A hidden photo shows a lock in place of its picture.
private struct BackupPhotoRowView: View {
    let services: AccountServices
    let identifier: String
    let kind: BackupPhotosPage.Kind
    @State private var hidden = false
    @State private var thumbnail: UIImage?
    @State private var immichThumbnail: CGImage?
    @State private var taken: Date?
    @State private var reason: String?

    var body: some View {
        HStack(spacing: 12) {
            picture(thumbnail.map { Image(uiImage: $0) })
            if kind == .anotherForm {
                Image(systemName: "arrow.left.arrow.right")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                picture(immichThumbnail.map { Image(decorative: $0, scale: 1) })
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(taken?.formatted(date: .abbreviated, time: .shortened)
                     ?? tr("No date", comment: "In a row of a photo on the Backup page's lists, in place of when it was taken, when the photo has no date."))
                if let reason {
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if kind == .anotherForm {
                    Text(tr("On this {device}, and in Immich", ["device": DeviceWords.model],
                            comment: "Under a photo's date on the In Immich in Another Form page, beside the device's picture and Immich's. {device} is iPhone or iPad."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task(id: identifier) { await load() }
    }

    private func picture(_ image: Image?) -> some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image { image.resizable().scaledToFill() }
            if hidden {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(tr("Hidden", comment: "The VoiceOver label of the lock shown in place of a hidden photo's picture."))
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(.rect(cornerRadius: 6))
    }

    private func load() async {
        let center = BackupCenter.shared
        switch kind {
        case .needsLook: reason = await center.reason(identifier)
        case .toCheck, .toUpload: reason = await center.waitingReason(identifier)
        default: reason = nil
        }
        guard let asset = BackupLibrary.asset(identifier) else { return }
        taken = asset.creationDate
        hidden = asset.isHidden
        guard !hidden else { return }
        thumbnail = await Self.thumbnail(asset)
        if kind == .anotherForm, let assetID = await center.anotherFormAsset(identifier) {
            immichThumbnail = await services.pipeline.thumbnail(assetID, size: .thumbnail)
        }
    }

    private static func thumbnail(_ asset: PHAsset) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        options.resizeMode = .fast
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 168, height: 168), contentMode: .aspectFill,
                                                  options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}
