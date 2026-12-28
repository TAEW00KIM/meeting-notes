import NotetakerKit
import SwiftUI

struct PlayerBar: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem
    /// 끄는 동안의 자리. 놓을 때 한 번만 옮긴다
    @State private var dragged: Double?

    var body: some View {
        if item.meeting.status == .ready, item.meeting.duration > 0, !item.folder.recordings.isEmpty {
            let isCurrent = model.player.meeting == item.id
            let isPlaying = isCurrent && model.player.isPlaying
            let time = dragged ?? (isCurrent ? model.player.time : 0)
            VStack(spacing: Space.xs) {
                Slider(value: Binding { min(time, item.meeting.duration) } set: { dragged = $0 }, in: 0...item.meeting.duration) { isEditing in
                    if !isEditing, let place = dragged {
                        dragged = nil
                        model.play(item, from: place)
                    }
                }
                .accessibilityLabel("재생 위치")
                .accessibilityValue(Timecode.string(time))
                // 글씨가 크거나 한 시간이 넘으면 시각이 단추 옆에 들어가지 않아 윗줄로 올린다
                ViewThatFits(in: .horizontal) {
                    HStack {
                        clock(time).fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                        controls(isPlaying)
                        speed.frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        clock(time).minimumScaleFactor(0.6)
                        HStack {
                            controls(isPlaying)
                            speed.frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                }
            }
            .padding(.horizontal, Space.m)
            .padding(.top, Space.s)
            .background(.background)
        }
    }

    /// 지금 시각 / 전체 길이. 자릿수가 늘어도 자리가 바뀌지 않게 가장 긴 글의 폭을 잡아 둔다
    private func clock(_ time: Double) -> some View {
        let total = Timecode.string(item.meeting.duration), now = Timecode.string(min(time, item.meeting.duration))
        return Text("\(total) / \(total)").hidden().overlay(alignment: .leading) { Text("\(now) / \(total)") }
            .font(Typo.time).foregroundStyle(.secondary).lineLimit(1)
            .accessibilityElement().accessibilityLabel("지금 시각과 전체 길이").accessibilityValue("\(now) / \(total)")
    }

    private func controls(_ isPlaying: Bool) -> some View {
        HStack(spacing: Space.s) {
            control("10초 뒤로", "gobackward.10") { model.skip(item, by: -10) }
            control(isPlaying ? "멈춤" : "듣기", isPlaying ? "pause.fill" : "play.fill") { model.togglePlay(item) }
            control("10초 앞으로", "goforward.10") { model.skip(item, by: 10) }
        }
    }

    private var speed: some View {
        Menu {
            ForEach(Player.rates, id: \.self) { rate in Button(Self.name(rate)) { model.player.rate = rate } }
        } label: {
            // 누를 자리는 글자가 아니라 이 칸이다
            Text(Self.name(model.player.rate)).font(Typo.meta).lineLimit(1).fixedSize().frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(.rect)
        }
        .accessibilityLabel("듣는 속도").accessibilityValue(Self.name(model.player.rate))
    }

    private func control(_ name: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(name, systemImage: symbol, action: action).labelStyle(.iconOnly).font(.title2).frame(minWidth: 52, minHeight: 44).contentShape(.rect)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private static func name(_ rate: Double) -> String { "\(rate.formatted())배" }
}
