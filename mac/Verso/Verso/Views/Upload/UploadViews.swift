import SwiftUI
import UniformTypeIdentifiers

struct UploadCommands: Commands {
    let app: AppModel
    @FocusedValue(\.librarySession) private var session
    @FocusedValue(\.importAlbum) private var album
    var body: some Commands {
        CommandGroup(before: .importExport) {
            Button(tr("Import…", comment: "A menu item or button that chooses files or folders on the Mac to upload to Immich (into the album shown, if any).")) { session?.upload.chooseFiles(into: album) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(session == nil)
        }
    }
}

/// Import in the window's toolbar, for Customize Toolbar only: hidden by default, as an import is started with
/// File > Import… or a drop, and shows at the foot of the sidebar (`ImportSidebarStatus`).
struct UploadToolbar: CustomizableToolbarContent {
    let queue: UploadQueue
    var body: some CustomizableToolbarContent {
        ToolbarItem(id: "import", showsByDefault: false) { UploadToolbarButton(queue: queue) }
    }
}

private struct UploadToolbarButton: View {
    let queue: UploadQueue
    /// Changes only as pages do, so reading it here does not rebuild the item on every update (on macOS 15 a toolbar
    /// item rebuilt on every update loops forever).
    @FocusedValue(\.importAlbum) private var album

    var body: some View {
        Button { queue.chooseFiles(into: album) } label: { Label(tr("Import", context: "verb", comment: "A toolbar button that opens the Import panel, which uploads files chosen on the Mac to Immich."), systemImage: "arrow.up.to.line") }
            .help(tr("Import photos and videos", comment: "The tooltip of the toolbar's Import button."))
    }
}

/// While files are imported, and 5 seconds after, the foot of the sidebar shows the import just above the account
/// (`ImportStatusRow`): it stays in one place whatever the page, and moves no page. Then it goes into the bell, unless
/// it was closed with its cross. As on Linux.
struct ImportSidebarStatus: View {
    let queue: UploadQueue
    @State private var showingDetails = false
    @FocusedValue(\.importAlbum) private var album

    var body: some View {
        if queue.showsBanner {
            ImportStatusRow(status: ImportStatus(queue), showDetails: { showingDetails.toggle() }, retry: { queue.retryFailed() },
                            stop: { if queue.isRunning { queue.cancelAll() } else { queue.closeBanner() } })
                .popover(isPresented: $showingDetails, arrowEdge: .trailing) { UploadProgressView(queue: queue, album: album) }
                .onChange(of: showingDetails) { _, open in queue.detailsOpen = open }
            Divider()
        }
    }
}

extension ImportStatus {
    /// The queue as the sidebar shows it: "Importing 3 of 12" with how far, then what it came to (`outcome`).
    @MainActor init(_ queue: UploadQueue) {
        if queue.isRunning {
            let looking = queue.discovering && queue.items.isEmpty
            self.init(phase: .working,
                      title: looking ? tr("Looking for files…", comment: "The status of an import in the sidebar while the files dropped or chosen are being found.") : tr("Importing {done} of {count}", ["done": queue.completed.formatted(), "count": queue.items.count.formatted()], comment: "The status of an import in the sidebar while it uploads. {done} is how many files are done, {count} how many there are."),
                      progress: looking ? nil : queue.progress)
            return
        }
        let outcome = queue.outcome
        self.init(phase: outcome.needsLook ? .attention : .done, title: outcome.title, detail: outcome.detail,
                  canRetry: queue.failed + queue.cancelled > 0)
    }
}

private struct UploadProgressView: View {
    @Bindable var queue: UploadQueue
    let album: ImportAlbum?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("Import", context: "title", comment: "The title of the Import panel, which uploads files chosen on the Mac to Immich.")).font(.headline)
                Spacer()
                Button(tr("Import…", comment: "A menu item or button that chooses files or folders on the Mac to upload to Immich (into the album shown, if any).")) { queue.chooseFiles(into: album) }.disabled(queue.discovering)
            }
            if queue.discovering { ProgressView(tr("Scanning files…", comment: "In the Import panel, which uploads files chosen on the Mac to Immich, while the files dropped or chosen are being read.")) }
            if let error = queue.lastError { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if queue.unreadableCount > 0 { Text(tr(one: "{count} item could not be read", other: "{count} items could not be read", count: queue.unreadableCount, comment: "In the Import panel, which uploads files chosen on the Mac to Immich: files that could not be read from the Mac. {count} is how many.")).foregroundStyle(.orange) }
            if queue.unsupportedCount > 0 { Text(tr(one: "{count} unsupported file ignored", other: "{count} unsupported files ignored", count: queue.unsupportedCount, comment: "In the Import panel, which uploads files chosen on the Mac to Immich: files of a kind Immich does not take, left out. {count} is how many.")).foregroundStyle(.secondary) }
            if queue.items.isEmpty {
                Text(tr("Choose files or folders, or drop them onto the window. Dropped on an album, in the sidebar, on its cover or on its page, they join the album too.", comment: "In the Import panel, which uploads files chosen on the Mac to Immich, before anything is chosen."))
                    .foregroundStyle(.secondary)
            } else {
                Text(queue.summary).font(.callout).foregroundStyle(.secondary)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(queue.items) { item in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.url.lastPathComponent).lineLimit(1).help(item.url.path)
                                Text(item.state.title).font(.caption).foregroundStyle(.secondary)
                                if item.response?.isTrashed == true { Text(tr("Back from Recently Deleted", comment: "In the Import panel, which uploads files chosen on the Mac to Immich, under a file that was in Immich's Trash and is restored rather than uploaded again.")).font(.caption).foregroundStyle(.secondary) }
                                if item.state == .uploading {
                                    ProgressView(value: Double(item.sent), total: Double(max(1, item.total)))
                                    Text(tr("{sent} of {size}", ["sent": ByteCountFormatter.string(fromByteCount: item.sent, countStyle: .file), "size": ByteCountFormatter.string(fromByteCount: item.total, countStyle: .file)], comment: "In the Import panel, which uploads files chosen on the Mac to Immich, under a file being uploaded: how much has gone. {sent} and {size} are sizes, as 2 MB and 5 MB."))
                                        .font(.caption).monospacedDigit()
                                }
                                if let error = item.error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
                            }
                        }
                    }
                }.frame(maxHeight: 320)
                HStack {
                    if queue.isRunning { Button(tr("Cancel All", comment: "A button in the Import panel, which uploads files chosen on the Mac to Immich that stops every upload under way."), role: .cancel) { queue.cancelAll() } }
                    else {
                        Button(tr("Retry Failed", comment: "A button in the Import panel, which uploads files chosen on the Mac to Immich that tries the uploads that failed again.")) { queue.retryFailed() }
                            .disabled(queue.failed + queue.cancelled == 0)
                        Spacer()
                        Button(tr("Clear", comment: "A button in the Import panel, which uploads files chosen on the Mac to Immich that clears the list of finished uploads.")) { queue.closeBanner() }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 380)
    }
}

