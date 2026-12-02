import SwiftUI
import WidgetKit

/// Library at a glance: photo, video, album and people counts and the server's storage.
struct LibraryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetFeed.libraryKind, provider: LibraryProvider()) { entry in
            LibraryWidgetView(stats: entry.stats)
        }
        .configurationDisplayName(tr("Library", comment: "The name of the widget that shows the library at a glance (how many photos, videos, albums and people, and the server's storage), in the widget gallery and as the widget's heading."))
        .description(tr("How many photos and videos you have, and how full the server is.", comment: "The description of the Library widget in the widget gallery."))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LibraryEntry: TimelineEntry {
    let date: Date
    var stats: WidgetFeed.Stats?
}

struct LibraryProvider: TimelineProvider {
    private static let sample = WidgetFeed.Stats(updated: Date(), photos: 12_480, videos: 342, albums: 36, people: 58,
                                                 libraryBytes: 96_000_000_000, diskUsed: 410_000_000_000, diskSize: 1_000_000_000_000)

    func placeholder(in context: Context) -> LibraryEntry { LibraryEntry(date: Date(), stats: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (LibraryEntry) -> Void) {
        let stats = WidgetFeed.load()?.stats
        completion(LibraryEntry(date: Date(), stats: stats ?? (context.isPreview ? Self.sample : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LibraryEntry>) -> Void) {
        // The app reloads the widget whenever it saves new numbers.
        completion(Timeline(entries: [LibraryEntry(date: Date(), stats: WidgetFeed.load()?.stats)], policy: .never))
    }
}

struct LibraryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let stats: WidgetFeed.Stats?

    var body: some View {
        Group {
            if let stats {
                if family == .systemSmall { small(stats) } else { medium(stats) }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "photo.stack").font(.title2)
                    Text(tr("Open Verso to see your library here.", comment: "Shown in the Library widget before Verso has given it any numbers, as when Verso has not been opened since it was signed in."))
                        .font(.caption)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(.fill.tertiary, for: .widget)
        .widgetURL(WidgetFeed.Link.open.url)
    }

    private func small(_ stats: WidgetFeed.Stats) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(tr("Library", comment: "The name of the widget that shows the library at a glance (how many photos, videos, albums and people, and the server's storage), in the widget gallery and as the widget's heading."), systemImage: "photo.stack").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            count(stats.photos, tr("Photos", context: "noun", comment: "In the Library widget, under the number of photos in the library."), large: true)
            count(stats.videos, tr("Videos", context: "noun", comment: "In the Library widget, under the number of videos in the library."), large: false)
            if let storage = storage(stats) { storageBar(storage, compact: true) }
        }
    }

    private func medium(_ stats: WidgetFeed.Stats) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(tr("Library", comment: "The name of the widget that shows the library at a glance (how many photos, videos, albums and people, and the server's storage), in the widget gallery and as the widget's heading."), systemImage: "photo.stack").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                count(stats.photos, tr("Photos", context: "noun", comment: "In the Library widget, under the number of photos in the library."), large: true)
                count(stats.videos, tr("Videos", context: "noun", comment: "In the Library widget, under the number of videos in the library."), large: true)
                count(stats.albums, tr("Albums", context: "noun", comment: "In the Library widget, under the number of albums in the library."), large: true)
                if let people = stats.people { count(people, tr("People", context: "noun", comment: "In the Library widget, under the number of people and pets Immich has recognised."), large: true) }
            }
            Spacer(minLength: 0)
            if let storage = storage(stats) { storageBar(storage, compact: false) }
            if let bytes = stats.libraryBytes {
                Text(tr("Your library: {size}", ["size": bytes.formatted(.byteCount(style: .file))], comment: "In the Library widget: how much room the library's own files take on the server. {size} is a size, as 96 GB."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func count(_ value: Int, _ label: String, large: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value, format: .number)
                .font(large ? .title2.weight(.semibold) : .headline)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func storage(_ stats: WidgetFeed.Stats) -> (used: Int64, size: Int64)? {
        guard let used = stats.diskUsed, let size = stats.diskSize, size > 0 else { return nil }
        return (used, size)
    }

    private func storageBar(_ storage: (used: Int64, size: Int64), compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ProgressView(value: Double(storage.used), total: Double(storage.size))
                .tint(Double(storage.used) / Double(storage.size) > 0.9 ? .red : .accentColor)
            Text(compact ? tr("Server {used}", ["used": storage.used.formatted(.byteCount(style: .file))],
                              comment: "In the small Library widget, under a bar: how much of the server's disk is used. {used} is a size, as 410 GB. Keep it short.")
                         : tr("Server storage: {used} of {size}", ["used": storage.used.formatted(.byteCount(style: .file)),
                                                                   "size": storage.size.formatted(.byteCount(style: .file))],
                              comment: "In the Library widget, under a bar: how much of the server's disk is used. {used} and {size} are sizes, as 410 GB and 1 TB."))
                .font(.caption2).foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}
