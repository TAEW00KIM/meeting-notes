import Foundation
import Testing
@testable import NotetakerKit

/// 다시 정리한 뒤 끝냈다는 표시가 맞는 일에 남는지 본다. 앱과 같은 길(`MeetingProcessor`)로 돌린다.
struct FinishedTests {
    typealias Action = MeetingSummary.Action
    let place: TemporaryFolder
    let store: MeetingStore

    init() throws {
        place = try TemporaryFolder()
        store = MeetingStore(root: place.url)
    }

    struct Fixed: SummaryProvider {
        let actions: [Action]
        func summarize(_ request: SummaryRequest) async throws -> MeetingSummary {
            MeetingSummary(title: "", overview: [], decisions: [], actions: actions, topics: [], model: "가짜")
        }
    }

    /// 차례대로 다시 정리한 뒤의 할 일. 끝낸 일은 앞에 v를 붙인다.
    func redo(_ old: [Action], _ answers: [Action]...) async throws -> [String] {
        let meeting = Meeting(title: "회의", status: .ready, staysLocal: false), folder = try store.create(meeting)
        try store.save((1...60).map { Segment(id: $0, speaker: .me, start: Double($0), end: Double($0) + 1, text: "말") }, in: folder)
        try store.save(MeetingSummary(title: "", overview: [], decisions: [], actions: old, topics: [], model: "가짜"), in: folder)
        for answer in answers { _ = await MeetingProcessor(store: store, separator: nil).resummarize(meeting, in: folder, provider: Fixed(actions: answer)) }
        return (store.summary(in: folder)?.actions ?? []).map { ($0.isDone ? "v " : "") + $0.text }
    }

    func task(_ text: String, _ sources: [Int], _ owner: String? = nil, due: String? = nil, done: Bool = false) -> Action {
        Action(text: text, owner: owner, due: due, sources: sources, isDone: done)
    }

    // MARK: 같은 일

