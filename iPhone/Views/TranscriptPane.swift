import NotetakerKit
import SwiftUI

struct TranscriptPane: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let item: MeetingItem
    let target: TranscriptTarget?
    @State private var renaming: Speaker?
    @State private var editing: Paragraph?

    var body: some View {
        let palette = SpeakerPalette(item)
        let paragraphs = Paragraph.list(item.transcript, name: item.meeting.names.label)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.m) {
                    // 다시 받아쓰는 동안에는 옛 글이 그대로 보여, 하고 있는 일을 적지 않으면 멈춘 것처럼 보인다
                    if !paragraphs.isEmpty, item.meeting.status == .waiting || item.meeting.status == .transcribing { MeetingState(item: item) }
                    ForEach(paragraphs.enumerated(), id: \.element.id) { index, paragraph in
                        let name = item.meeting.names.label(paragraph.speaker)
                        let isSame = index > 0 && item.meeting.names.label(paragraphs[index - 1].speaker) == name
                        ParagraphRow(
                            item: item, paragraph: paragraph, name: isSame ? nil : name, color: name.flatMap(palette.color),
                            marked: Set(target?.segments ?? []), rename: { renaming = paragraph.speaker }, edit: { editing = paragraph }
                        )
                    }
                }
                .padding(Space.m)
            }
            .onAppear { scroll(proxy, paragraphs) }
            .onChange(of: target) { scroll(proxy, paragraphs) }
        }
        .overlay { if item.transcript.isEmpty { empty } }
        .safeAreaBar(edge: .bottom) { PlayerBar(item: item) }
        .sheet(item: $renaming) { SpeakerNameSheet(item: item, speaker: $0) }
        .sheet(item: $editing) { ParagraphSheet(item: item, paragraph: $0) }
    }

    @ViewBuilder private var empty: some View {
        if item.meeting.status == .ready { ContentUnavailableView("받아쓴 글이 없습니다", systemImage: "text.page") } else { MeetingState(item: item) }
    }

    /// 정리에서 누른 시각이나 찾던 말로 간다.
    private func scroll(_ proxy: ScrollViewProxy, _ paragraphs: [Paragraph]) {
        let found = model.query.isEmpty ? nil : item.transcript.first { $0.text.localizedStandardContains(model.query) }?.id
        guard let id = target?.segments.first ?? found, let paragraph = paragraphs.first(where: { ($0.segments + $0.asides).contains { $0.id == id } }) else { return }
        withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(paragraph.id, anchor: .center) }
    }
}
