import SwiftUI

struct AlbumActivityPanel: View {
    @Environment(LibrarySession.self) private var session
    let album: AlbumDetails
    let assetID: String?
    @State private var activities: [AlbumActivity] = []
    @State private var statistics: AlbumActivityStatistics?
    @State private var comment = ""
    @State private var busy = false
    @State private var error: String?
    @State private var unavailable = false

    private var ownLike: AlbumActivity? {
        activities.first { $0.type == "like" && $0.user.id == session.user?.id && $0.assetId == assetID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(assetID == nil
                 ? tr("Album Activity", comment: "The heading of the panel that shows an album's likes and comments (Immich's activity).")
                 : tr("Photo Activity", comment: "The heading of the panel that shows the likes and comments on one photo in a shared album (Immich's activity)."))
                .font(.headline)
            if unavailable {
                Text(tr("Activity is unavailable on this server.", comment: "Shown in the activity panel when the Immich server does not offer likes and comments on albums."))
                    .foregroundStyle(.secondary)
            }
            else if album.isActivityEnabled == true {
                HStack {
                    Button {
                        let like = ownLike
                        mutate {
                            if let like { try await session.client.deleteAlbumActivity(like.id) }
                            else { _ = try await session.client.createAlbumActivity(album.id, assetID: assetID, comment: nil) }
                        }
                    } label: { Label((statistics?.likes ?? 0).formatted(), systemImage: ownLike == nil ? "heart" : "heart.fill") }
                    Text(tr(one: "{count} comment", other: "{count} comments", count: statistics?.comments ?? 0,
                            comment: "Beside the like button in the activity panel: how many comments the album or photo has."))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
                        .help(tr("Refresh Activity", comment: "The tooltip of the button that loads the activity panel's likes and comments again from the server."))
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(activities) { activity in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(activity.user.name).font(.callout.bold())
                                    Spacer()
                                    if activity.user.id == session.user?.id || album.isOwner(session.user?.id) {
                                        Button(role: .destructive) { mutate { try await session.client.deleteAlbumActivity(activity.id) } }
                                        label: { Image(systemName: "trash").font(.caption) }.buttonStyle(.borderless)
                                        .help(tr("Delete Activity", comment: "The tooltip of the button that deletes one like or comment in the activity panel."))
                                    }
                                }
                                Text(activity.comment ?? (activity.assetId == nil
                                    ? tr("Liked the album", comment: "In the activity panel, under a person's name: they liked the album.")
                                    : tr("Liked a photo", comment: "In the activity panel, under a person's name: they liked a photo in the album.")))
                                    .font(.callout)
                                if let date = ImmichDate.parse(activity.createdAt) { Text(date, style: .relative).font(.caption2).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                TextField(tr("Add a comment", comment: "The placeholder of the field in the activity panel in which a comment on the album or photo is typed."),
                          text: $comment, axis: .vertical).lineLimit(1...4)
                Button(tr("Post Comment", comment: "The button in the activity panel that posts the comment typed above it.")) {
                    let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
                    mutate {
                        _ = try await session.client.createAlbumActivity(album.id, assetID: assetID, comment: text)
                        comment = ""
                    }
                }.disabled(comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .padding(16).disabled(busy)
        .task(id: assetID) { await load() }
    }

    private func load() async {
        guard album.isActivityEnabled == true else { return }
        do {
            async let list = session.client.albumActivities(album.id, assetID: assetID)
            async let counts = session.client.albumActivityStatistics(album.id, assetID: assetID)
            activities = try await list
            statistics = try await counts
            error = nil
        } catch {
            if case ImmichError.http(404, _) = error { unavailable = true }
            session.handle(error); self.error = error.localizedDescription
        }
    }

    private func mutate(_ action: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do { try await action(); await load() }
            catch { session.handle(error); self.error = error.localizedDescription }
        }
    }
}
