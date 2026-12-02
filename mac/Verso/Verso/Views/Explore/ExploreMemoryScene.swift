import SwiftUI

struct ExploreMemoryScene: Scene {
    let app: AppModel
    var body: some Scene {
        WindowGroup(tr("Memories", context: "window", comment: "The title of the window that shows a memory, Immich's memories (photos from this day in years before)."), id: "explore-memory", for: String.self) { $id in
            if let services = app.services, let id {
                ExploreMemoryAccountWindow(services: services, id: id).id(ObjectIdentifier(services))
            } else {
                ContentUnavailableView(tr("Sign In to View Memories", comment: "In a memory's window while Verso is signed out."), systemImage: "sparkles.rectangle.stack",
                                       description: Text(tr("Sign in from the main library window to continue.", comment: "Under Sign In to View Memories, in a memory's window while Verso is signed out.")))
            }
        }
        .defaultSize(width: 1200, height: 800)
        .windowStyle(.hiddenTitleBar)
    }
}

private struct ExploreMemoryWindow: View {
    @Environment(LibrarySession.self) private var session
    let id: String
    @State private var memory: ExploreMemory?
    @State private var duration = 5
    @State private var error: String?
    var body: some View {
        Group {
            if let memory { ExploreMemoryPlayer(memory: memory, duration: duration) }
            else if let error { ContentUnavailableView(tr("Memory Unavailable", comment: "In a memory's window when the memory could not be loaded."), systemImage: "photo", description: Text(error)) }
            else { ProgressView() }
        }
        .frame(minWidth: 760, minHeight: 480)
        .task(id: id) {
            do {
                let preferences = try await session.client.explorePreferences()
                guard preferences.memories?.enabled == true else { error = tr("Memories are disabled in Immich Account Settings.", comment: "When the account has Memories turned off in Immich. Account Settings is the name of a page in Immich's web app."); return }
                duration = max(1, preferences.memories?.duration ?? 5)
                var loaded: ExploreMemory = try await session.client.get("memories/\(id)")
                loaded.assets.removeAll { $0.visibility == "locked" }
                memory = loaded
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct ExploreMemoryAccountWindow: View {
    let services: AccountServices
    let id: String
    @State private var session: LibrarySession?
    var body: some View {
        Group {
            if let session { ExploreMemoryWindow(id: id).environment(session) }
            else { ProgressView() }
        }.task { if session == nil { session = LibrarySession(services: services) } }
    }
}
