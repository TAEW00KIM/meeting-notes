import NotetakerKit
import SwiftUI

/// 녹음 중에 보이는 글. 누가 말했는지는 끝난 뒤에 나눈다.
struct LiveTranscript: View {
    let recorder: Recorder

    var body: some View {
        let paragraphs = LiveParagraph.list(recorder.segments, drafts: recorder.drafts)
        if paragraphs.isEmpty {
            Text(recorder.lacksLiveText ? "녹음하는 동안에는 글이 보이지 않습니다. 마친 뒤 받아씁니다." : "말을 시작하면 여기에 글이 나타납니다. 마친 뒤 녹음에서 다시 받아쓰고 사람을 나눕니다.").foregroundStyle(.secondary)
        } else {
            LazyVStack(alignment: .leading, spacing: Space.m) {
                // 방금 한 말이 위에 오게 한다. 긴 회의에서 끝까지 내려가지 않아도 보인다
                ForEach(paragraphs.reversed()) { item in
                    Text("\(Text(item.paragraph?.text ?? "")) \(Text(item.draft).foregroundStyle(.secondary))").frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
