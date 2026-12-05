import DeviceDiscoveryUI
import Network
import SwiftUI
import UIKit

/// Before the iPhone has set the TV up: the system's picker of the iPhones nearby with Verso's Set Up Apple TV open,
/// and the server and key the chosen one sends (`AccountAppleTVPage` on the iPhone); an iPhone that never answers is
/// given up on after a while, with a word why. Or Try the Demo, which signs in to Immich's public demo on the TV alone,
/// as the iPhone's sign-in screen has it: the one way in without an iPhone, and the way App Review sees the app.
struct TVSetUpView: View {
    @Environment(TVModel.self) private var model
    @State private var failure: String?
    @State private var connection: NWConnection?
    @State private var tryingDemo = false

    /// How long the TV waits for the iPhone chosen to answer: the person allowing it there takes a moment.
    private static let answerWait: Duration = .seconds(90)

    var body: some View {
        VStack(spacing: 32) {
            Image(systemName: "iphone.and.arrow.forward").font(.system(size: 80))
            Text(tr("Set Up Verso with Your iPhone", comment: "The title of the Apple TV's first screen, before it is signed in. Keep Verso's name.")).font(.title2)
            Text(tr("On your iPhone, open Verso, then Account, Set Up Apple TV.",
                    comment: "The line under the Apple TV's set-up title. Account and Set Up Apple TV name the iPhone app's page and button."))
                .foregroundStyle(.secondary)
            DevicePicker(.applicationService(name: "verso-tv-setup")) { endpoint in
                receive(from: endpoint)
            } label: {
                Label(tr("Set Up with iPhone", comment: "The button on the Apple TV's first screen that finds a nearby iPhone to sign in from."),
                      systemImage: "iphone")
            } fallback: {
                Text(tr("This Apple TV cannot look for iPhones.", comment: "Shown in place of the button that finds a nearby iPhone, when this Apple TV cannot."))
            } parameters: {
                .applicationService
            }
            if let failure {
                Text(failure).foregroundStyle(.orange)
            } else if let reason = model.signedOutReason {
                Text(reason).foregroundStyle(.secondary)
            }
            VStack(spacing: 16) {
                Button {
                    tryDemo()
                } label: {
                    if tryingDemo {
                        ProgressView()
                    } else {
                        Label(tr("Try the Demo", comment: "The button on the Apple TV's first screen that signs in to Immich's public demo server."),
                              systemImage: "play.circle")
                    }
                }
                .disabled(tryingDemo)
                Text(tr("Immich's public demo, shared by everyone who tries Immich.", comment: "The line under Try the Demo on the Apple TV, and the start of the Account group's footer when signed in to the demo."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 24)
        }
    }

    private func tryDemo() {
        guard !tryingDemo else { return }
        tryingDemo = true
        failure = nil
        Task {
            do {
                try await model.tryDemo()
            } catch ImmichError.demoClosed {
                failure = ImmichError.demoClosed.localizedDescription
            } catch {
                failure = tr("The demo could not be reached: {error}", ["error": error.localizedDescription],
                             comment: "Shown on the Apple TV's first screen when Try the Demo failed. {error} is the system's or the server's reason.")
            }
            tryingDemo = false
        }
    }

    private func receive(from endpoint: NWEndpoint) {
        let connection = NWConnection(to: endpoint, using: .applicationService)
        self.connection = connection
        failure = nil
        connection.start(queue: .main)
        // The TV's name first, which the iPhone asks the person about.
        let hello = (try? JSONEncoder().encode(["name": UIDevice.current.name])) ?? Data()
        connection.send(content: hello, completion: .contentProcessed { _ in })
        // An iPhone that never answers (Verso there is from before it knew how, or the person left it) is let go.
        Task { @MainActor in
            try? await Task.sleep(for: Self.answerWait)
            guard self.connection === connection else { return }
            self.connection = nil
            connection.cancel()
            failure = tr("The iPhone did not answer. Open Verso on it, then Account, Set Up Apple TV, and try again.",
                         comment: "Shown on the Apple TV's first screen when the chosen iPhone gave no answer in time. Account and Set Up Apple TV name the iPhone app's page and button.")
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, _, error in
            Task { @MainActor in
                // Given up on already: its cancelling ends this receive too.
                guard self.connection === connection else { return }
                self.connection = nil
                defer { connection.cancel() }
                let fields = data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
                if fields?["refused"] != nil {
                    failure = tr("The iPhone did not allow it.", comment: "Shown on the Apple TV when the person refused the request on the iPhone.")
                    return
                }
                guard let fields, let server = fields["server"], let key = fields["key"] else {
                    failure = error.map {
                        tr("The iPhone did not send the sign-in: {error}", ["error": $0.localizedDescription],
                           comment: "Shown on the Apple TV's first screen when the iPhone could not be reached. {error} is the system's reason.")
                    } ?? tr("The iPhone did not send the sign-in.", comment: "Shown on the Apple TV's first screen when the iPhone answered without the server and key.")
                    return
                }
                model.signIn(TVAccount(server: server, key: key))
            }
        }
    }
}
