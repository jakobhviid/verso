// What a person reads when the core did not do what was asked (ARCHITECTURE.md, "Translations"): the bridge's kinds
// (`BridgeError`), worded here in the person's language, as the core holds no translation. Only what a kind carries in
// the server's or the system's own words (a connection's failure, the server's reason) is quoted, inside a sentence of
// Verso's. The bindings leave uniffi's own description out (shared/verso-bridge/uniffi.toml), which names the Swift
// case and its fields.

import Foundation

extension BridgeError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .NotAuthenticated:
            tr("The server did not accept the sign-in; sign in again.", comment: "An error when the Immich server turned down the saved sign-in, shown on Verso Drive's page in Settings, in Finder and in the app.")
        case .ServerUnreachable(let reason) where reason.isEmpty:
            tr("The server did not answer in time.", comment: "An error when the Immich server did not answer within Verso's time limit, shown in the app, on Verso Drive's page in Settings and in Finder.")
        case .ServerUnreachable(let reason):
            tr("The server could not be reached: {reason}", ["reason": reason], comment: "An error when the Immich server did not answer, shown on Verso Drive's page in Settings, in Finder and in the app. {reason} is the system's own explanation, often in English.")
        case .Busy:
            tr("The Immich server is busy; try again in a moment.", comment: "An error when the Immich server answered that it is overloaded or failing for now, after Verso tried again a few times.")
        case .NoSuchItem:
            tr("Immich no longer has it, or this sign-in cannot see it.", comment: "An error when a photo, album or other item is gone from the Immich server, or the signed-in account cannot see it.")
        case .AnchorExpired:
            tr("Finder asked for changes the app no longer has; it reads the library again.", comment: "Verso Drive's state after Finder asked for changes older than Verso keeps; Verso Drive then reads the whole library again, which is harmless.")
        case .Cancelled:
            tr("Cancelled.", comment: "Verso Drive's state after an operation was cancelled, by Finder or the person.")
        case .NotPermitted(let permission?):
            tr("This sign-in may not do that in Immich (it needs the permission {permission}).", ["permission": permission], comment: "An error when the signed-in account, or its API key, lacks a permission on the Immich server. {permission} is Immich's name for it, as asset.upload, and stays as it is.")
        case .NotPermitted(nil):
            tr("This sign-in may not do that in Immich.", comment: "An error when the signed-in account, or its API key, lacks a permission on the Immich server.")
        case .LocalFile(let reason):
            tr("A file on this device could not be read or written: {reason}", ["reason": reason], comment: "An error when a file or folder on this Mac, iPhone, iPad or Apple TV could not be read or written, as when its disk is full. {reason} is the system's own explanation, in English, often with the file's path.")
        case .Failed(let detail):
            tr("Something went wrong: {detail}", ["detail": detail], comment: "An error when something unexpected went wrong talking to Immich or with a file. {detail} is a technical detail, in English, as the server, the system or Verso's core gave it.")
        case .Refused(let status, let message) where message.isEmpty:
            tr("Immich turned it down (HTTP {status}).", ["status": status], comment: "An error when the Immich server refused a request without saying why. {status} is the HTTP status code, as 409.")
        case .Refused(_, let message):
            tr("Immich says: {reason}", ["reason": message], comment: "An error when the Immich server refused a request with a reason of its own. {reason} is the server's own words, in English, as \"Crop action must be the first edit action\".")
        case .UntrustedCertificate(let certificate) where certificate.trusted != nil:
            tr("The server's certificate is not the one trusted for it.", comment: "An error when the Immich server presented another certificate (what proves it is the server) than the one trusted for it before; Verso asks whether to trust the new one.")
        case .UntrustedCertificate:
            tr("The server's certificate is not trusted.", comment: "An error when the Immich server's certificate (what proves it is the server) is not one this device trusts; Verso asks whether to trust it.")
        case .SignIn(let refusal):
            refusal.said
        case .NotUploaded(let refusal):
            refusal.said
        }
    }
}

extension SignInRefusal {
    /// Why signing in did not go on, as a person reads it.
    var said: String {
        switch self {
        case .address(let detail):
            tr("That address cannot be used: {detail}", ["detail": detail], comment: "An error at sign-in when what was typed as the server's address cannot be used at all. {detail} is why, in English from the network library, as \"invalid URL\".")
        case .tooOld(let version, let minimum):
            tr("This server runs Immich {version}. Verso needs {minimum} or later.", ["version": version, "minimum": minimum], comment: "An error at sign-in when the server runs an Immich too old for Verso. {version} is the server's version, as v1.140.0; {minimum} the oldest Verso works with, as v3.2.0.")
        case .otherAttempt:
            tr("That sign-in belongs to another attempt. Please sign in again.", comment: "An error when the web browser came back with a sign-in that is not the one Verso is waiting for (one started before the latest).")
        case .providerRefused(let code, let description?):
            tr("The sign-in was refused: {description} ({code})", ["description": description, "code": code], comment: "An error when the server's sign-in page (its identity provider) turned the sign-in down, or it was cancelled there. {description} is the provider's own explanation and {code} its code, as access_denied, both as it gave them.")
        case .providerRefused(let code, nil):
            tr("The sign-in was refused ({code})", ["code": code], comment: "An error when the server's sign-in page (its identity provider) turned the sign-in down, or it was cancelled there, without saying why. {code} is the provider's code, as access_denied.")
        case .wrongPassword:
            tr("Wrong email or password.", comment: "An error at sign-in when the server turned the email and password down.")
        case .noPasswords:
            tr("This server does not allow signing in with a password.", comment: "An error at sign-in when the server takes no passwords at all (its password sign-in is switched off), only its own sign-in page (single sign-on) or an API key.")
        case .keyRefused:
            tr("The server did not accept this API key.", comment: "An error at sign-in when the server turned the API key down.")
        }
    }
}

extension UploadRefusal {
    /// Why Verso Drive does not upload a file or folder, as Finder shows it.
    var said: String {
        switch self {
        case .onlyInUpload:
            tr("Only the Upload folder takes new files; every other folder is a view of the library.", comment: "Finder's error when a file or folder is added to Verso Drive anywhere but its Upload folder.")
        case .hiddenFolder:
            tr("Hidden folders are not uploaded.", comment: "Finder's error when a hidden folder (its name begins with a dot) is copied into Verso Drive's Upload folder.")
        case .notMedia(let name):
            tr("{name} is not a photo or video Immich takes.", ["name": name], comment: "Finder's error when a file copied into Verso Drive's Upload folder is not a photo or video. {name} is the file's name, as notes.txt.")
        case .notWhole(let name):
            tr("{name} is not whole: its copy may have been cut short.", ["name": name], comment: "Finder's error when a file copied into Verso Drive's Upload folder ends early, as a copy cut short does. {name} is the file's name, as IMG_1234.jpg.")
        case .trashedDuplicate:
            tr("Immich has this file in its trash, and this sign-in may not restore it (asset.delete). Restore it in Immich.", comment: "Finder's error when a file copied into Verso Drive is in Immich's trash already and the sign-in may not take it back out. asset.delete is Immich's name for the permission, and stays as it is.")
        case .rejected(let reason):
            tr("Immich refused the file ({reason}).", ["reason": reason], comment: "Finder's error when the Immich server turned a file copied into Verso Drive down. {reason} is the server's own word for why, in English, as unsupported-format.")
        }
    }
}
