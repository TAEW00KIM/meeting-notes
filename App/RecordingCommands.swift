import NotetakerKit
import SwiftUI

struct RecordingCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(model.recorder == nil ? "녹음 시작" : "녹음 마치기", action: model.toggleRecording)
                .keyboardShortcut("n")
        }
    }
}
