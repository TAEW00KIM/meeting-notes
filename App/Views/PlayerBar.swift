import NotetakerKit
import SwiftUI

struct PlayerBar: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem

    private static func name(_ rate: Double) -> String { "\(rate.formatted())배" }

    var body: some View {
        if item.meeting.status == .ready, item.meeting.duration > 0 {
            let player = model.player
            let isCurrent = player.meeting == item.id
            let time = isCurrent ? player.time : 0
            HStack(spacing: Space.m) {
                Button(isCurrent && player.isPlaying ? "멈춤" : "듣기", systemImage: isCurrent && player.isPlaying ? "pause.fill" : "play.fill") {
                    Task { await player.toggle(item) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .font(.title3)
                Button("10초 뒤로", systemImage: "gobackward.10") { Task { await player.skip(item, by: -10) } }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("10초 뒤로 (⌥⌘←)")
                Button("10초 앞으로", systemImage: "goforward.10") { Task { await player.skip(item, by: 10) } }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("10초 앞으로 (⌥⌘→)")
                Slider(value: Binding(get: { min(time, item.meeting.duration) }, set: { value in Task { await player.play(item, from: value) } }), in: 0...item.meeting.duration)
                    .controlSize(.small)
                    .accessibilityLabel("재생 위치")
                Text("\(Timecode.string(time)) / \(Timecode.string(item.meeting.duration))").font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                Menu(Self.name(player.rate)) {
                    ForEach(Player.rates, id: \.self) { rate in Button(Self.name(rate)) { player.rate = rate } }
                }
                .menuStyle(.borderlessButton).font(.callout).fixedSize()
                .help("듣는 속도")
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .background(.bar)
        }
    }
}
