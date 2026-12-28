import Foundation

/// 이름을 모르는 화자가 누구인 것 같은지. 사용자가 확인하기 전에는 어디에도 쓰지 않는다.
public struct NameGuess: Codable, Sendable, Equatable {
    public var speaker: Speaker
    public var name: String
    /// 근거가 되는 마디. 전에 확인한 이름을 다시 묻는 것이면 비어 있다
    public var sources: [Int]

    public init(speaker: Speaker, name: String, sources: [Int]) { (self.speaker, self.name, self.sources) = (speaker, name, sources) }

    /// 다시 받아쓰기 전에 사용자가 확인했던 이름인지
    public var wasConfirmed: Bool { sources.isEmpty }
}

extension Meeting {
    /// 아직 확인하지 않은 추측. 그사이 이름을 붙인 화자와 이미 쓴 이름은 뺀다.
    public var openGuesses: [NameGuess] { guesses.filter { names.isUnnamed($0.speaker) && !names.uses($0.name) } }

    /// 적은 참석자 가운데 아직 아무에게도 붙이지 않은 이름. 그 화자가 있는 쪽의 이름이 먼저다
    public func freeNames(for speaker: Speaker) -> [String] {
        (attendees.names(isRemote: speaker.isRemote) + attendees.names(isRemote: !speaker.isRemote)).filter { !names.uses($0) }
    }
}

extension SummaryRequest {
    /// 이름을 모르는 화자. 말한 차례대로
    var unnamed: [Speaker] { TranscriptEditor.speakers(in: transcript).filter(names.isUnnamed) }
    /// 아직 아무에게도 붙이지 않은 참석자
    var freeNames: [String] { attendees.all.filter { !names.uses($0) } }
    /// 맞춰 볼 화자와 이름이 모두 있을 때만 모델에 묻는다
    var asksNames: Bool { !unnamed.isEmpty && !freeNames.isEmpty }
}

/// 모델이 낸 추측에서 근거가 없는 것을 뺀다.
enum GuessChecker {
    /// 모델의 답. `speaker`는 받아쓴 글에 적힌 그대로("화자 1")다
    struct Draft: Sendable, Equatable {
        var speaker: String
        var name: String
        var sources: [Int]
    }

    static func check(_ drafts: [Draft], against request: SummaryRequest) -> [NameGuess] {
        let labels = Dictionary(request.unnamed.compactMap { speaker in speaker.defaultLabel.map { ($0, speaker) } }, uniquingKeysWith: { first, _ in first })
        let names = Set(request.freeNames), lines = Dictionary(request.transcript.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let found = drafts.compactMap { draft -> NameGuess? in
            guard let speaker = labels[draft.speaker.trimmingCharacters(in: .whitespaces)], names.contains(draft.name) else { return nil }
            // 그 이름을 부르거나 말한 줄만 근거로 남긴다
            let sources = Set(draft.sources).sorted().filter { id in lines[id].map { isCalled(draft.name, in: $0.text) || isCalled(draft.name, in: $0.raw ?? "") } ?? false }
            return sources.isEmpty ? nil : NameGuess(speaker: speaker, name: draft.name, sources: sources)
        }
        // 한 이름이 두 화자에, 두 이름이 한 화자에 붙었으면 어느 쪽인지 모르는 것이다
        return found.filter { guess in found.count { $0.name == guess.name } == 1 && found.count { $0.speaker == guess.speaker } == 1 }
    }

    /// 이름이나 성을 뺀 이름을 부르거나 말했는지. 낱말의 처음부터 맞을 때만 본다("페이지 수"는 "지수"가 아니다).
    /// 세 글자 이름은 받아쓰기가 한 소리쯤 틀린 것까지 본다("정아린").
    static func isCalled(_ name: String, in text: String) -> Bool {
        let wanted = squeeze(name), size = name.split(whereSeparator: \.isWhitespace).count
        guard !wanted.isEmpty else { return false }
        let words = text.split(whereSeparator: \.isWhitespace).map { squeeze(String($0)) }
        return words.indices.contains { start in
            let said = words[start..<min(start + size, words.count)].joined()
            if starts(said, with: wanted) { return true }
            guard wanted.count == 3, wanted.allSatisfy(Jamo.isHangul) else { return false }
            return starts(said, with: String(wanted.dropFirst())) || Jamo.distance(Jamo.split(String(said.prefix(3))), Jamo.split(wanted), limit: 0.13) <= 0.13
        }
    }

    /// 짧은 이름은 뒤에 조사나 부르는 말이 올 때만 이름으로 본다("하림"과 "하림막"). 로마자 이름 뒤에 로마자가 이어지면 다른 낱말이다.
    private static func starts(_ word: String, with name: String) -> Bool {
        guard word.hasPrefix(name) else { return false }
        let tail = word.dropFirst(name.count)
        guard let first = tail.first else { return true }
        if name.last?.isASCII == true, first.isASCII { return false }
        return name.count >= 3 || Particle.canFollow(String(tail)) || titles.contains { tail.hasPrefix($0) }
    }

    private static let titles = ["님", "씨", "입니다", "이에요", "예요", "이라고", "라고", "아", "야", "선생", "대리", "과장", "차장", "부장", "팀장", "실장", "대표", "매니저", "선배"]

    private static func squeeze(_ text: String) -> String { text.filter { $0.isLetter || $0.isNumber }.lowercased() }
}
