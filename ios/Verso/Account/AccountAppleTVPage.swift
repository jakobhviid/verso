import LocalAuthentication
import Network
import SwiftUI

/// Set Up Apple TV (ARCHITECTURE.md, "Verso on the Apple TV"): while Verso is open and signed in, the iPhone can be
/// found by Verso on an Apple TV nearby, through Apple's DeviceDiscoveryUI, and a tap on the notification iOS shows for
/// the TV's request opens Verso, already listening (AppleTVSetup.shared, which the window starts). The TV that connects
/// says its name, and Verso opens this page wherever it was and asks here whether to set it up: only on Allow does the
/// iPhone make the TV a key of its own, allowed to read only, named after the TV, and send it with the server's
/// address. The person never sees the key. The TVs set up are listed by their names, each with Forget, which deletes
/// its key and so signs it out, and Forget All where there are several; each asks first.
///
/// A TV with the Locked Folder on in its Settings asks the same way each time it opens the folder: here the person
/// allows it, with Face ID where the PIN is kept behind it (LockedFolderFaceID) or with the PIN typed, and the iPhone
/// makes the TV a session of its own for an hour, unlocks it with the PIN, and sends the session's token alone; the TV
/// never learns the PIN, and ends the session as it leaves the folder. The TVs with the folder open are listed, each
/// with Lock, which ends its session.
///
/// A TV turning Manage Photos on asks the same way: on Allow and Face ID (or the passcode), as it gives the TV the
/// right to change the library, the iPhone makes it a second key, allowed to change and delete photos alone, beside
/// its read-only key. The TV is then listed with "Can change photos" and Read Only, which deletes that key; taking the
/// right away asks nothing.
struct AccountAppleTVPage: View {
    let services: AccountServices
    private let setup = AppleTVSetup.shared
    @State private var forgetting: AppleTVSetup.TV?
    @State private var forgettingAll = false
    @State private var pin = ""