    @Test func 표현이_바뀌어도_같은_일이면_남는다() async throws {
        let old = [task("응답 서식 문서 작성", [17], "화상 상대", done: true), task("미사용 테스트 서버 종료", [43], "화상 상대")]
        #expect(try await redo(old, [task("미사용 테스트 서버 끄기", [42, 43], "화상 상대"), task("서버 날짜 응답 서식 문서화하기", [17], "화상 상대")])
            == ["미사용 테스트 서버 끄기", "v 서버 날짜 응답 서식 문서화하기"])
    }

    @Test func 기한만_바뀌어도_남는다() async throws {
        let old = [task("검색 화면 직접 시험", [49], "나", due: "다음 주 화요일까지", done: true)]
        #expect(try await redo(old, [task("검색 화면 직접 시험하기", [49], "나", due: "다음 주까지")]) == ["v 검색 화면 직접 시험하기"])
        #expect(try await redo(old, [task("검색 화면 직접 시험", [49], "나")]) == ["v 검색 화면 직접 시험"])
    }

    @Test func 담당을_못_찾았다가_찾아도_남는다() async throws {
        #expect(try await redo([task("보안팀 확인 요청", [18, 19], done: true)], [task("보안팀에 확인 요청하기", [18, 19], "나")]) == ["v 보안팀에 확인 요청하기"])
    }

    // MARK: 다른 일

    @Test func 비슷한_일이_둘이면_끝낸_것에만_남는다() async throws {
        let old = [task("웹 화면 시안 전달", [12], "나", done: true), task("앱 화면 시안 전달", [12], "나")]
        #expect(try await redo(old, [task("앱 화면 시안 전달하기", [12], "나"), task("웹 화면 시안 전달하기", [12], "나")]) == ["앱 화면 시안 전달하기", "v 웹 화면 시안 전달하기"])
    }

    @Test func 전에_없던_비슷한_일에는_붙지_않는다() async throws {
        let old = [task("웹 화면 시안 전달", [12], "나", done: true)]
        #expect(try await redo(old, [task("앱 화면 시안 전달", [12], "나"), task("웹 화면 시안 전달", [12], "나")]) == ["앱 화면 시안 전달", "v 웹 화면 시안 전달"])
    }

    @Test func 담당만_다른_일에는_붙지_않는다() async throws {
        let old = [task("주간 보고서 작성", [5], "나", done: true), task("주간 보고서 작성", [5], "화자 2")]
        #expect(try await redo(old, [task("주간 보고서 작성", [5], "화자 2"), task("주간 보고서 작성", [5], "나")]) == ["주간 보고서 작성", "v 주간 보고서 작성"])
        // 내 일이 새 정리에서 빠졌으면 남의 일에 붙이지 않고 끝낸 내 일을 남긴다
        #expect(try await redo([old[0]], [old[1]]) == ["주간 보고서 작성", "v 주간 보고서 작성"])
    }

    @Test func 번호만_다른_일과_기한이_다른_되풀이에는_붙지_않는다() async throws {
        #expect(try await redo([task("1차 시안 검토", [20], "나", done: true)], [task("2차 시안 검토", [20], "나")]) == ["2차 시안 검토", "v 1차 시안 검토"])
        #expect(try await redo([task("매출 정리", [20], "나", due: "이번 주까지", done: true)], [task("매출 정리", [40], "나", due: "다음 주까지")]) == ["매출 정리", "v 매출 정리"])
    }

    @Test func 근거가_다른_비슷한_일에는_붙지_않는다() async throws {
        #expect(try await redo([task("문서 권한 필터링 구현", [16], done: true)], [task("문서 권한 필터링 관련 보안팀 확인", [18])]) == ["문서 권한 필터링 관련 보안팀 확인", "v 문서 권한 필터링 구현"])
    }

    // MARK: 합쳐지고 나뉜 일

    @Test func 나뉜_일은_끝낸_일에_들어_있던_것만_끝난_것으로_본다() async throws {
        let old = [task("문서 권한 필터링 구현 및 테스트 코드 작성", [16, 17], "화상 상대", done: true)]
        #expect(try await redo(old, [task("문서 권한 필터링 구현", [16], "화상 상대"), task("테스트 코드 작성하기", [17], "화상 상대"), task("테스트 결과 공유", [17], "화상 상대")])
            == ["v 문서 권한 필터링 구현", "v 테스트 코드 작성하기", "테스트 결과 공유"])
        // 이어 붙인 일이 아니면 낱말이 들어 있어도 다른 일이다
        #expect(try await redo([task("테스트 서버 종료 안내문 작성", [30], done: true)], [task("테스트 서버 종료", [30])]) == ["테스트 서버 종료", "v 테스트 서버 종료 안내문 작성"])
    }

    @Test func 합쳐진_일은_모두_끝냈을_때만_끝난_것으로_본다() async throws {
        let both = [task("문서 권한 필터링 구현 및 테스트 코드 작성", [16, 17], "화상 상대")]
        func old(_ first: Bool, _ second: Bool) -> [Action] { [task("문서 권한 필터링 구현", [16], "화상 상대", done: first), task("테스트 코드 작성", [17], "화상 상대", done: second)] }
        #expect(try await redo(old(true, true), both) == ["v 문서 권한 필터링 구현 및 테스트 코드 작성"])
        #expect(try await redo(old(true, false), both) == ["문서 권한 필터링 구현 및 테스트 코드 작성", "v 문서 권한 필터링 구현"])
        #expect(try await redo([old(true, true)[1]], both) == ["문서 권한 필터링 구현 및 테스트 코드 작성", "v 테스트 코드 작성"])
        // 한 줄에서 나온 일이 새 일과 합쳐졌다
        #expect(try await redo([task("Figma 시안 전달", [12], done: true)], [task("Figma 시안 전달과 이슈 생성", [12])]) == ["Figma 시안 전달과 이슈 생성", "v Figma 시안 전달"])
    }

    // MARK: 애매하거나 빠진 일

    @Test func 새_정리에서_빠진_끝낸_일은_사라지지_않고_되풀이해도_늘지_않는다() async throws {
        let old = [task("테스트 서버 끄기", [43], done: true), task("안 한 일", [44])], new = [task("로그인 오류 수정", [37])]
        #expect(try await redo(old, new) == ["로그인 오류 수정", "v 테스트 서버 끄기"])
        #expect(try await redo(old, new, new, new) == ["로그인 오류 수정", "v 테스트 서버 끄기"])
        #expect(try await redo(old, new, [task("테스트 서버 종료하기", [43])]) == ["v 테스트 서버 종료하기"])
    }

    @Test func 누구인지_가릴_수_없으면_붙이지_않고_끝낸_일을_남긴다() async throws {
        #expect(try await redo([task("시안 전달하기", [12], done: true)], [task("웹 시안 전달", [12]), task("앱 시안 전달", [12])]) == ["웹 시안 전달", "앱 시안 전달", "v 시안 전달하기"])
    }

    // MARK: 실제 답

    /// `gemini-3.8-flash`가 같은 가짜 회의를 세 번 정리한 답. 어느 두 답을 이어도 한 일을 끝낸 표시는 같은 근거의 일에만 붙고 사라지지 않는다.
    @Test(arguments: [("flash", 70), ("hydrogen", 50), ("opus", 90)]) func 실제로_표현이_바뀐_답에서도_맞는_일에만_남는다(model: String, least: Int) async throws {
        struct Row: Decodable { let text: String; let owner: String?; let due: String?; let sources: [Int] }
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../fixtures/\(model)-actions.json")
        let runs = try JSONDecoder().decode([String: [[Row]]].self, from: Data(contentsOf: file))
        var moved = 0, kept = 0, wrong: [String] = []
        for answers in runs.values {
            for (first, before) in answers.enumerated() {
                for (second, after) in answers.enumerated() where first != second {
                    for finished in before.indices {
                        let old = before.enumerated().map { task($1.text, $1.sources, $1.owner, due: $1.due, done: $0 == finished) }
                        let result = try await redo(old, after.map { task($0.text, $0.sources, $0.owner, due: $0.due) })
                        let marked = result.prefix(after.count).indices.filter { result[$0].hasPrefix("v ") }
                        let stays = result.count > after.count
                        let isLost = marked.isEmpty != stays
                        let isElsewhere = marked.contains { Set(after[$0].sources).isDisjoint(with: before[finished].sources) || after[$0].owner != before[finished].owner }
                        // 끝낸 일보다 넓어진 일에는 붙지 않는다
                        let isWider = marked.contains { after[$0].text.contains("필터링 구현 및 테스트") && !before[finished].text.contains("필터링 구현") }
                        if isLost || isElsewhere || isWider { wrong.append(before[finished].text) }
                        if stays { kept += 1 } else { moved += 1 }
                    }
                }
            }
        }
        print("실제 답(\(model)): 옮김 \(moved), 그대로 남김 \(kept)")
        #expect(wrong.isEmpty, "\(wrong)")
        #expect(moved >= least)
    }
}
