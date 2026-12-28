import Foundation

public enum Markdown {
    /// 정리만. 다른 곳에 붙여 넣을 때 쓴다.
    public static func summary(_ meeting: Meeting, _ summary: MeetingSummary) -> String {
        var lines = ["# \(meeting.title)", "", dateLine(meeting), ""]
        func section(_ title: String, _ items: [String]) {
            guard !items.isEmpty else { return }
            lines += ["## \(title)", ""] + items + [""]
        }
        section("요약", summary.overview.map { "- \($0.text)" })
        section("할 일", summary.actions.map(action))
        section("결정한 것", summary.decisions.map { "- \($0.text)" })
        for topic in summary.topics { section(topic.title, topic.points.map { "- \($0.text)" }) }
        return lines.joined(separator: "\n")
    }

    public static func document(_ meeting: Meeting, summary: MeetingSummary?, memo: String, transcript: [Segment]) -> String {
        var text = summary.map { Self.summary(meeting, $0) } ?? "# \(meeting.title)\n\n\(dateLine(meeting))\n"
        if !memo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { text += "\n## 메모\n\n\(memo)\n" }
        if !transcript.isEmpty { text += "\n## 받아쓴 글\n\n" + Self.transcript(transcript, names: meeting.names) + "\n" }
        return text
    }

    public static func transcript(_ segments: [Segment], names: SpeakerNames = SpeakerNames()) -> String {
        Paragraph.list(segments, name: names.label).map { paragraph in
            let speaker = names.label(paragraph.speaker).map { "**\($0)** " } ?? ""
            let asides = paragraph.asides.map { "\(names.label($0.speaker) ?? ""): \($0.text)" }.joined(separator: " ")
            return "\(Timecode.string(paragraph.start)) \(speaker)\(paragraph.text)" + (asides.isEmpty ? "" : " (\(asides))")
        }
        .joined(separator: "\n\n")
    }

    private static func dateLine(_ meeting: Meeting) -> String {
        meeting.startedAt.formatted(.dateTime.locale(Locale(identifier: "ko_KR")).year().month().day().weekday().hour().minute())
    }

    private static func action(_ action: MeetingSummary.Action) -> String {
        let details = [action.owner, action.due].compactMap(\.self).joined(separator: ", ")
        return "- [\(action.isDone ? "x" : " ")] \(action.text)" + (details.isEmpty ? "" : " (\(details))")
    }
}
