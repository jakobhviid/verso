import Foundation

// DTOs for the subset of the Immich API this app uses.
// As the official OpenAPI spec has them (server v3.3.x). Fields that are
// missing on older servers are optional so decoding stays tolerant.

/// A string Immich answers empty up to v4 and `null` from v5 (a person's or user's name, a session's device): both
/// read as empty, as does a missing one.
@propertyWrapper
struct NullAsEmpty: Decodable, Sendable, Hashable {
    var wrappedValue: String
    init(wrappedValue: String) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        wrappedValue = value.decodeNil() ? "" : try value.decode(String.self)
    }
}

extension KeyedDecodingContainer {
    func decode(_ type: NullAsEmpty.Type, forKey key: Key) throws -> NullAsEmpty {
        try decodeIfPresent(type, forKey: key) ?? NullAsEmpty(wrappedValue: "")
    }
}

struct ServerVersion: Decodable, Sendable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int

    var description: String { "\(major).\(minor).\(patch)" }
    /// Verso supports Immich 3.2 and newer, as on Linux (immich-api's floor).
    var isSupported: Bool { (major, minor) >= (3, 2) }
}

struct ServerFeatures: Decodable, Sendable {
    var ocr = false
    var duplicateDetection: Bool?
    var smartSearch = false
    var facialRecognition = false
    var map = false
    var trash = true
    var passwordLogin = true
    var oauth = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ocr = try c.decodeIfPresent(Bool.self, forKey: .ocr) ?? false
        duplicateDetection = try c.decodeIfPresent(Bool.self, forKey: .duplicateDetection)
        smartSearch = try c.decodeIfPresent(Bool.self, forKey: .smartSearch) ?? false
        facialRecognition = try c.decodeIfPresent(Bool.self, forKey: .facialRecognition) ?? false
        map = try c.decodeIfPresent(Bool.self, forKey: .map) ?? false
        trash = try c.decodeIfPresent(Bool.self, forKey: .trash) ?? true
        passwordLogin = try c.decodeIfPresent(Bool.self, forKey: .passwordLogin) ?? true
        oauth = try c.decodeIfPresent(Bool.self, forKey: .oauth) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case ocr, duplicateDetection, smartSearch, facialRecognition, map, trash, passwordLogin, oauth
    }
}

struct LoginResponse: Decodable, Sendable {
    let accessToken: String
    let userId: String
    let userEmail: String
    @NullAsEmpty var name: String
}

struct User: Decodable, Sendable, Identifiable {
    let id: String
    let email: String
    @NullAsEmpty var name: String
    var shouldChangePassword: Bool?
    var isAdmin: Bool? // Admin: absent on older servers means no admin access.
    var profileImagePath: String?
    var avatarColor: String? // Account: Immich's colour for the initials avatar.
    var quotaUsageInBytes: Int64?
    var quotaSizeInBytes: Int64?

    func requiresPasswordChange(passwordLoginEnabled: Bool) -> Bool {
        // Immich's web login exempts administrators even when the stored flag is true.
        passwordLoginEnabled && isAdmin != true && shouldChangePassword == true
    }
}

struct TimeBucket: Decodable, Sendable {
    let timeBucket: String
    let count: Int
}

/// Video duration. Immich ≥ 3.x sends milliseconds as an integer;
/// older servers send a "H:MM:SS.ffffff" string.
struct MediaDuration: Decodable, Sendable, Hashable {
    let milliseconds: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let ms = try? c.decode(Int.self) {
            milliseconds = ms
        } else if let s = try? c.decode(String.self) {
            let parts = s.split(separator: ":").compactMap { Double($0) }
            let seconds = parts.reduce(0) { $0 * 60 + $1 }
            milliseconds = Int(seconds * 1000)
        } else {
            milliseconds = 0
        }
    }
}

