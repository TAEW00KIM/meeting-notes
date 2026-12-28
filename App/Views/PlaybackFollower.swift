import NotetakerKit
import SwiftUI

/// 지금 들리는 마디의 번호만 알린다. 재생 시각은 1초에 네 번 바뀌므로, 목록 전체가 따라 그려지지 않게 떼어 둔다.
struct PlaybackFollower: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem
    @Binding var playing: Int?

    var body: some View {
        Color.clear.onChange(of: current) { playing = current }
    }

    private var current: Int? {
        guard model.player.meeting == item.id, model.player.isPlaying else { return nil }
        return item.transcript.last { $0.start <= model.player.time + 0.1 }?.id
    }
}
