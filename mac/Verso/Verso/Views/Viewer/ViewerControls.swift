import AppKit
import SwiftUI

extension EnvironmentValues {
    @Entry var viewerContext: ViewerState? = nil
}

// NSHostingView windows do not publish scene focus to the app's Window scene.
@MainActor @Observable
final class ViewerCommandContext {
    static let shared = ViewerCommandContext()
    var presentation: ViewerState?
}

/// ⌘C where the Edit menu's Copy does not reach the photo (`AssetViewer`'s `onCommand`).
@MainActor
private func copyViewerFile(_ press: KeyPress, state: ViewerState?) -> KeyPress.Result {
    guard press.modifiers == .command, press.characters == "c",
          !(NSApp.keyWindow?.firstResponder is NSText),
          !(NSApp.keyWindow?.firstResponder is NSTextField),
          let state, state.currentID != nil else { return .ignored }
    state.copyFile(withPicture: true)
    return .handled
}

extension FocusedValues {
    @Entry var viewerState: ViewerState?
}

struct ViewerIntegration: ViewModifier {
    @Environment(LibrarySession.self) private var session
    let model: AssetGridModel
    @State private var state: ViewerState?

    func body(content: Content) -> some View {
        content
            .environment(\.viewerContext, state)
            .focusedSceneValue(\.viewerState, state)
            .toolbar(id: "viewer") {
                if let state {
                    ToolbarItem(id: "slideshow", showsByDefault: false) { // View > Start Slideshow
                        Button { state.present(slideshow: true) } label: { Label(tr("Slideshow", comment: "A toolbar button that starts a slideshow of the photos shown."), systemImage: "play.rectangle") }
                            .disabled(model.totalCount == 0 || state.preparing)
                    }
                    if model.viewerID != nil {
                        ToolbarItem(id: "fullScreen", showsByDefault: false) {
                            Button { state.present(slideshow: false) } label: { Label(tr("Full Screen", comment: "A toolbar button that opens the photo in the full-screen viewer."), systemImage: "arrow.up.left.and.arrow.down.right") }
                        }
                    }
                }
            }
            .onKeyPress(keys: ["c"]) { copyViewerFile($0, state: state) }
            .onAppear {
                if state == nil { state = ViewerState(model: model, session: session) }
                let current = state
                session.closeViewer = { [weak current] in current?.close() }
            }
            .onChange(of: model.viewerID) { state?.rotation = 0; state?.elapsed = 0 }
            .onDisappear { state?.close() }
    }
}

struct ViewerCommands: Commands {
    @FocusedValue(\.viewerState) private var focusedState
    @State private var context = ViewerCommandContext.shared
    private var state: ViewerState? { context.presentation ?? focusedState }
    private var canRotate: Bool {
        guard let state, let id = state.model.viewerID else { return false }
        return state.model.item(id)?.isVideo == false
    }

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Button(tr("Copy Image", comment: "A menu item that copies the photo, as shown, to the clipboard.")) { state?.copy() }
                .disabled(state?.currentID == nil || state?.model.item(state?.currentID ?? "")?.isVideo == true)
            Button(tr("Copy Original Image", comment: "A menu item that copies the photo's original file's picture to the clipboard.")) { state?.copy(original: true) }
                .disabled(state?.currentID == nil || state?.model.item(state?.currentID ?? "")?.isVideo == true)
            Button(tr("Copy as File", comment: "A menu item that copies the photo's original file to the clipboard, to paste in Finder.")) { state?.copyFile() }.disabled(state?.currentID == nil)
        }
        CommandGroup(after: .toolbar) {
            Button(tr("Start Slideshow", comment: "A menu item that starts a slideshow of the photos shown.")) { state?.present(slideshow: true) }.disabled(state == nil || state?.model.totalCount == 0)
            Button(tr("Open Full-Screen Viewer", comment: "A menu item that opens the photo in the full-screen viewer.")) { state?.present(slideshow: false) }.disabled(state?.currentID == nil)
            Button(tr("Rotate View Temporarily Left", comment: "A menu item that turns the photo on screen a quarter to the left, without changing it.")) { state?.rotation -= 90 }.disabled(!canRotate)
            Button(tr("Rotate View Temporarily Right", comment: "A menu item that turns the photo on screen a quarter to the right, without changing it.")) { state?.rotation += 90 }.disabled(!canRotate)
            // Show in Archive for an archived photo, else Show in All Photos, dimmed where neither applies.
            Button(state?.home == .archive ? tr("Show in Archive", comment: "A menu item that opens Immich's Archive at the chosen photo, which is archived.") : tr("Show in All Photos", comment: "A menu item or button that shows the photo in the library's grid of all photos.")) { state?.showAtHome() }
                .disabled(state?.home == nil)
        }
    }
}

/// Show in All Photos, or Show in Archive for an archived photo, where the photo chosen has that home and the page is
/// not it (`AssetGridModel.homeToShow`): one of the account's own photos, never on the Library's own page, the
/// Archive's for Show in Archive, Recently Deleted or the Locked Folder.
struct ViewerContextMenu: View {
    @Environment(LibrarySession.self) private var session
    let model: AssetGridModel
    let asset: AssetItem
    let ids: [String]
    var body: some View {
        if let home = model.homeToShow(ids) {
            Button(home == .archive ? tr("Show in Archive", comment: "A menu item that opens Immich's Archive at the chosen photo, which is archived.") : tr("Show in All Photos", comment: "A menu item or button that shows the photo in the library's grid of all photos.")) {
                if !model.selection.contains(asset.id) { model.selection = [asset.id] }
                ViewerState.show(id: asset.id, in: home, model: model, session: session)
            }
        }
    }
}

