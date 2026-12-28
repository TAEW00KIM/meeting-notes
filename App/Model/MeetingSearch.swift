import Foundation
import NotetakerKit

enum MeetingSearch {
    struct Hit: Identifiable {
        let item: MeetingItem
        /// 찾은 말이 들어 있는 줄. 제목에서 찾았으면 nil
        let snippet: String?
        var id: UUID { item.id }
    }

    struct Day: Identifiable {
        let id: Date
        let title: String
        var hits: [Hit]
    }

    static func hits(in items: [MeetingItem], for query: String) -> [Hit] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return items.map { Hit(item: $0, snippet: nil) } }
        return items.compactMap { item in
            if item.meeting.title.localizedStandardContains(query) { return Hit(item: item, snippet: nil) }
            return lines(of: item).first { $0.localizedStandardContains(query) }.map { Hit(item: item, snippet: excerpt($0, around: query)) }
        }
    }

    static func byDay(_ hits: [Hit]) -> [Day] {
        var days: [Day] = []
        for hit in hits {
            let day = Calendar.current.startOfDay(for: hit.item.meeting.startedAt)
            if days.last?.id == day {
                days[days.count - 1].hits.append(hit)
            } else {
                days.append(Day(id: day, title: Calendar.current.isDateInToday(day) ? "오늘" : day.dayText, hits: [hit]))
            }
        }
        return days
    }

    private static func lines(of item: MeetingItem) -> [String] {
        let summary = item.summary.map { summary in
            (summary.overview + summary.decisions + summary.topics.flatMap(\.points)).map(\.text) + summary.actions.map(\.text)
        } ?? []
        return summary + item.memo.split(whereSeparator: \.isNewline).map(String.init) + item.transcript.map(\.text)
    }

    /// 긴 줄이면 찾은 말 앞에서부터 보인다.
    private static func excerpt(_ line: String, around query: String) -> String {
        guard let range = line.localizedStandardRange(of: query),
              let start = line.index(range.lowerBound, offsetBy: -20, limitedBy: line.startIndex) else { return line }
        return "…" + line[start...]
    }
}
