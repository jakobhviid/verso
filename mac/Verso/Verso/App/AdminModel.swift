import Foundation
import Observation

@MainActor @Observable
final class AdminModel {
    enum Section: String, CaseIterable, Identifiable {
        case overview = "Server", queues = "Jobs", users = "Users", libraries = "External Libraries", settings = "Server Settings"
        var title: String {
            switch self {
            case .overview: tr("Server", comment: "The section of the server's administration that shows the Immich server's statistics, storage and version.")
            case .queues: tr("Jobs", comment: "The section of the server's administration that lists Immich's background jobs (thumbnails, face detection and the like).")
            case .users: tr("Users", comment: "The section of the server's administration that lists the server's user accounts.")
            case .libraries: tr("External Libraries", comment: "The section of the server's administration that lists Immich's External Libraries (Immich's name for folders on the server it reads photos from).")
            case .settings: tr("Server Settings", comment: "The section of the server's administration that shows the Immich server's own settings.")
            }
        }
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .overview: "server.rack"
            case .queues: "list.bullet.rectangle"
            case .users: "person.2"
            case .libraries: "externaldrive"
            case .settings: "gearshape"
            }
        }
    }
    let session: AccountServices
    var section: Section = .overview
    var unavailable: Set<Section> = []
    var authorized = true
    var busy = false
    var isPolling = false
    var pollingError: String?
    private var refreshTask: Task<Void, Never>?
    private var lastAccessCheck: Date?
    let client: ImmichClient
    var error: String?
    var users: [AdminUser] = []
    var libraries: [AdminLibrary] = []
    var queues: [AdminQueue] = []
    var overview: [String: AdminValue] = [:]
    var settings: AdminValue?
    var featureFlags: AdminValue?
    var notice: String?

    init(session: AccountServices) {
        self.session = session
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = ["User-Agent": ImmichClient.userAgent]
        configuration.timeoutIntervalForRequest = 30
        client = ImmichClient(serverURL: session.client.serverURL, apiURL: session.client.apiURL,
                              credential: session.client.credential, session: ServerTrust.session(configuration))
    }

    func checkAccess() async throws {
        guard session.user?.isAdmin == true else { authorized = false; throw ImmichError.http(403, tr("Administrator access is required.", comment: "An error in the server's administration when the signed-in account is not an Immich administrator.")) }
        if let lastAccessCheck, Date().timeIntervalSince(lastAccessCheck) < 60 { return }
        let user = try await client.currentUser()
        guard user.isAdmin == true else {
            authorized = false
            users = []; libraries = []; queues = []; overview = [:]; settings = nil
            throw ImmichError.http(403, tr("Administrator access is required.", comment: "An error in the server's administration when the signed-in account is not an Immich administrator."))
        }
        lastAccessCheck = Date()
    }

    func refresh(polling: Bool = false) async {
        let target = section
        while let refreshTask {
            await refreshTask.value
            if target != section { return }
        }
        guard !busy, authorized, !unavailable.contains(target), !Task.isCancelled else { return }
        if polling && pollingError != nil { return }
        isPolling = true
        refreshTask = Task {
            defer { isPolling = false; refreshTask = nil }
            await load(target, polling: polling)
        }
        if let refreshTask {
            await withTaskCancellationHandler {
                await refreshTask.value
            } onCancel: {
                refreshTask.cancel()
            }
        }
    }

    private func load(_ target: Section, polling: Bool) async {
        do {
            try await checkAccess()
            switch target {
            case .overview:
                for (title, path) in [("Statistics", "server/statistics"), ("Storage", "server/storage"), // Untranslated: keys; AdminWindow titles them
                                      ("Version", "server/version"), ("Version Check", "server/version-check")] {
                    do { overview[title] = try await client.get(path) }
                    catch ImmichError.http(404, _) { overview.removeValue(forKey: title) }
                }
            case .queues:
                if featureFlags == nil { featureFlags = try await client.get("server/features") }
                queues = try await client.adminQueues()
            case .users: users = try await client.adminUsers()
            case .libraries:
                libraries = try await client.adminLibraries()
                users = try await client.adminUsers()
            case .settings: settings = try await client.get("system-config")
            }
            pollingError = nil
        } catch ImmichError.http(404, _) {
            unavailable.insert(target)
        } catch {
            if polling {
                if !(error is CancellationError) && (error as? URLError)?.code != .cancelled {
                    pollingError = tr("Automatic refresh stopped: {error} Use Refresh to retry.", ["error": error.localizedDescription], comment: "Shown in the server's administration when refreshing its figures by itself failed. {error} is the error's own sentence; Refresh is the name of the button that refreshes.")
                }
            } else { report(error) }
        }
    }

    func perform(_ operation: () async throws -> Void) async -> Bool {
        guard authorized else { error = tr("Administrator access is required.", comment: "An error in the server's administration when the signed-in account is not an Immich administrator."); return false }
        guard !busy else { error = tr("Another operation is running. Please try again.", comment: "An error in the server's administration when an action is asked for while another is still running."); return false }
        busy = true
        error = nil
        await refreshTask?.value
        do {
            try await checkAccess()
            try await operation()
            busy = false
            await refresh()
            return true
        } catch {
            busy = false
            report(error)
            return false
        }
    }

    func canStart(_ queue: AdminQueue) -> Bool {
        let flag = ["smartSearch": "smartSearch", "duplicateDetection": "duplicateDetection",
                    "faceDetection": "facialRecognition", "facialRecognition": "facialRecognition",
                    "sidecar": "sidecar", "ocr": "ocr"][queue.name]
        return queue.canStart && (flag.map { featureFlags?[$0]?.boolValue == true } ?? true)
    }

    private func report(_ error: Error) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        self.error = error.localizedDescription
        session.handle(error)
    }
}
