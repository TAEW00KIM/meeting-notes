import NotetakerKit
import SwiftUI

/// "하린 님인가요?" 이름을 모르는 화자의 첫 말 위에 근거와 함께 묻는다. 누르기 전에는 이름을 붙이지 않는다.
struct GuessRow: View {
    let guess: NameGuess
    /// 근거가 되는 문장. 전에 확인한 이름을 다시 묻는 것이면 nil
    let source: Segment?
    /// 근거가 바로 아래 보이는 문단에 있는지. 있으면 같은 글을 되풀이하지 않는다
    let isBelow: Bool
    let accept: () -> Void
    let edit: () -> Void
    let dismiss: () -> Void
    let play: (Segment) -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs * scale) {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Text(guess.name == SpeakerNames.me ? "나인가요?" : "\(guess.name) 님인가요?").scaledText(13, weight: .semibold)
                Button("맞아요", action: accept)
                Button("다른 이름", action: edit).foregroundStyle(.secondary)
                Button("묻지 않기", action: dismiss).foregroundStyle(.secondary).help("이 추측을 지우고 화자 번호로 둡니다")
            }
            .buttonStyle(.borderless)
            .scaledText(13)
            Group {
                if isBelow { Text("바로 아래 말에 이름이 나옵니다") } else if let source {
                    Button { play(source) } label: { Text("근거 \(Timecode.string(source.start)) \"\(source.text)\"").multilineTextAlignment(.leading) }
                        .buttonStyle(.plain).help("여기부터 듣기")
                } else {
                    Text("다시 받아쓰기 전에 붙인 이름입니다. 나뉜 말이 달라져 다시 묻습니다.")
                }
            }
            .scaledText(12).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
    }
}
