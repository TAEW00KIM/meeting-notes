import NotetakerKit
import SwiftUI

struct TranscriptColumn: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem
    let target: TranscriptTarget?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playing: Int?

    var body: some View {
        let palette = SpeakerPalette(item)
        let paragraphs = Paragraph.list(item.transcript, name: item.meeting.names.label)
        let actions = actions
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(paragraphs.enumerated(), id: \.element.id) { index, paragraph in
                        let name = item.meeting.names.label(paragraph.speaker)
                        let isSame = index > 0 && item.meeting.names.label(paragraphs[index - 1].speaker) == name
                        ParagraphRow(
                            paragraph: paragraph, name: isSame ? nil : name, color: name.flatMap(palette.color) ?? .secondary,
                            marked: Set(target?.segments ?? []).intersection(paragraph.segments.map(\.id)),
                            playing: paragraph.segments.contains { $0.id == playing } ? playing : nil,
                            query: model.query, nameOf: item.meeting.names.label, actions: actions
                        )
                    }
                }
                .padding(.top, Space.s).padding(.bottom, Space.l)
            }
            .onChange(of: target) { scroll(proxy, to: target?.segments.first, paragraphs) }
            .onAppear { if !model.query.isEmpty { scroll(proxy, to: item.transcript.first { $0.text.localizedStandardContains(model.query) }?.id, paragraphs) } }
        }
        .overlay { if item.transcript.isEmpty, item.meeting.status == .ready { ContentUnavailableView("받아쓴 글이 없습니다", systemImage: "text.page") } }
        .background { PlaybackFollower(item: item, playing: $playing) }
        .background(.background.secondary)
        .safeAreaInset(edge: .bottom, spacing: 0) { PlayerBar(item: item) }
    }

    private var actions: ParagraphRow.Actions {
        .init(
            play: { segment in Task { await model.player.play(item, from: segment.start) } },
            edit: !item.canEdit ? nil : .init(
                rename: { model.renameSpeaker($0, in: item.id, to: $1) },
                choices: choices,
                setSpeaker: { model.setSpeaker($1, of: $0.map(\.id), in: item.id) },
                setText: { model.setText($1, of: $0.id, in: item.id) }
            )
        )
    }

    private func choices(for speaker: Speaker) -> [(speaker: Speaker, name: String)] {
        TranscriptEditor.speakers(in: item.transcript).map { ($0, item.meeting.names.label($0) ?? "처음 사람") }
            + [(TranscriptEditor.newPerson(in: item.transcript, isRemote: speaker.isRemote), "새로운 사람")]
    }

    private func scroll(_ proxy: ScrollViewProxy, to id: Int?, _ paragraphs: [Paragraph]) {
        guard let id, let paragraph = paragraphs.first(where: { ($0.segments + $0.asides).contains { $0.id == id } }) else { return }
        withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(paragraph.id, anchor: .center) }
    }
}
