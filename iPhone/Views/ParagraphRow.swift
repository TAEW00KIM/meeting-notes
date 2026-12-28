import NotetakerKit
import SwiftUI

/// 한 사람이 이어 말한 문단. 이름을 누르면 이름을, 글을 누르면 글을 고치고, 시각을 누르면 듣는다.
struct ParagraphRow: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem
    let paragraph: Paragraph
    /// 앞 문단과 같은 사람이면 nil
    let name: String?
    let color: Color?
    let marked: Set<Int>
    let rename: () -> Void
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { speaker; Spacer(minLength: Space.m); time }
                VStack(alignment: .leading, spacing: Space.s) { speaker; time }
            }
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 6) {
                    text.font(Typo.body).lineSpacing(3)
                    if !paragraph.asides.isEmpty {
                        Text(paragraph.asides.map { "\(item.meeting.names.label($0.speaker) ?? ""): \($0.text)" }.joined(separator: "  ")).font(Typo.meta).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("듣거나 고칩니다")
        }
        .padding(.top, name == nil ? 0 : Space.s)
    }

    @ViewBuilder private var speaker: some View {
        if let name {
            Button(action: rename) { SpeakerName(name: name, color: color).font(Typo.speaker).padding(10).contentShape(.rect).padding(-10) }
                .buttonStyle(.plain).disabled(item.meeting.status != .ready).accessibilityHint("이름을 바꿉니다")
        }
    }

    private var time: some View {
        Button { model.play(item, from: paragraph.start) } label: { Text(Timecode.string(paragraph.start)).font(Typo.time).foregroundStyle(.secondary).padding(12).contentShape(.rect).padding(-12) }
            .buttonStyle(.plain).accessibilityLabel("\(Timecode.string(paragraph.start))부터 듣기")
    }

    /// 정리의 근거, 찾은 말, 지금 들리는 문장을 바탕색으로 표시한다.
    private var text: Text {
        let isPlaying = model.player.meeting == item.id && model.player.isPlaying
        let playing = isPlaying ? item.transcript.last { $0.start <= model.player.time + 0.1 }?.id : nil
        var result = AttributedString()
        for (index, segment) in paragraph.segments.enumerated() {
            var sentence = AttributedString(segment.text)
            if marked.contains(segment.id) || playing == segment.id { sentence.backgroundColor = .brand.opacity(0.18) }
            if !model.query.isEmpty, let range = sentence.range(of: model.query, options: [.caseInsensitive, .diacriticInsensitive]) { sentence[range].backgroundColor = .yellow.opacity(0.45) }
            result += (index == 0 ? AttributedString() : AttributedString(" ")) + sentence
        }
        return Text(result)
    }
}