    var body: some View {
        Form {
            Section {
                Label(tr("On the Apple TV, open Verso and choose Set Up with iPhone, then this iPhone.",
                         comment: "The first line of the Set Up Apple TV page: how to start. Set Up with iPhone is the name of the button on the Apple TV's sign-in screen."),
                      systemImage: "appletv")
                switch setup.state {
                case .waiting:
                    Label(tr("Waiting for the Apple TV…", comment: "On the Set Up Apple TV page while no Apple TV has asked yet."),
                          systemImage: "antenna.radiowaves.left.and.right")
                        .foregroundStyle(.secondary)
                case .done:
                    Label(tr("The Apple TV is set up.", comment: "On the Set Up Apple TV page once an Apple TV is signed in."),
                          systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed(let reason):
                    Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            } footer: {
                Text(tr("The Apple TV gets a key of its own that may only view your library: never change, delete or share it. The Locked Folder opens there only from this iPhone, each time.",
                         comment: "The footer of the first group on the Set Up Apple TV page."))
            }
            Section {
                if !setup.listed {
                    ProgressView()
                } else if setup.tvs.isEmpty {
                    Text(tr("None yet", comment: "On the Set Up Apple TV page when no Apple TV is set up yet.")).foregroundStyle(.secondary)
                }
                ForEach(setup.tvs) { tv in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: tv.name)
                            if let since = tv.since {
                                Text(tr("Set up {date}", ["date": since.formatted(date: .long, time: .omitted)],
                                         comment: "Under an Apple TV's name on the Set Up Apple TV page. {date} is the day it was set up, as March 4, 2026."))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            if tv.changeKeyID != nil {
                                Text(tr("Can change photos", comment: "Under an Apple TV's name on the Set Up Apple TV page when Manage Photos is on for it: it may favorite, archive and delete photos."))
                                    .font(.subheadline)
                                    .foregroundStyle(.orange)
                            }
                        }
                        Spacer()
                        if setup.removing.contains(tv.id) {
                            ProgressView()
                        } else {
                            if tv.changeKeyID != nil, tv.changeKeyID != tv.id {
                                Button(tr("Read Only", comment: "A button beside an Apple TV that may change photos: takes that right away, so it may only view the library.")) { Task { await setup.readOnly(tv, client: services.client) } }
                                    .buttonStyle(.borderless)
                            }
                            Button(tr("Forget", comment: "A button beside an Apple TV, or in the question before it, that signs it out by deleting its key in Immich."), role: .destructive) {
                                forgetting = tv
                            }
                                .buttonStyle(.borderless)
                        }
                    }
                }
                if setup.tvs.count > 1 {
                    Button(tr("Forget All", comment: "A button on the Set Up Apple TV page, and in the question before it, that signs every Apple TV set up out."), role: .destructive) {
                        forgettingAll = true
                    }
                }
                if let error = setup.error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            } header: {
                Text(tr("Set Up", comment: "A group's title on the Set Up Apple TV page, over the Apple TVs set up from this account."))
            } footer: {
                Text(tr("Forgetting an Apple TV signs it out: its key is deleted in Immich. It can be set up again.",
                         comment: "The footer of the list of Apple TVs set up, on the Set Up Apple TV page."))
            }
            if !setup.openFolders.isEmpty {
                Section {
                    ForEach(setup.openFolders) { tv in
                        HStack {
                            Text(verbatim: tv.name)
                            Spacer()
                            if setup.removing.contains(tv.id) {
                                ProgressView()
                            } else {
                                Button(tr("Lock", comment: "A button beside an Apple TV with the Locked Folder open that locks the folder there.")) { Task { await setup.lock(tv, client: services.client) } }
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                } header: {
                    Text(tr("Locked Folder Open", comment: "A group's title on the Set Up Apple TV page, over the Apple TVs that have the Locked Folder open now."))
                } footer: {
                    Text(tr("Each locks as the Apple TV leaves the Locked Folder, and within the hour by itself. Lock reaches the Apple TV within a minute.",
                             comment: "The footer of the Apple TVs with the Locked Folder open. Lock is the name of the button beside each."))
                }
            }
        }
        .animation(.default, value: setup.tvs.map(\.id))
        .navigationTitle(String("Apple TV"))
        .confirmationDialog(forgetting.map {
                                tr("Forget “{name}”?", ["name": $0.name],
                                   comment: "The title of the question asked before forgetting an Apple TV. {name} is the Apple TV's name, as Living Room.")
                            } ?? "",
                            isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }),
                            titleVisibility: .visible, presenting: forgetting) { tv in
            Button(tr("Forget", comment: "A button beside an Apple TV, or in the question before it, that signs it out by deleting its key in Immich."), role: .destructive) {
                Task { await setup.forget([tv], client: services.client) }
            }
        } message: { _ in
            Text(tr("It is signed out, and can be set up again.", comment: "The message of the question asked before forgetting an Apple TV."))
        }
        .confirmationDialog(tr("Forget all Apple TVs?", comment: "The title of the question asked before forgetting every Apple TV set up."),
                            isPresented: $forgettingAll, titleVisibility: .visible) {
            Button(tr("Forget All", comment: "A button on the Set Up Apple TV page, and in the question before it, that signs every Apple TV set up out."), role: .destructive) {
                Task { await setup.forget(setup.tvs, client: services.client) }
            }
        } message: {
            Text(tr("Each is signed out, and can be set up again.", comment: "The message of the question asked before forgetting every Apple TV set up."))
        }
        .refreshable { await setup.list(client: services.client) }
        .alert(setup.askingLockedFolder.map {
                   tr("Show the Locked Folder on “{name}”?", ["name": $0],
                      comment: "The title of the question when an Apple TV asks to open the Locked Folder. {name} is the Apple TV's name, as Living Room.")
               } ?? "",
               isPresented: Binding(get: { setup.askingLockedFolder != nil },
                                    set: { if !$0 { setup.answerLockedFolder(false, typed: nil); pin = "" } })) {
            if !setup.lockedFolderKept {
                SecureField(tr("Locked Folder PIN", comment: "The field in the question from an Apple TV where the Locked Folder's PIN is typed."), text: $pin)
                    .keyboardType(.numberPad)
            }
            Button(tr("Allow", comment: "The button in a question from an Apple TV that lets it do what it asks.")) {
                let typed = setup.lockedFolderKept ? nil : pin
                pin = ""
                setup.answerLockedFolder(true, typed: typed)
            }
            Button(tr("Don't Allow", comment: "The button in a question from an Apple TV that turns down what it asks."), role: .cancel) {
                pin = ""
                setup.answerLockedFolder(false, typed: nil)
            }
        } message: {
            Text(setup.lockedFolderKept
                 ? tr("Face ID unlocks it there for this visit. It locks as the Apple TV leaves it.",
                      comment: "The message of the question when an Apple TV asks to open the Locked Folder, where Face ID gives the PIN kept on this device.")
                 : tr("Your PIN unlocks it there for this visit, and the Apple TV never learns it. It locks as the Apple TV leaves it.",
                      comment: "The message of the question when an Apple TV asks to open the Locked Folder, above the field for its PIN."))
        }
        .alert(setup.askingChanges.map {
                   tr("Let “{name}” change your photos?", ["name": $0],
                      comment: "The title of the question when an Apple TV asks to change photos (Manage Photos). {name} is the Apple TV's name, as Living Room.")
               } ?? "",
               isPresented: Binding(get: { setup.askingChanges != nil },
                                    set: { if !$0 { setup.answerChanges(false) } })) {
            Button(tr("Allow", comment: "The button in a question from an Apple TV that lets it do what it asks.")) { setup.answerChanges(true) }
            Button(tr("Don't Allow", comment: "The button in a question from an Apple TV that turns down what it asks."), role: .cancel) { setup.answerChanges(false) }
        } message: {
            Text(tr("From a long press, it can favorite, archive and delete photos, add them to albums, and move them to the Locked Folder. Turn it off on the Apple TV, or choose Read Only here.",
                     comment: "The message of the question when an Apple TV asks to change photos. Read Only is the name of the button beside the Apple TV on this page."))
        }
        .alert(setup.asking.map {
                   tr("Set Up “{name}”?", ["name": $0],
                      comment: "The title of the question when an Apple TV asks to be set up. {name} is the Apple TV's name, as Living Room.")
               } ?? "", isPresented: Binding(
            get: { setup.asking != nil }, set: { if !$0 { setup.answer(false) } })) {
            Button(tr("Allow", comment: "The button in a question from an Apple TV that lets it do what it asks.")) { setup.answer(true) }
            Button(tr("Don't Allow", comment: "The button in a question from an Apple TV that turns down what it asks."), role: .cancel) { setup.answer(false) }
        } message: {
            Text(tr("This Apple TV gets a key of its own that may only view your library.", comment: "The message of the question when an Apple TV asks to be set up."))
        }
        .onAppear {
            setup.pagesOnScreen += 1
            setup.start(services: services)
        }
        .onDisappear { setup.pagesOnScreen -= 1 }
        .task { await setup.list(client: services.client) }
    }
}

/// The iPhone's side of setting up an Apple TV: an application service the TV finds, and one key per TV.
@MainActor @Observable
final class AppleTVSetup {
    enum State: Equatable { case waiting, done, failed(String) }

