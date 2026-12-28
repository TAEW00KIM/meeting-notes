import Foundation
import NotetakerKit

/// 처음 쓰는 사람이 결과를 미리 보는 예시 회의. 만든 목소리와 지어낸 내용이고 앱에 들어 있다.
/// "이 기기에서만"으로 넣어 iCloud나 다른 도구로 나가지 않는다.
enum SampleMeeting {
    /// 예시의 정리에 적는 이름. 이것으로 예시인지 안다
    nonisolated static let maker = "예시"

    private struct Missing: LocalizedError { let errorDescription: String? = "앱에서 예시 회의를 찾지 못했습니다." }

    static func install(in store: MeetingStore) throws -> UUID {
        guard let sample = Bundle.main.url(forResource: "Sample", withExtension: nil) else { throw Missing() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let transcript = try decoder.decode([Segment].self, from: Data(contentsOf: sample.appending(path: "transcript.json")))
        var summary = try decoder.decode(MeetingSummary.self, from: Data(contentsOf: sample.appending(path: "summary.json")))
        summary.model = maker
        var meeting = Meeting(title: "예시: \(summary.title)", titleIsCustom: true, duration: transcript.map(\.end).max() ?? 0, status: .ready, importedFrom: "예시 회의.m4a", staysLocal: true)
        meeting.engine = .apple
        #if os(iOS)
        meeting.notice = "이 정리는 예시로 넣은 것입니다. 내 회의에서 요약과 할 일을 만들려면 설정에서 \(AppID.hasCloud ? "맥의 회의노트나 " : "")Gemini API 키를 연결하세요. 받아쓰기는 이 아이폰만으로 됩니다."
        #else
        meeting.notice = "이 정리는 예시로 넣은 것입니다. 내 회의는 마친 뒤 Claude Code로 정리할 수 있습니다."
        #endif
        let folder = try store.create(meeting)
        do {
            // 이름이 source면 가져온 파일로 읽어 목소리로 사람을 나눈다
            try FileManager.default.copyItem(at: sample.appending(path: "sound.m4a"), to: folder.audio.appending(path: "source.m4a"))
            try store.save(transcript, in: folder)
            try store.save(summary, in: folder)
            try store.save(meeting, in: folder)
            try store.writeMarkdown(meeting, in: folder)
        } catch {
            try? FileManager.default.removeItem(at: folder.url)
            throw error
        }
        return meeting.id
    }
}
