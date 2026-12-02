import AVKit
import SwiftUI

struct ViewerVideoOptions: View {
    @AppStorage("viewer.videoLoop") private var loop = false
    @AppStorage("viewer.videoSpeed") private var speed = 1.0
    var body: some View {
        Menu {
            Toggle(tr("Loop Video", comment: "In the viewer's video options: a switch that plays the video again from the start when it ends."), isOn: $loop)
            Picker(tr("Playback Speed", comment: "In the viewer's video options: the label of the choice of how fast the video plays."), selection: $speed) {
                ForEach([0.5, 0.75, 1, 1.25, 1.5, 2], id: \.self) { Text("\($0.formatted())×").tag($0) }
            }
        } label: { Label(tr("Video Options", comment: "The button in the viewer that opens a video's options: loop and speed."), systemImage: "slider.horizontal.3") }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}
