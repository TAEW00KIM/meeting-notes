import NotetakerKit
import SwiftUI

struct PlaybackCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandMenu("재생") {
            Group {
                Button(model.player.isPlaying ? "멈춤" : "듣기") { run { await model.player.toggle($0) } }.keyboardShortcut("p")
                Button("10초 뒤로") { run { await model.player.skip($0, by: -10) } }.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                Button("10초 앞으로") { run { await model.player.skip($0, by: 10) } }.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            }
            .disabled(item == nil)
        }
    }

    private var item: MeetingItem? {
        guard model.recorder == nil, let item = model.item(model.selection), item.meeting.status == .ready, item.meeting.duration > 0 else { return nil }
        return item
    }

    private func run(_ action: @escaping (MeetingItem) async -> Void) {
        if let item { Task { await action(item) } }
    }
}
