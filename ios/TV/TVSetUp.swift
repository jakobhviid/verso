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
            Text("Set Up Verso with Your iPhone").font(.title2)
            Text("On your iPhone, open Verso, then Account, Set Up Apple TV.").foregroundStyle(.secondary)
            DevicePicker(.applicationService(name: "verso-tv-setup")) { endpoint in
                receive(from: endpoint)
            } label: {
                Label("Set Up with iPhone", systemImage: "iphone")
            } fallback: {
                Text("This Apple TV cannot look for iPhones.")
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
                        Label("Try the Demo", systemImage: "play.circle")
                    }
                }
                .disabled(tryingDemo)
                Text("Immich's public demo, shared by everyone who tries Immich.")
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
            } catch {
                failure = String(localized: "The demo could not be reached: \(error.localizedDescription)")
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
            failure = String(localized: "The iPhone did not answer. Open Verso on it, then Account, Set Up Apple TV, and try again.")
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, _, error in
            Task { @MainActor in
                // Given up on already: its cancelling ends this receive too.
                guard self.connection === connection else { return }
                self.connection = nil
                defer { connection.cancel() }
                let fields = data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
                if fields?["refused"] != nil {
                    failure = String(localized: "The iPhone did not allow it.")
                    return
                }
                guard let fields, let server = fields["server"], let key = fields["key"] else {
                    failure = String(localized: "The iPhone did not send the sign-in\(error.map { ": \($0.localizedDescription)" } ?? ".")")
                    return
                }
                model.signIn(TVAccount(server: server, key: key))
            }
        }
    }
}