    /// An Apple TV set up from this account: its key in Immich, named after it.
    struct TV: Identifiable, Equatable {
        let id: String
        let name: String
        let since: Date?
        /// Its second key, which may change photos, where Manage Photos is on.
        var changeKeyID: String?
    }

    /// The service the TV browses for (both Info.plists' `NSApplicationServices`).
    nonisolated static let service = "verso-tv-setup"
    /// The name of the TVs' keys in Immich, by which the page lists them.
    nonisolated static let keyName = "Verso on Apple TV"
    /// What a TV's key may do: view, nothing else (Immich's permissions).
    /// The name of the TVs' second keys, which Manage Photos makes.
    nonisolated static let changeKeyName = "Verso on Apple TV, changes"
    /// What that key may do: change photos (favorite, archive, the Locked Folder), add them to albums and delete them,
    /// nothing else.
    nonisolated static let changePermissions = ["asset.update", "asset.delete", "albumAsset.create"]
    nonisolated static let permissions = ["asset.read", "asset.view", "asset.download", "album.read", "person.read",
                                          "memory.read", "map.read", "partner.read", "tag.read", "stack.read",
                                          "user.read", "userPreference.read", "server.about"]

    /// How long a session made for a TV's Locked Folder lasts at most; the TV ends it sooner, as it leaves the folder.
    nonisolated static let lockedFolderDuration = 60 * 60

