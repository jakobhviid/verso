// The Locked Folder on iOS, opened from Utilities in Collections: unlocked with Immich's PIN, and once the PIN is kept
// in the Keychain behind Face ID (LockedFolderFaceID), with Face ID, which the page asks for as it opens. As on the Mac
// (ExploreLockedView), its photos show in a session of their own whose media skips the disk cache, and it locks on
// leaving the page, on Lock, when Verso goes to the background, on signing out, and when the server's unlock expires;
// locking discards that session with its media and files.

import SwiftUI

struct CollectionsLockedFolderPage: View {
    let session: LibrarySession
    @Environment(\.scenePhase) private var scenePhase
    /// False once the page is taken off the navigation stack; a photo opened over it leaves it true.
    @Environment(\.isPresented) private var isPresented
    @State private var status: ExploreAuthStatus?
    @State private var unlocked: LibrarySession?
    @State private var pin = ""
    @State private var confirmation = ""
    @State private var error: String?
    @State private var busy = false
    /// Each unlock attempt's mark: locking or leaving makes a running attempt stale.
    @State private var generation = UUID()
    @State private var expiryTask: Task<Void, Never>?
    /// A PIN is kept behind Face ID for this account (LockedFolderFaceID), read as the page opens and after each unlock.
    @State private var faceIDKept = false

    /// The account the PIN is kept for: the server and the user.
    private var faceIDKey: String? { LockedFolderFaceID.key(session.services) }
    private var settingUp: Bool { status?.pinCode == false }