/// Columnar response of `GET /timeline/bucket`.
struct TimeBucketAssets: Decodable, Sendable {
    let id: [String]
    let isImage: [Bool]
    let isFavorite: [Bool]
    let isTrashed: [Bool]
    let thumbhash: [String?]
    let ratio: [Double?]
    let duration: [MediaDuration?]
    let fileCreatedAt: [String]
    let livePhotoVideoId: [String?]
    var visibility: [String]?
    var ownerId: [String]?
    var stack: [[String]?]?
    var city: [String?]?
    var country: [String?]?
    var latitude: [Double?]? // Only with `withCoordinates`.
    var longitude: [Double?]?
}

enum AssetType: String, Decodable, Sendable {
    case image = "IMAGE", video = "VIDEO", audio = "AUDIO", other = "OTHER"
}

struct Exif: Decodable, Sendable {
    var projectionType: String? // Metadata: panoramas cannot be edited.
    var make: String?
    var model: String?
    var lensModel: String?
    var fNumber: Double?
    var focalLength: Double?
    var iso: Int?
    var exposureTime: String?
    var orientation: String? // Metadata: crop coordinates use orientation-corrected original dimensions.
    var exifImageWidth: Int?
    var exifImageHeight: Int?
    var fileSizeInByte: Int64?
    var latitude: Double?
    var longitude: Double?
    var city: String?
    var state: String?
    var country: String?
    var description: String?
    var dateTimeOriginal: String?
    var timeZone: String?
    var rating: Int?
}

struct AssetPerson: Decodable, Sendable, Identifiable {
    let id: String
    @NullAsEmpty var name: String
}

struct AssetResponse: Decodable, Sendable, Identifiable {
    let id: String
    var ownerId: String?
    let type: AssetType
    let originalFileName: String
    var originalMimeType: String?
    let fileCreatedAt: String
    let localDateTime: String
    var createdAt: String? // When it was added to Immich.
    var isFavorite: Bool
    var isTrashed: Bool
    var visibility: String?
    var duration: MediaDuration?
    var thumbhash: String?
    var livePhotoVideoId: String?
    var width: Int?
    var height: Int?
    var exifInfo: Exif?
    var people: [AssetPerson]?
    var isEdited: Bool? // People: face coordinates include server edits.
    var stack: AssetsStackSummary?
}

struct Album: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    let albumName: String
    var albumThumbnailAssetId: String?
    var assetCount: Int
    var shared: Bool
    var description: String?
    var startDate: String?
    var endDate: String?
    var lastModifiedAssetTimestamp: String?
    var createdAt: String?
    var updatedAt: String?

    var albumUsers: [AlbumMember]?
    /// Pinned by its owner, first on the Albums page; nil where the server keeps no pins (before Immich v4).
    var isPinned: Bool?

    /// The owner is the member whose role says so.
    var albumOwner: User? { albumUsers?.first(where: { $0.role == "owner" })?.user }

    /// Pin Album and Unpin Album are its owner's, where the server keeps pins, as Immich's apps offer them.
    func canPin(_ userID: String?) -> Bool { isPinned != nil && userID != nil && albumOwner?.id == userID }

    func canEdit(_ userID: String?) -> Bool {
        guard let userID else { return false }
        return albumOwner?.id == userID
            || albumUsers?.contains(where: { $0.id == userID && ["owner", "editor"].contains($0.role) }) == true
    }

    static func == (a: Album, b: Album) -> Bool {
        a.id == b.id && a.albumName == b.albumName && a.assetCount == b.assetCount
            && a.albumThumbnailAssetId == b.albumThumbnailAssetId && a.isPinned == b.isPinned
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct Person: Decodable, Sendable, Identifiable, Hashable {
    let id: String
    @NullAsEmpty var name: String
    var isHidden: Bool
    var isFavorite: Bool?
    var birthDate: String? // People
}

struct PeopleResponse: Decodable, Sendable {
    let people: [Person]
    let total: Int
    var hasNextPage: Bool?
}

struct SearchResponse: Decodable, Sendable {
    struct Assets: Decodable, Sendable {
        let items: [AssetResponse]
        var nextPage: String?
        var nextCursor: String?
    }
    let assets: Assets
}