    private(set) var state = State.waiting
    /// The TVs set up, by their keys, once read.
    private(set) var tvs: [TV] = []
    /// The TVs with the Locked Folder open, by the sessions made for them.
    private(set) var openFolders: [TV] = []
    private(set) var listed = false
    /// The TVs whose keys are being deleted.
    private(set) var removing: Set<String> = []
    /// What went wrong reading or forgetting them.
    private(set) var error: String?
    /// The TV waiting for the person's answer, by the name it gave.
    private(set) var asking: String?
    /// The TV asking to show the Locked Folder, by the name it gave.
    private(set) var askingLockedFolder: String?
    /// The TV asking to change photos (Manage Photos), by the name it gave.
    private(set) var askingChanges: String?
    /// The PIN is kept behind Face ID for the account, so allowing the TV's Locked Folder asks for Face ID, not the
    /// PIN.
    private(set) var lockedFolderKept = false
    private var listener: NWListener?
    private var waiting: (connection: NWConnection, name: String, client: ImmichClient)?
    /// The signed-in account's client, which a TV's key is made through.
    private var client: ImmichClient?
    /// The account the Locked Folder's PIN is kept for behind Face ID.
    private var lockedFolderKey: String?

    /// The app's one listener, which the window starts while signed in and starts again as the app comes back to the
    /// front, as iOS stops a listener in the background: a tap on the notification for a TV's request must find it.
    static let shared = AppleTVSetup()
    /// The Apple TV page opens over the window in front when a TV asks while no Apple TV page is on screen.
    var pageShown = false
    @ObservationIgnored private(set) weak var pageWindow: AnyObject?
    /// The window in front, which the app tells (VersoApp), as this knows no UIKit.
    @ObservationIgnored var frontWindow: () -> AnyObject? = { nil }
    /// How many Apple TV pages are on screen: the account sheet's, or the one a TV's request opened.
    @ObservationIgnored var pagesOnScreen = 0

    func start(services: AccountServices) {
        client = services.client
        lockedFolderKey = LockedFolderFaceID.key(services)
        guard listener == nil else { return }
        do {
            let listener = try NWListener(service: NWListener.Service(applicationService: Self.service), using: .applicationService)
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.serve(connection) }
            }
            // Gone in the background, or failed: the next start makes another.
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                switch state {
                case .failed, .cancelled:
                    Task { @MainActor in if let self, self.listener === listener { self.listener = nil } }
                default: break
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            state = .failed(tr("The Apple TV cannot find this iPhone: {error}", ["error": error.localizedDescription],
                               comment: "On the Set Up Apple TV page when this device cannot be found by an Apple TV nearby. {error} is the system's reason, in its own words."))
        }
    }

    /// Signed out: no TV can be set up until signed in again.
    func stop() {
        listener?.cancel()
        listener = nil
        client = nil
        lockedFolderKey = nil
    }