struct ViewerPresentation: View {
    @Bindable var state: ViewerState
    @State private var live = false
    @State private var lastInteraction = Date()
    @State private var overControls = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            if let id = state.model.viewerID, let item = state.model.item(id) {
                AssetViewer(model: state.model, item: item, playLive: $live, onDelete: { _ in }, isPresentation: true)
                    .id(id)
                    .transition(state.fade ? .opacity : .identity)
            }
            if state.controlsVisible {
                HStack(spacing: 20) {
                    Button { state.close() } label: { Label(tr("Exit Full Screen", comment: "In the full-screen viewer and slideshow: the button that closes it."), systemImage: "xmark") }
                    Button { state.step(-1) } label: { Label(tr("Previous", comment: "In the full-screen viewer and slideshow: the button that shows the photo before."), systemImage: "backward.end.fill") }
                    if state.slideshow {
                        Button { state.paused.toggle() } label: { Label(state.paused ? tr("Play", comment: "In the slideshow: the button that goes on playing it.") : tr("Pause", comment: "In the slideshow: the button that stops it on the photo shown."), systemImage: state.paused ? "play.fill" : "pause.fill") }
                    }
                    Button { state.step(1) } label: { Label(tr("Next", comment: "In the full-screen viewer and slideshow: the button that shows the next photo."), systemImage: "forward.end.fill") }
                    if let home = state.home {
                        Button { state.showAtHome() } label: {
                            if home == .archive {
                                Label(tr("Show in Archive", comment: "A menu item that opens Immich's Archive at the chosen photo, which is archived."), systemImage: "archivebox")
                            } else {
                                Label(tr("Show in All Photos", comment: "A menu item or button that shows the photo in the library's grid of all photos."), systemImage: "square.grid.2x2")
                            }
                        }
                    }
                    Button { state.settingsPresented.toggle() } label: { Label(tr("Slideshow Settings", comment: "The button that opens the slideshow's settings; also their heading."), systemImage: "gearshape") }
                        .popover(isPresented: $state.settingsPresented) { ViewerSlideshowSettings(state: state) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .padding(20)
                .adaptiveGlass(in: .capsule)
                .padding(24)
                .onHover { overControls = $0 }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: state.controlsVisible)
        .environment(\.colorScheme, .dark)
        .animation(state.fade ? .easeInOut(duration: 0.35) : nil, value: state.model.viewerID)
        .focusedSceneValue(\.viewerState, state)
        .alert(tr("Something Went Wrong", comment: "The title of a message when an action failed and its reason shows under it."), isPresented: Binding(get: { state.model.lastError != nil }, set: { if !$0 { state.model.lastError = nil } })) {
            Button(tr("OK", comment: "A button that closes a message once it is read.")) {}
        } message: { Text(state.model.lastError ?? "") }
        .modifier(LockedFolderQuestionAlert(model: state.model, fullScreen: true))
        .onKeyPress(keys: ["c"]) { copyViewerFile($0, state: state) }
        .onContinuousHover { phase in
            guard case .active = phase else { return }
            if !state.controlsVisible { state.controlsVisible = true }
            if Date().timeIntervalSince(lastInteraction) > 0.25 { lastInteraction = .now }
        }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                if Date().timeIntervalSince(lastInteraction) > 2.5 && !overControls && !state.settingsPresented {
                    if state.controlsVisible {
                        state.controlsVisible = false
                        NSCursor.setHiddenUntilMouseMoves(true)
                    }
                }
                guard state.slideshow, !state.paused, !state.settingsPresented else { continue }
                let isVideo = state.model.viewerID.flatMap(state.model.item)?.isVideo == true
                if isVideo {
                    state.videoStalledElapsed += 0.25
                    if state.videoStalledElapsed >= 30 { state.step(1); state.videoStalledElapsed = 0; continue }
                }
                guard !isVideo || state.limitVideos else { continue }
                state.elapsed += 0.25
                if state.elapsed >= state.interval { state.elapsed = 0; state.step(1) }
            }
        }
    }
}

struct ViewerSlideshowSettings: View {
    @Bindable var state: ViewerState
    var body: some View {
        Form {
            Text(tr("Slideshow Settings", comment: "The button that opens the slideshow's settings; also their heading.")).font(.headline)
            Picker(tr("Interval", comment: "In the slideshow's settings: the label of how long each photo shows."), selection: $state.interval) {
                ForEach([2.0, 3, 5, 10, 15, 30], id: \.self) { Text(tr(one: "{count} second", other: "{count} seconds", count: Int($0), comment: "In the slideshow's settings: a choice of how long each photo shows.")).tag($0) }
            }
            Toggle(tr("Shuffle", comment: "In the slideshow's settings: a switch that shows the photos in a random order."), isOn: $state.shuffle)
            Toggle(tr("Fade Transition", comment: "In the slideshow's settings: a switch that fades from one photo to the next."), isOn: $state.fade)
            Toggle(tr("Limit Videos to Slide Interval", comment: "In the slideshow's settings: a switch that cuts each video short at the interval."), isOn: $state.limitVideos)
            Text(tr("Videos otherwise play to the end. Space pauses or resumes playback.", comment: "In the slideshow's settings, under Limit Videos to Slide Interval.")).font(.caption).foregroundStyle(.secondary)
        }.padding(20).frame(width: 320)
    }
}