/// Files dropped from Finder are imported: into the library, or into album `albumID` too. An album the account may
/// only view (`viewOnly`, its name) takes the drag, so it never falls to the library, and refuses it.
struct UploadDropModifier: ViewModifier {
    let queue: UploadQueue
    var albumID: String?
    var viewOnly: String?
    @State private var targeted = false
    func body(content: Content) -> some View {
        content
            .onDrop(of: [UTType.fileURL], delegate: UploadFileDrop(queue: queue, albumID: albumID, viewOnly: viewOnly, targeted: $targeted))
            .overlay { if targeted { RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 3).allowsHitTesting(false) } }
            .animation(.easeOut(duration: 0.15), value: targeted)
    }

    /// Why files dropped or pasted on an album the account may only view were not imported.
    static func viewOnlyRefusal(_ album: String) -> String {
        tr("You can view “{album}” but not add to it.", ["album": album], comment: "When files are dropped or pasted on an album shared with the account only to view. {album} is the album's name.")
    }

    static func enqueue(_ providers: [NSItemProvider], queue: UploadQueue, albumID: String?, viewOnly: String? = nil) -> Bool {
        guard !providers.isEmpty, !UploadDropPolicy.isInternal(providers) else { return false }
        if let viewOnly {
            Task { @MainActor in queue.lastError = viewOnlyRefusal(viewOnly) }
            return false
        }
        Task { @MainActor in
            var urls: [URL] = []
            for provider in providers {
                let url: URL? = await withCheckedContinuation { continuation in
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
                }
                if let url, url.isFileURL { urls.append(url) }
            }
            if !urls.isEmpty { queue.enqueue(urls, albumID: albumID) }
            else { queue.lastError = tr("The dropped files could not be read. Try Import… instead.", comment: "When files dropped on Verso could not be read. Import… is the name of a menu item.") }
        }
        return !providers.isEmpty
    }
}

private struct UploadFileDrop: DropDelegate {
    let queue: UploadQueue
    let albumID: String?
    let viewOnly: String?
    @Binding var targeted: Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.fileURL]) && !UploadDropPolicy.isInternal(info.itemProviders(for: [.fileURL]))
    }

    // Where the drop would import nothing, no outline, and the pointer says so, as Finder's over a folder it cannot write.
    func dropEntered(info: DropInfo) { targeted = viewOnly == nil && validateDrop(info: info) }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: viewOnly == nil ? .copy : .forbidden) }
    func dropExited(info: DropInfo) { targeted = false }

    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        guard validateDrop(info: info) else { return false }
        return UploadDropModifier.enqueue(info.itemProviders(for: [.fileURL]), queue: queue, albumID: albumID, viewOnly: viewOnly)
    }
}