    /// A TV connected: it says its name first, and what it asks for (`purpose`: to be set up, or `lockedFolder`, with
    /// the server it is signed in to), and the person is asked about it by that name, on the Apple TV page, which opens
    /// in front where none is on screen. A second TV while one waits is turned away, and so is any on Immich's demo,
    /// where Verso makes no keys, as it is everyone's. The Locked Folder is turned down, with the reason, for a TV of
    /// another server and for an iPhone signed in with an API key, which cannot unlock a session.
    private func serve(_ connection: NWConnection) {
        guard waiting == nil, let client else { return connection.cancel() }
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, _, _ in
            Task { @MainActor in
                guard let self else { return connection.cancel() }
                let fields = data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
                let name = fields["name"].flatMap { $0.isEmpty ? nil : $0 } ?? "Apple TV"  // Untranslated: the product's name
                if self.pagesOnScreen == 0 {
                    self.pageWindow = self.frontWindow()
                    self.pageShown = true
                }
                if BackupCenter.isPublicDemo(client.serverURL) {
                    self.send(["refused": "true"], over: connection)
                    self.state = .failed(tr("Immich's demo server is everyone's, so Verso sets up no Apple TV on it. Sign in to your own server to set one up.",
                                            comment: "On the Set Up Apple TV page when an Apple TV asks while this device is signed in to Immich's public demo."))
                    return
                }
                self.waiting = (connection, name, client)
                if fields["purpose"] == "changes" {
                    if fields["server"].flatMap(URL.init(string:)).map(Self.sameServer(client.serverURL)) != true {
                        self.refuse(tr("This iPhone is signed in to another server than the Apple TV.",
                                   comment: "Why an Apple TV's request is turned down, on this page and on the Apple TV: the two are signed in to different Immich servers."))
                    } else {
                        self.askingChanges = name
                    }
                    return
                }
                guard fields["purpose"] == "lockedFolder" else {
                    self.asking = name
                    return
                }
                if !client.exploreSupportsLockedFolder {
                    self.refuse(tr("Sign in on this iPhone with email and password, or with single sign-on, to open the Locked Folder on the Apple TV.",
                                   comment: "Why an Apple TV cannot open the Locked Folder, on this page and on the Apple TV: this device signed in with an API key, which cannot unlock it."))
                } else if fields["server"].flatMap(URL.init(string:)).map(Self.sameServer(client.serverURL)) != true {
                    self.refuse(tr("This iPhone is signed in to another server than the Apple TV.",
                                   comment: "Why an Apple TV's request is turned down, on this page and on the Apple TV: the two are signed in to different Immich servers."))
                } else {
                    self.lockedFolderKept = LockedFolderFaceID.canUnlock(self.lockedFolderKey)
                    self.askingLockedFolder = name
                }
            }
        }
    }

    /// The person's answer: Allow makes the key and sends it; Don't Allow tells the TV and closes.
    func answer(_ allowed: Bool) {
        guard let (connection, name, client) = waiting else { return }
        waiting = nil
        asking = nil
        guard allowed else {
            send(["refused": "true"], over: connection)
            return
        }
        Task {
            do {
                let key = try await client.createAccountKey(name: "\(Self.keyName) (\(name))", permissions: Self.permissions)
                send(["server": client.serverURL.absoluteString, "key": key.secret], over: connection)
                state = .done
                await list(client: client)
            } catch {
                connection.cancel()
                state = .failed(tr("The Apple TV's key could not be made: {error}", ["error": error.localizedDescription],
                                   comment: "On the Set Up Apple TV page when the Immich server does not make the Apple TV's key. {error} is the system's reason, in its own words."))
            }
        }
    }

    /// The Locked Folder for the TV waiting: Face ID gives the kept PIN, or the PIN is typed; the iPhone makes the TV a
    /// session of its own, unlocks it with the PIN through the TV's token, and sends that token alone. A PIN typed and
    /// taken is kept behind Face ID, as the Locked Folder keeps it here.
    func answerLockedFolder(_ allowed: Bool, typed: String?) {
        guard let (connection, name, client) = waiting, askingLockedFolder != nil else { return }
        askingLockedFolder = nil
        guard allowed else { return refuse(nil) }
        waiting = nil
        let key = lockedFolderKey, epoch = LockedFolderFaceID.epoch
        Task {
            var code = typed.flatMap { $0.isEmpty ? nil : $0 }
            // The one face this asks for: the PIN gives the TV access. Taking it away again asks for none.
            if code == nil, let key,
               case .pin(let kept) = await LockedFolderFaceID.pin(for: key, reason: tr("Show the Locked Folder on “{name}”", ["name": name],
                                                                                      comment: "Why Face ID is asked for, when an Apple TV asks to open the Locked Folder. {name} is the Apple TV's name, as Living Room.")) {
                code = kept
            }
            guard let code else {
                send(["refused": "true"], over: connection)
                state = .failed(tr("The Locked Folder was not opened on “{name}”: Face ID or the PIN is needed each time.", ["name": name],
                                   comment: "On the Set Up Apple TV page when Face ID failed or the PIN was not typed. {name} is the Apple TV's name, as Living Room."))
                return
            }
            do {
                let device = try await client.createAccountDevice(type: "\(Self.keyName) (\(name))", os: "tvOS",
                                                                  duration: Self.lockedFolderDuration)
                let tv = ImmichClient(serverURL: client.serverURL, apiURL: client.apiURL, credential: .accessToken(device.token))
                do {
                    try await tv.exploreUnlock(code, setup: false)
                } catch {
                    try? await tv.endOwnSession()
                    if LockedFolderFaceID.rejectsPIN(error), typed == nil, let key { LockedFolderFaceID.forget(key) }
                    throw error
                }
                if typed != nil, let key { try? LockedFolderFaceID.save(code, for: key, since: epoch) }
                send(["token": device.token], over: connection)
                state = .waiting
                await list(client: client)
            } catch {
                send(["refused": "true"], over: connection)
                state = .failed(tr("The Locked Folder could not be opened on “{name}”: {error}", ["name": name, "error": error.localizedDescription],
                                   comment: "On the Set Up Apple TV page when the Locked Folder could not be opened for an Apple TV. {name} is the Apple TV's name, as Living Room. {error} is the system's reason, in its own words."))
            }
        }
    }

    /// Manage Photos for the TV waiting: Allow, then Face ID or the passcode, as it gives the TV the right to change
    /// the library; then the TV's second key, allowed to change and delete photos alone.
    func answerChanges(_ allowed: Bool) {
        guard let (connection, name, client) = waiting, askingChanges != nil else { return }
        askingChanges = nil
        guard allowed else { return refuse(nil) }
        waiting = nil
        Task {
            let reason = tr("Let “{name}” change your photos", ["name": name],
                            comment: "Why Face ID or the passcode is asked for, when an Apple TV asks to change photos. {name} is the Apple TV's name, as Living Room.")
            guard (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true else {
                send(["refused": "true"], over: connection)
                state = .failed(tr("“{name}” was not allowed to change photos: Face ID or the passcode is needed.", ["name": name],
                                   comment: "On the Set Up Apple TV page when Face ID or the passcode failed. {name} is the Apple TV's name, as Living Room."))
                return
            }
            do {
                let key = try await client.createAccountKey(name: "\(Self.changeKeyName) (\(name))", permissions: Self.changePermissions)
                send(["changeKey": key.secret], over: connection)
                state = .waiting
                await list(client: client)
            } catch {
                send(["refused": "true"], over: connection)
                state = .failed(tr("“{name}” could not be allowed to change photos: {error}", ["name": name, "error": error.localizedDescription],
                                   comment: "On the Set Up Apple TV page when the Immich server does not make the Apple TV's second key. {name} is the Apple TV's name, as Living Room. {error} is the system's reason, in its own words."))
            }
        }
    }

    /// Takes a TV's right to change photos away: its second key is deleted, and asks nothing.
    func readOnly(_ tv: TV, client: ImmichClient) async {
        guard let changeKeyID = tv.changeKeyID else { return }
        error = nil
        removing.insert(tv.id)
        do {
            try await client.deleteAccountKey(changeKeyID)
            if let index = tvs.firstIndex(where: { $0.id == tv.id }) { tvs[index].changeKeyID = nil }
        } catch {
            self.error = tr("“{name}” could not be made read-only: {error}", ["name": tv.name, "error": error.localizedDescription],
                            comment: "On the Set Up Apple TV page when Read Only failed. {name} is the Apple TV's name, as Living Room. {error} is the system's reason, in its own words.")
        }
        removing.remove(tv.id)
    }

    /// Turns the waiting TV down, telling it why where there is a reason, which the page says too.
    private func refuse(_ reason: String?) {
        guard let (connection, _, _) = waiting else { return }
        waiting = nil
        var fields = ["refused": "true"]
        if let reason {
            fields["reason"] = reason
            state = .failed(reason)
        }
        send(fields, over: connection)
    }

    /// The same server, however its address ends.
    nonisolated private static func sameServer(_ ours: URL) -> (URL) -> Bool {
        { theirs in
            let trimmed = { (url: URL) in url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased() }
            return trimmed(ours) == trimmed(theirs)
        }
    }

    /// Ends a TV's Locked Folder session; the TV shows the folder locked at its next request.
    func lock(_ tv: TV, client: ImmichClient) async {
        error = nil
        removing.insert(tv.id)
        do {
            try await client.deleteAccountDevice(tv.id)
            openFolders.removeAll { $0.id == tv.id }
        } catch ImmichError.http(let status, _) where status == 400 || status == 404 {
            // Ended already, by the TV leaving the folder or by the server at the hour: Immich answers 400 for it.
            openFolders.removeAll { $0.id == tv.id }
        } catch {
            self.error = tr("The Locked Folder on “{name}” could not be locked: {error}", ["name": tv.name, "error": error.localizedDescription],
                            comment: "On the Set Up Apple TV page when Lock failed. {name} is the Apple TV's name, as Living Room. {error} is the system's reason, in its own words.")
        }
        removing.remove(tv.id)
    }

    private func send(_ fields: [String: String], over connection: NWConnection) {
        guard let payload = try? JSONEncoder().encode(fields) else { return connection.cancel() }
        connection.send(content: payload, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
    }

    /// The TV a key was made for, by the name it was made with under `prefix`; nil for another key.
    nonisolated private static func tvName(_ keyName: String, prefix: String) -> String? {
        if keyName == prefix { return "Apple TV" }  // Untranslated: the product's name
        guard keyName.hasPrefix(prefix + " ("), keyName.hasSuffix(")") else { return nil }
        return String(keyName.dropFirst(prefix.count + 2).dropLast())
    }

    /// The TVs' keys, by the name they were made with, the newest first, each with its second key where Manage Photos
    /// made one; a second key whose TV's own is gone is listed alone, to be forgotten.
    func list(client: ImmichClient) async {
        do {
            let keys = try await client.accountKeys()
            var changeKeys: [String: String] = [:]
            for key in keys { if let name = Self.tvName(key.name, prefix: Self.changeKeyName) { changeKeys[name] = key.id } }
            var found = keys.compactMap { key -> TV? in
                guard let name = Self.tvName(key.name, prefix: Self.keyName) else { return nil }
                return TV(id: key.id, name: name, since: key.createdAt.flatMap(ImmichDate.parse), changeKeyID: changeKeys.removeValue(forKey: name))
            }
            for key in keys where changeKeys.values.contains(key.id) {
                found.append(TV(id: key.id, name: Self.tvName(key.name, prefix: Self.changeKeyName) ?? key.name,
                                 since: key.createdAt.flatMap(ImmichDate.parse), changeKeyID: key.id))
            }
            tvs = found.sorted { ($0.since ?? .distantPast) > ($1.since ?? .distantPast) }
            error = nil
        } catch {
            self.error = tr("The Apple TVs could not be read: {error}", ["error": error.localizedDescription],
                            comment: "On the Set Up Apple TV page when the list of Apple TVs set up cannot be read from the server. {error} is the system's reason, in its own words.")
        }
        listed = true
        // The sessions made for the TVs' Locked Folder, still open; an API key's sign-in may not list sessions.
        let devices = (try? await client.accountDevices()) ?? []
        openFolders = devices.compactMap { device in
            guard device.deviceType.hasPrefix(Self.keyName + " ("), device.deviceType.hasSuffix(")") else { return nil }
            return TV(id: device.id, name: String(device.deviceType.dropFirst(Self.keyName.count + 2).dropLast()),
                      since: ImmichDate.parse(device.updatedAt))
        }
    }

    /// Deletes the TVs' keys, which signs them out; each row goes once its key is gone.
    func forget(_ chosen: [TV], client: ImmichClient) async {
        error = nil
        removing.formUnion(chosen.map(\.id))
        for tv in chosen {
            do {
                if let changeKeyID = tv.changeKeyID, changeKeyID != tv.id { try await client.deleteAccountKey(changeKeyID) }
                try await client.deleteAccountKey(tv.id)
                tvs.removeAll { $0.id == tv.id }
            } catch {
                self.error = tr("“{name}” could not be forgotten: {error}", ["name": tv.name, "error": error.localizedDescription],
                                comment: "On the Set Up Apple TV page when Forget failed. {name} is the Apple TV's name, as Living Room. {error} is the system's reason, in its own words.")
            }
            removing.remove(tv.id)
        }
        state = .waiting
    }
}
