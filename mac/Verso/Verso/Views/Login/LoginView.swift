import AuthenticationServices
import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    private enum Step { case server, credentials(ImmichClient, SignInOptions, ServerVersion?) }
    private enum Method: String, CaseIterable {
        case password = "Email & Password", apiKey = "API Key" // Untranslated: identifiers; the titles are below
        var title: String {
            switch self {
            case .password: tr("Email & Password", comment: "In the sign-in window, the choice of signing in with the account's email address and password.")
            case .apiKey: tr("API Key", comment: "The placeholder of the sign-in window's field for an Immich API key; also the choice of signing in with one.")
            }
        }
    }

    @State private var step = Step.server
    private var isServerStep: Bool { if case .server = step { true } else { false } }
    #if DEBUG
    @State private var serverText = AccountStore.lastServer ?? "https://demo.immich.app"
    #else
    @State private var serverText = AccountStore.lastServer ?? ""
    #endif
    @State private var email = ""
    @State private var password = ""
    @State private var apiKey = ""
    @State private var method = Method.password
    /// The server's single sign-on button text, when it offers OAuth.
    @State private var oauthButton: String?
    @State private var isWorking = false
    /// Try the Demo is signing in: its button shows the work, not Continue.
    @State private var tryingDemo = false
    @State private var errorMessage: String?
    /// The question about the server's certificate, when the Mac does not trust it (ARCHITECTURE.md, "A certificate of
    /// the server's own"): Trust This Certificate trusts it for that server and checks the server again.
    @State private var certificateQuestion: CertificateQuestion?
    @FocusState private var focused: Field?

    private enum Field { case server, email, password, apiKey }

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 96, height: 96)
                Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Verso") // Untranslated: the app's name
                    .font(.largeTitle.weight(.semibold))
                Text(subtitle)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Group {
                switch step {
                case .server: serverForm
                case .credentials(let client, let features, let version):
                    credentialsForm(client: client, features: features, version: version)
                }
            }
            .frame(width: 340)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
                    .frame(maxWidth: 380)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        // The server step gives way to the sign-in step, and errors fade in, rather than the form jumping.
        .animation(.smooth(duration: 0.3), value: isServerStep)
        .animation(.smooth(duration: 0.25), value: errorMessage)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(isWorking)
        .onAppear { focused = .server }
        .sheet(item: $certificateQuestion) { question in
            CertificateQuestionSheet(question: question) {
                ServerTrust.trust(question.sha256, for: question.server)
                connect()
            }
        }
    }

    private var subtitle: String {
        switch step {
        case .server: tr("Enter the address of your Immich server.", comment: "Under the title of the sign-in window, at its first step.")
        case .credentials(let client, _, _): tr("Sign in to {server}", ["server": client.serverURL.host() ?? client.serverURL.absoluteString], comment: "Under the title of the sign-in window, once the server is found. {server} is the server's address, as photos.example.org.")
        }
    }

    private var serverForm: some View {
        VStack(spacing: 14) {
            TextField(tr("Server", comment: "The label of the sign-in window's field for the Immich server's address."), text: $serverText, prompt: Text(verbatim: "https://photos.example.com"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .focused($focused, equals: .server)
                .onSubmit(connect)
            primaryButton(tr("Continue", comment: "A button that goes on to the next step."), action: connect)
                .disabled(serverText.trimmingCharacters(in: .whitespaces).isEmpty)
            demoOffer
        }
    }

    /// What Verso needs, and a way to look around without it, as the iPhone's welcome has them.
    private var demoOffer: some View {
        VStack(spacing: 10) {
            Text(tr("Verso shows the photos on an Immich server: one you run yourself, or one from a hosting provider. No server yet? Try Verso on Immich's public demo.", comment: "In the sign-in window, above Try the Demo: what Verso needs, for someone without a server."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: tryDemo) {
                ZStack {
                    Label(tr("Try the Demo", comment: "A button in the sign-in window that signs in to Immich's public demo server, to look around."), systemImage: "play.circle").opacity(tryingDemo ? 0 : 1)
                    if tryingDemo { ProgressView().controlSize(.small) }
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
        }
        .padding(.top, 10)
    }

    private func credentialsForm(client: ImmichClient, features: SignInOptions, version: ServerVersion?) -> some View {
        let passkey = features.offersPasskey(apiURL: client.apiURL, version: version)
        return VStack(spacing: 14) {
            if let oauthButton {
                Button { signInWithBrowser(client) } label: {
                    Label(oauthButton, systemImage: "person.badge.key")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            if passkey {
                Button { signInWithPasskey(client) } label: {
                    Label(tr("Sign In with a Passkey", comment: "A button in the sign-in window that signs in with a passkey made for the Immich server, on the server's own page."), systemImage: "person.badge.key.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            if oauthButton != nil || passkey {
                HStack {
                    VStack { Divider() }
                    Text(tr("or", comment: "In the sign-in window, between the button that signs in with the server's own sign-in page and the fields for an email and password or an API key.")).font(.caption).foregroundStyle(.secondary)
                    VStack { Divider() }
                }
            }

            if features.passwordLogin {
                Picker(tr("Method", comment: "The label of the sign-in window's choice between an email and password and an API key. Hidden, read by VoiceOver."), selection: $method.animation(.smooth(duration: 0.25))) {
                    ForEach(Method.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if method == .password && features.passwordLogin {
                TextField(tr("Email", comment: "The placeholder of the sign-in window's field for the account's email address."), text: $email)
                    .textContentType(.username)
                    .focused($focused, equals: .email)
                    .onSubmit { focused = .password }
                SecureField(tr("Password", comment: "The placeholder of the sign-in window's field for the account's password."), text: $password)
                    .textContentType(.password)
                    .focused($focused, equals: .password)
                    .onSubmit { signIn(client) }
            } else {
                SecureField(tr("API Key", comment: "The placeholder of the sign-in window's field for an Immich API key; also the choice of signing in with one."), text: $apiKey)
                    .focused($focused, equals: .apiKey)
                    .onSubmit { signIn(client) }
                Text(tr("Create an API key in Immich under Account Settings → API Keys.", comment: "In the sign-in window, under the API key field. Account Settings and API Keys are the names of pages in Immich's web app."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            primaryButton(tr("Sign In", comment: "The button that signs in to the server with what was typed above it.")) { signIn(client) }

            HStack {
                Button(tr("Change Server", comment: "A link-style button in the sign-in window that goes back to typing another server's address.")) {
                    errorMessage = nil
                    step = .server
                }
                .buttonStyle(.link)
                Spacer()
                if let version {
                    Text(verbatim: "Immich \(version.description)")
                        .foregroundStyle(version.isSupported ? Color.secondary : Color.orange)
                        .help(version.isSupported ? "" : tr("This server is older than Immich 3.2 and may not work correctly.", comment: "The tooltip of the server's version in the sign-in window, when the server is older than Verso supports."))
                }
            }
            .font(.caption)
        }
        .textFieldStyle(.roundedBorder)
        .controlSize(.large)
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Text(title).opacity(isWorking && !tryingDemo ? 0 : 1)
                if isWorking && !tryingDemo { ProgressView().controlSize(.small) }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
    }

    private func connect() {
        run {
            let client = try await ImmichClient.discover(serverText)
            async let options = client.signInOptions()
            async let version = try? client.serverVersion()
            let offered = await options
            oauthButton = offered.oauthButton
            method = offered.passwordLogin ? .password : .apiKey
            step = .credentials(client, offered, await version)
            focused = offered.passwordLogin ? .email : .apiKey
        }
    }

    private func signIn(_ client: ImmichClient) {
        run {
            let credential: Credential
            if method == .password {
                credential = .accessToken(try await client.login(email: email.trimmingCharacters(in: .whitespaces), password: password))
            } else {
                credential = .apiKey(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            try await app.signIn(client: client, credential: credential)
        }
    }

    /// Immich's public demo, with the sign-in Immich publishes for it on its own sign-in page.
    private static let demo = (server: "https://demo.immich.app", email: "demo@immich.app", password: "demo")

    /// Signs in to the demo straight away, its server found and its account signed in as Continue and a password do.
    private func tryDemo() {
        tryingDemo = true
        run {
            defer { tryingDemo = false }
            let client = try await ImmichClient.discover(Self.demo.server)
            let token = try await client.demoSession(email: Self.demo.email, password: Self.demo.password)
            try await app.signIn(client: client, credential: .accessToken(token))
        }
    }

    /// Single sign-on in a web authentication session, which ends at the redirect URI Immich's mobile app uses.
    private func signInWithBrowser(_ client: ImmichClient) {
        run {
            let attempt = try OAuthAttempt()
            let address = try await client.oauthAuthorize(attempt)
            let redirect: URL
            do {
                redirect = try await webAuthenticationSession.authenticate(
                    using: address, callbackURLScheme: OAuthAttempt.callbackScheme, preferredBrowserSession: nil)
            } catch ASWebAuthenticationSessionError.canceledLogin {
                return
            }
            let response = try await client.oauthCallback(redirect, attempt)
            try await app.signIn(client: client, credential: .accessToken(response.accessToken))
        }
    }

    /// A passkey on the server's own page (Immich v4), in a web authentication session that ends at the redirect
    /// Immich's mobile app uses for it, with a one-time code only this attempt's verifier exchanges.
    private func signInWithPasskey(_ client: ImmichClient) {
        run {
            let attempt = try PasskeyAttempt()
            guard let page = attempt.page(apiURL: client.apiURL) else { throw OAuthError.invalidProviderURL }
            let redirect: URL
            do {
                redirect = try await webAuthenticationSession.authenticate(
                    using: page, callbackURLScheme: OAuthAttempt.callbackScheme, preferredBrowserSession: nil)
            } catch ASWebAuthenticationSessionError.canceledLogin {
                return
            }
            guard let code = try attempt.code(in: redirect) else { return }
            let response = try await client.exchangeAuthCode(code, attempt)
            try await app.signIn(client: client, credential: .accessToken(response.accessToken))
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        errorMessage = nil
        isWorking = true
        Task {
            do {
                try await work()
            } catch let refused as ServerTrust.Refused {
                // Nothing was sent to the server; the person decides whether to trust its certificate.
                certificateQuestion = CertificateQuestion(refused)
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}
