import NotetakerKit
import SwiftUI

/// 녹음 중에 보이는 글. 아직 바뀔 수 있는 말도 하던 문단 끝에 이어 붙여 줄이 튀지 않게 한다.
struct LiveTranscript: View {
    let recorder: Recorder
    @Environment(\.textScale) private var scale

    var body: some View {
        let paragraphs = LiveParagraph.list(recorder.segments, drafts: recorder.drafts)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(paragraphs.enumerated(), id: \.element.id) { index, item in
                    VStack(alignment: .leading, spacing: 6 * scale) {
                        if index == 0 || paragraphs[index - 1].speaker != item.speaker {
                            SpeakerLabel(name: TrackName.of(item.speaker), color: TrackName.color(item.speaker), rename: nil).padding(.top, Space.m * scale)
                        }
                        Text("\(Text(item.paragraph?.text ?? ""))\(item.paragraph == nil || item.draft.isEmpty ? "" : " ")\(Text(item.draft).foregroundStyle(.secondary))")
                            .scaledText(18, spacing: 6).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 14 * scale)
                    }
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, 6 * scale)
                }
            }
            .padding(Space.m)
        }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.top, for: .alignment)
        .overlay {
            if paragraphs.isEmpty { Text("말을 시작하면 여기에 글이 나타납니다").scaledText(18).foregroundStyle(.secondary) }
        }
    }
}
