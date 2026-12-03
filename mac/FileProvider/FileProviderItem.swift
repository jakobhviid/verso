// One item as the system sees it, made from the bridge's `Item`, and the translations between the two sides.

import FileProvider
import os
import UniformTypeIdentifiers

/// The apps Finder's Show in Another App… offers, as the app last kept them (`OfferedApps`): read as the extension starts,
/// and again as an enumeration starts, since the app has the system read the items again once they change.
enum CurrentOffers {
    private static let offers = OSAllocatedUnfairLock(initialState: OfferedApps.load())

    static var value: OfferedApps { offers.withLock { $0 } }

    /// Whether Finder offers Open in Immich and Copy Immich Link (`web.links`), read with the offers.
    private static let webLinks = OSAllocatedUnfairLock(initialState: webLinksEnabled(config: AppGroup.configText))

    static var offersWebLinks: Bool { webLinks.withLock { $0 } }

    static func reload() {
        let loaded = OfferedApps.load()
        offers.withLock { $0 = loaded }
        let enabled = webLinksEnabled(config: AppGroup.configText)
        webLinks.withLock { $0 = enabled }
    }
}

final class FileProviderItem: NSObject, NSFileProviderItem {
    private let item: Item
    /// Whether Finder offers Show in Another App… on it.
    private let showInAnother: Bool
    /// Whether Finder offers Open in Immich and Copy Immich Link on it: it has a web address, and they are on.
    private let showsWebLink: Bool

    init(_ item: Item) {
        self.item = item
        showsWebLink = item.hasWebLink && CurrentOffers.offersWebLinks
        let offers = CurrentOffers.value
        let kind = item.hasWebLink ? itemKind(identifier: item.identifier) : nil
        showInAnother = !offers.apps(for: kind).isEmpty
    }

    var itemIdentifier: NSFileProviderItemIdentifier { NSFileProviderItemIdentifier(bridged: item.identifier) }
    var parentItemIdentifier: NSFileProviderItemIdentifier { NSFileProviderItemIdentifier(bridged: item.parentIdentifier) }
    var filename: String { item.name }

    /// `CACHEDIR.TAG`, which keeps backup tools that honour it (restic, borg, Arq) out of the drive, hidden in Finder
    /// as any hidden file is; the tools still find it. Not the root alone: the tag is one name wherever it is.
    var fileSystemFlags: NSFileProviderFileSystemFlags {
        var flags: NSFileProviderFileSystemFlags = item.isFolder ? [.userReadable, .userExecutable] : [.userReadable]
        if capabilities.contains(.allowsAddingSubItems) { flags.insert(.userWritable) }
        if !item.isFolder, item.name == "CACHEDIR.TAG" { flags.insert(.hidden) }
        return flags
    }

    var contentType: UTType {
        if item.isFolder { return .folder }
        return UTType(filenameExtension: (item.name as NSString).pathExtension) ?? .data
    }

    /// Read-only, as on Linux; the Upload folder and the folders copied into it also take new files, and a copied
    /// folder may be deleted, with a file in it that did not upload.
    var capabilities: NSFileProviderItemCapabilities {
        guard item.isFolder else { return [.allowsReading] }
        guard item.acceptsNewFiles else { return [.allowsReading, .allowsContentEnumerating] }
        let adding: NSFileProviderItemCapabilities = [.allowsReading, .allowsContentEnumerating, .allowsAddingSubItems]
        return item.identifier.hasPrefix("upload-folder|") ? adding.union(.allowsDeleting) : adding
    }

    /// Downloaded when read, and evictable: Finder offers "Remove Download" on a file or a whole folder, which frees
    /// the downloaded copy, never the Asset. The policy replaces macOS 11's eviction capability. iOS has only the
    /// policy that also drops a downloaded copy once the server's original changes, which is its default.
    #if os(macOS)
    var contentPolicy: NSFileProviderContentPolicy { .downloadLazily }
    #else
    var contentPolicy: NSFileProviderContentPolicy { .downloadLazilyAndEvictOnRemoteUpdate }
    #endif

    var documentSize: NSNumber? { item.size.map { NSNumber(value: $0) } }
    var creationDate: Date? { item.taken }
    var contentModificationDate: Date? { item.taken }

    /// What Finder's actions are offered by (the activation rules in Info.plist): `hasWebLink`, for Open in Immich and
    /// Copy Immich Link, unless `web.links` is off; `showInAnother`, for Show in Another App….
    var userInfo: [AnyHashable: Any]? {
        ["hasWebLink": showsWebLink, "showInAnother": showInAnother]
    }

    /// The system keeps an item's details until its version changes: the Show in marker is part of it, so they
    /// follow the apps installed once the app has the system read the items again.
    var itemVersion: NSFileProviderItemVersion {
        let markers = (showInAnother ? "|another" : "")
            + (item.hasWebLink && !showsWebLink ? "|no-web-links" : "")
        return NSFileProviderItemVersion(contentVersion: Data(item.contentVersion.utf8),
                                         metadataVersion: Data((item.version + markers).utf8))
    }
}

extension NSFileProviderItemIdentifier {
    /// The identifier as the bridge knows it: the root container's is `root`.
    var bridged: String { self == .rootContainer ? "root" : rawValue }

    init(bridged: String) {
        self = bridged == "root" ? .rootContainer : NSFileProviderItemIdentifier(bridged)
    }
}

extension Error {
    /// The error in the system's terms, so Finder shows the right thing and tries again where it can.
    var forSystem: Error {
        if self is CancellationError { return CocoaError(.userCancelled) }
        guard let error = self as? BridgeError else { return self }
        switch error {
        case .NotAuthenticated:
            return NSFileProviderError(.notAuthenticated)
        case .ServerUnreachable, .Busy, .UntrustedCertificate:
            // A refused certificate: nothing reaches the server until the person decides in the app.
            return NSFileProviderError(.serverUnreachable)
        case .NoSuchItem:
            return NSFileProviderError(.noSuchItem)
        case .AnchorExpired:
            return NSFileProviderError(.syncAnchorExpired)
        case .Cancelled:
            return CocoaError(.userCancelled)
        case .NotPermitted:
            return CocoaError(.fileReadNoPermission, userInfo: [NSLocalizedDescriptionKey: error.localizedDescription])
        case .LocalFile, .Failed, .Refused, .SignIn, .NotUploaded:
            return NSError(domain: NSFileProviderErrorDomain, code: NSFileProviderError.Code.cannotSynchronize.rawValue,
                           userInfo: [NSLocalizedDescriptionKey: error.localizedDescription])
        }
    }
}