    var body: some View {
        Group {
            if !session.client.exploreSupportsLockedFolder {
                ContentUnavailableView(tr("Session Login Required",
                                          comment: "The title of the Locked Folder page when Verso is signed in with an API key, which cannot open it."),
                                       systemImage: "lock",
                                       description: Text(tr("Sign in with email and password, or with single sign-on, to use Locked Folder. API keys cannot unlock a session.",
                                                            comment: "The message of the Locked Folder page when Verso is signed in with an API key. Keep Locked Folder as Immich's name for it.")))
            } else if let unlocked {
                AssetGridPage(session: unlocked, source: .locked,
                              title: tr("Locked Folder",
                                        comment: "A page or row with Immich's Locked Folder: photos kept apart behind a PIN."))
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(tr("Lock",
                                      comment: "A button in the Locked Folder's bar that locks it again and hides its photos."),
                                   systemImage: "lock.fill") { lock() }
                        }
                    }
            } else {
                pinForm
            }
        }
        .navigationTitle(tr("Locked Folder",
                            comment: "A page or row with Immich's Locked Folder: photos kept apart behind a PIN."))
        .task {
            session.lockFolder = { lock() }
            guard session.client.exploreSupportsLockedFolder else { return }
            do {
                status = try await Self.uncached(session.client) { try await $0.exploreAuth() }
                faceIDKept = status?.pinCode == true && LockedFolderFaceID.canUnlock(faceIDKey)
                if faceIDKept { await unlockWithFaceID() }
            } catch {
                session.handle(error)
                self.error = error.localizedDescription
            }
        }
        // Leaving the page locks it; a photo opened full screen over it does not.
        .onChange(of: isPresented) { _, presented in
            if !presented { leave() }
        }
        .onDisappear {
            if !isPresented { leave() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { lock() }
        }
        .alert(tr("Locked Folder",
                  comment: "The title of an alert that shows what went wrong opening or keeping open the Locked Folder."),
               isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(tr("OK", comment: "A button that closes a message after it has been read.")) {}
        } message: {
            Text(error ?? "")
        }
    }

    /// Setting the PIN up, or unlocking with it.
    private var pinForm: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text(settingUp
                         ? tr("Set Up Locked Folder",
                              comment: "The heading of the Locked Folder page before a PIN is chosen for it, above the PIN fields.")
                         : tr("Unlock Locked Folder",
                              comment: "The heading of the Locked Folder page above the field for its PIN."))
                        .font(.title2.bold())
                    Text(lockHint)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                SecureField(tr("Six-digit PIN",
                               comment: "The placeholder of the field for the Locked Folder's PIN of six digits."),
                            text: $pin)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                if settingUp {
                    SecureField(tr("Confirm PIN",
                                   comment: "The placeholder of the field where a new Locked Folder PIN is typed again, to be sure of it."),
                                text: $confirmation)
                        .keyboardType(.numberPad)
                }
            }
            Section {
                Button(settingUp
                       ? tr("Set PIN and Unlock",
                            comment: "The button under the PIN fields that keeps the new Locked Folder PIN and opens the Locked Folder.")
                       : tr("Unlock",
                            comment: "The button under the PIN field that opens the Locked Folder with the PIN typed.")) {
                    let code = pin
                    Task { await unlock(code, typed: true) }
                }
                .disabled(!pinIsComplete || busy || status == nil)
                if faceIDKept, let name = LockedFolderFaceID.biometryName {
                    Button(tr("Unlock with {biometry}", ["biometry": name],
                              comment: "A button on the Locked Folder page that opens it with the PIN kept on the device. {biometry} is Face ID, Touch ID or Optic ID.")) {
                        Task { await unlockWithFaceID() }
                    }
                        .disabled(busy)
                }
            }
        }
    }

    /// Says once that the PIN typed is kept behind Face ID, while it is on and nothing is kept yet.
    private var lockHint: String {
        if !faceIDKept, LockedFolderFaceID.isEnabled, let name = LockedFolderFaceID.biometryName {
            return tr("Locks when you leave the Locked Folder or Verso. Once you type the PIN, {biometry} unlocks it on this {device}.",
                      ["biometry": name, "device": UIDevice.current.model],
                      comment: "Under the Locked Folder page's heading, before a PIN is kept. {biometry} is Face ID, Touch ID or Optic ID; {device} is iPhone or iPad.")
        }
        return tr("Locks when you leave the Locked Folder or Verso.",
                  comment: "Under the Locked Folder page's heading, above the field for its PIN.")
    }

    private var pinIsComplete: Bool {
        pin.range(of: "^[0-9]{6}$", options: .regularExpression) != nil && (!settingUp || pin == confirmation)
    }

    /// Status, unlock and lock requests skip the URL cache, so a stale status is never reused.
    static func uncached<Value>(_ account: ImmichClient, _ request: (ImmichClient) async throws -> Value) async throws -> Value {
        let client = account.explorePrivateClient()
        defer { client.session.finishTasksAndInvalidate() }
        return try await request(client)
    }

    /// Face ID gives the kept PIN; cancelled, the PIN field is there.
    private func unlockWithFaceID() async {
        guard let key = faceIDKey, !busy else { return }
        switch await LockedFolderFaceID.pin(for: key) {
        case .pin(let code): await unlock(code, typed: false)
        case .unavailable: faceIDKept = false
        case .cancelled: break
        }
    }

    /// Unlocks with the PIN; one typed that the server takes is kept behind Face ID.
    private func unlock(_ code: String, typed: Bool) async {
        guard !busy else { return }
        busy = true
        let attempt = generation, account = session.client, services = session.services, key = faceIDKey
        let epoch = LockedFolderFaceID.epoch
        defer { busy = false; pin = ""; confirmation = "" }
        do {
            let setup = settingUp
            let status = try await Self.uncached(account) { client in
                try await client.exploreUnlock(code, setup: setup)
                return try await client.exploreAuth()
            }
            guard attempt == generation, session.services === services else {
                Self.relock(account)
                return
            }
            self.status = status
            guard status.isElevated else {
                throw ImmichError.http(403, tr("The server did not unlock this session.",
                                               comment: "An alert's message when the server took the Locked Folder PIN but did not open the Locked Folder."))
            }
            if typed, let key {
                do { try LockedFolderFaceID.save(code, for: key, since: epoch) }
                catch { self.error = error.localizedDescription }
                faceIDKept = LockedFolderFaceID.canUnlock(key)
            }
            let media = LockedFolderMedia(account: account)
            media.onRequestFailed = { Task { await verify() } }
            unlocked = LibrarySession(services: services, lockedFolder: media)
            scheduleCheck(status.pinExpiresAt)
        } catch {
            guard attempt == generation else { return }
            // A PIN the server turns down is not kept for Face ID.
            if LockedFolderFaceID.rejectsPIN(error), let key {
                LockedFolderFaceID.forget(key)
                faceIDKept = false
            }
            session.handle(error)
            self.error = error.localizedDescription
        }
    }

    /// The server extends an unlock while it is used, so it is asked again just after it would have expired.
    private func scheduleCheck(_ expiry: String?) {
        expiryTask?.cancel()
        let date = expiry.flatMap(ImmichDate.parse) ?? Date().addingTimeInterval(15 * 60)
        expiryTask = Task {
            do { try await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow) + 2)) } catch { return }
            await verify()
        }
    }

    /// Locks unless the server still has the session unlocked; also after a Locked Folder request failed.
    private func verify() async {
        guard let media = unlocked?.lockedFolder else { return }
        do {
            let status = try await media.client.exploreAuth()
            guard unlocked?.lockedFolder === media else { return }
            if status.isElevated {
                scheduleCheck(status.pinExpiresAt)
            } else {
                lock()
                error = tr("Locked Folder access expired. Unlock again to continue.",
                           comment: "An alert's message when the server closed the Locked Folder after a while; it is locked again.")
            }
        } catch {
            guard unlocked?.lockedFolder === media else { return }
            lock()
            self.error = tr("Could not verify Locked Folder access. Unlock again to continue.",
                            comment: "An alert's message when Verso could not ask the server whether the Locked Folder is still open; it is locked.")
        }
    }

    private func leave() {
        session.lockFolder = {}
        lock()
    }

    /// Drops the unlocked session's grid, cached images and files, and locks the server's session.
    private func lock() {
        generation = UUID()
        pin = ""
        confirmation = ""
        expiryTask?.cancel()
        expiryTask = nil
        guard let locked = unlocked else { return }
        unlocked = nil
        locked.endSession()
        locked.lockedFolder?.discard()
        Self.relock(locked.services.client)
    }

    /// Locks the server's session with the account's client, in a task of its own, as the page may be gone.
    static func relock(_ account: ImmichClient) {
        Task { try? await uncached(account) { try await $0.exploreLock() } }
    }
}
