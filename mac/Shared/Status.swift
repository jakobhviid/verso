// What the extension last saw of the server, kept in the App Group for the app's status page
// (ARCHITECTURE.md, "Verso Drive on the Mac", "Two processes"): a file outlives the extension, which the system
// stops when idle.

import Foundation

struct Status: Codable {
    var online: Bool
    /// Why the server could not be reached, when it could not.
    var problem: String?
    /// Immich's version, as `v3.3.5`, once known.
    var version: String?
    var checked: Date

    static var file: URL { AppGroup.container.appendingPathComponent("status.json") }

    static func load() -> Status? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Status.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Status.file, options: .atomic)
    }
}

/// An error as a person reads it.
func describe(_ error: Error) -> String {
    switch error as? BridgeError {
    case .NotAuthenticated?:
        return tr("The server did not accept the sign-in; sign in again.", comment: "Verso Drive's state when the Immich server turned down the saved sign-in, shown on Verso Drive's page in Settings and in Finder.")
    case .ServerUnreachable(let message)?:
        return tr("The server could not be reached: {reason}", ["reason": message], comment: "Verso Drive's state when the Immich server did not answer, shown on Verso Drive's page in Settings and in Finder. {reason} is the system's own explanation, often in English.")
    case .NoSuchItem?:
        return tr("No Immich server answers at this address.", comment: "Verso Drive's state when the saved server address does not lead to an Immich server.")
    case .AnchorExpired?:
        return tr("Finder asked for changes the app no longer has; it reads the library again.", comment: "Verso Drive's state after Finder asked for changes older than Verso keeps; Verso Drive then reads the whole library again, which is harmless.")
    case .Cancelled?:
        return tr("Cancelled.", comment: "Verso Drive's state after an operation was cancelled, by Finder or the person.")
    case .NotPermitted(let message)?, .Failed(let message)?, .Refused(_, let message)?, .UntrustedCertificate(let message, _)?:
        return message
    case nil:
        return error.localizedDescription
    }
}
