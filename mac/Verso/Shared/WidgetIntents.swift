import AppIntents
import Foundation

// Configuration of the photo widgets. Compiled into the app too, so it can read which sources
// the installed widgets show (`WidgetInfo.widgetConfigurationIntent`) and prepare only those.

/// A widget configuration that names a photo source.
protocol PhotoSourceIntent: WidgetConfigurationIntent {
    /// Nil while an album, person or place still has to be chosen and none is known yet.
    var feedSource: WidgetFeed.Source? { get }
}

/// Until the user picks one: the most recently updated album, the person with the most photos and
/// the most recently visited place (the catalog's order), so a new widget shows photos at once.
enum WidgetDefaults {
    static func album(_ chosen: WidgetAlbum?) -> WidgetFeed.Source? {
        (chosen?.id ?? catalogItems(\.albums).first?.id).map(WidgetFeed.Source.album)
    }
    static func person(_ chosen: WidgetPerson?) -> WidgetFeed.Source? {
        (chosen?.id ?? catalogItems(\.people).first?.id).map(WidgetFeed.Source.person)
    }
    static func place(_ chosen: WidgetPlace?) -> WidgetFeed.Source? {
        (chosen?.id ?? catalogItems(\.places).first?.id).map(WidgetFeed.Source.place)
    }
}

struct AlbumWidgetIntent: PhotoSourceIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Album", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one album whose photos the widget shows.")
    static let description = IntentDescription(LocalizedStringResource("Choose the album to show.", table: "Verso", comment: "The line under the album widget's settings, when the widget is edited."))
    static let isDiscoverable = false
    @Parameter(title: LocalizedStringResource("Album", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one album whose photos the widget shows.")) var album: WidgetAlbum?
    var feedSource: WidgetFeed.Source? { WidgetDefaults.album(album) }
}

struct PersonWidgetIntent: PhotoSourceIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Person", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one person or pet whose photos the widget shows.")
    static let description = IntentDescription(LocalizedStringResource("Choose the person or pet to show.", table: "Verso", comment: "The line under the person widget's settings, when the widget is edited."))
    static let isDiscoverable = false
    @Parameter(title: LocalizedStringResource("Person", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one person or pet whose photos the widget shows.")) var person: WidgetPerson?
    var feedSource: WidgetFeed.Source? { WidgetDefaults.person(person) }
}

struct PlaceWidgetIntent: PhotoSourceIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Place", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one place whose photos the widget shows.")
    static let description = IntentDescription(LocalizedStringResource("Choose the place to show.", table: "Verso", comment: "The line under the place widget's settings, when the widget is edited."))
    static let isDiscoverable = false
    @Parameter(title: LocalizedStringResource("Place", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one place whose photos the widget shows.")) var place: WidgetPlace?
    var feedSource: WidgetFeed.Source? { WidgetDefaults.place(place) }
}

enum WidgetPhotoSource: String, AppEnum {
    case featured, favorites, album, person, place, chosen

    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Photo Source", table: "Verso", comment: "In the photo mosaic widget's settings: the kind of choice that says where the widget's photos come from (featured, favorites, an album, a person, a place)."))
    static let caseDisplayRepresentations: [WidgetPhotoSource: DisplayRepresentation] = [
        .featured: DisplayRepresentation(title: LocalizedStringResource("Featured", table: "Verso", comment: "In the photo mosaic widget's settings, a choice of where its photos come from: today's memories and highlights of the library.")),
        .favorites: DisplayRepresentation(title: LocalizedStringResource("Favorite Photos", table: "Verso", comment: "In the photo mosaic widget's settings, a choice of where its photos come from: the photos marked as favorites.")),
        .album: DisplayRepresentation(title: LocalizedStringResource("Album", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one album whose photos the widget shows.")),
        .person: DisplayRepresentation(title: LocalizedStringResource("Person", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one person or pet whose photos the widget shows.")),
        .place: DisplayRepresentation(title: LocalizedStringResource("Place", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one place whose photos the widget shows.")),
        .chosen: DisplayRepresentation(title: LocalizedStringResource("Chosen Photos", table: "Verso", comment: "In the photo mosaic widget's settings, a choice of where its photos come from: the photos chosen in Verso with Show in Widget. Also the name of the widget that shows only those.")),
    ]
}

/// The mosaic's settings: any source.
struct PhotoWidgetIntent: PhotoSourceIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Photo Mosaic", table: "Verso", comment: "The name of the widget that shows several photos at once, in the widget gallery and in its settings.")
    static let description = IntentDescription(LocalizedStringResource("Choose which photos the widget shows.", table: "Verso", comment: "The line under the photo mosaic widget's settings, when the widget is edited."))
    static let isDiscoverable = false

    @Parameter(title: LocalizedStringResource("Show", table: "Verso", comment: "In the photo mosaic widget's settings: the label of the choice of where its photos come from (Featured, an album, a person...). A verb, as in show these photos."), default: .featured) var source: WidgetPhotoSource
    @Parameter(title: LocalizedStringResource("Album", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one album whose photos the widget shows.")) var album: WidgetAlbum?
    @Parameter(title: LocalizedStringResource("Person", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one person or pet whose photos the widget shows.")) var person: WidgetPerson?
    @Parameter(title: LocalizedStringResource("Place", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one place whose photos the widget shows.")) var place: WidgetPlace?

    static var parameterSummary: some ParameterSummary {
        Switch(\.$source) {
            Case(.album) { Summary("Show \(\.$source): \(\.$album)") } // Untranslated: the summary Shortcuts shows of an intent it does not list (isDiscoverable is false)
            Case(.person) { Summary("Show \(\.$source): \(\.$person)") } // Untranslated: as above
            Case(.place) { Summary("Show \(\.$source): \(\.$place)") } // Untranslated: as above
            DefaultCase { Summary("Show \(\.$source)") } // Untranslated: as above
        }
    }

    var feedSource: WidgetFeed.Source? {
        switch source {
        case .featured: .featured
        case .favorites: .favorites
        case .chosen: .chosen
        case .album: WidgetDefaults.album(album)
        case .person: WidgetDefaults.person(person)
        case .place: WidgetDefaults.place(place)
        }
    }
}

/// The widget's "Next Photo" button. Runs in the widget extension; WidgetKit then reloads it.
struct NextPhotoIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Next Photo", table: "Verso", comment: "The button on a photo widget that shows the next photo; also its name for the system.")
    static let isDiscoverable = false

    // Untranslated: the button's own parameter, which the system never shows
    @Parameter(title: "Photos") var pool: String

    init() {}
    init(pool: String) { self.pool = pool }

    func perform() async throws -> some IntentResult {
        WidgetFeed.advance(pool)
        return .result()
    }
}

// MARK: Albums, people and places, from the catalog the app saved

func catalogItems(_ items: KeyPath<WidgetFeed.Catalog, [WidgetFeed.Catalog.Item]>) -> [WidgetFeed.Catalog.Item] {
    WidgetFeed.load()?.catalog?[keyPath: items] ?? []
}

private func matching(_ items: [WidgetFeed.Catalog.Item], _ text: String) -> [WidgetFeed.Catalog.Item] {
    items.filter { $0.name.localizedStandardContains(text) }
}

/// Pickers list albums and places by name; the catalog keeps them most recent first.
private func byName(_ items: [WidgetFeed.Catalog.Item]) -> [WidgetFeed.Catalog.Item] {
    items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
}

struct WidgetAlbum: AppEntity {
    let id: String
    let name: String
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Album", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one album whose photos the widget shows."))
    static let defaultQuery = WidgetAlbumQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    init(_ item: WidgetFeed.Catalog.Item) { id = item.id; name = item.name }
}

struct WidgetAlbumQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetAlbum] {
        catalogItems(\.albums).filter { identifiers.contains($0.id) }.map(WidgetAlbum.init)
    }
    func entities(matching string: String) async throws -> [WidgetAlbum] {
        byName(matching(catalogItems(\.albums), string)).map(WidgetAlbum.init)
    }
    func suggestedEntities() async throws -> [WidgetAlbum] { byName(catalogItems(\.albums)).map(WidgetAlbum.init) }
}

struct WidgetPerson: AppEntity {
    let id: String
    let name: String
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Person", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one person or pet whose photos the widget shows."))
    static let defaultQuery = WidgetPersonQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    init(_ item: WidgetFeed.Catalog.Item) { id = item.id; name = item.name }
}

struct WidgetPersonQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetPerson] {
        catalogItems(\.people).filter { identifiers.contains($0.id) }.map(WidgetPerson.init)
    }
    func entities(matching string: String) async throws -> [WidgetPerson] {
        matching(catalogItems(\.people), string).map(WidgetPerson.init)
    }
    func suggestedEntities() async throws -> [WidgetPerson] { catalogItems(\.people).map(WidgetPerson.init) }
}

struct WidgetPlace: AppEntity {
    let id: String
    let name: String
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Place", table: "Verso", comment: "In the widget's settings, when the widget is edited: the choice, or the setting, of one place whose photos the widget shows."))
    static let defaultQuery = WidgetPlaceQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    init(_ item: WidgetFeed.Catalog.Item) { id = item.id; name = item.name }
}

struct WidgetPlaceQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetPlace] {
        catalogItems(\.places).filter { identifiers.contains($0.id) }.map(WidgetPlace.init)
    }
    func entities(matching string: String) async throws -> [WidgetPlace] {
        byName(matching(catalogItems(\.places), string)).map(WidgetPlace.init)
    }
    func suggestedEntities() async throws -> [WidgetPlace] { byName(catalogItems(\.places)).map(WidgetPlace.init) }
}
