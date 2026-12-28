import Foundation

/// 다시 받아쓰면 화자 번호가 바뀐다. 사람이 확인한 이름을 새 화자에 옮긴다.
///
/// 번호는 믿지 않고 같은 시각에 말했는지만 본다. 전에 그 이름이 붙은 말과 새 화자의 말이 서로 거의 같은 자리일 때만 옮기고,
/// 조금이라도 갈렸으면 옮기지 않고 다시 묻는다.
enum NameCarrier {
    /// 겹친 시간 가운데 이만큼은 한 사람에게 가야 같은 사람으로 본다. 양쪽에서 모두 본다
    static let share = 0.85
    /// 새 화자의 말과 전에 그 이름이 붙은 말이 저마다 이만큼은 다른 쪽에도 있어야 한다
    static let covered = 0.5

    static func carry(_ names: SpeakerNames, from old: [Segment], to new: [Segment]) -> (names: SpeakerNames, asks: [NameGuess]) {
        var kept = SpeakerNames(), asks: [NameGuess] = []
        let named = Set(old.map(\.speaker)).filter { names.given($0) != nil }
        guard !named.isEmpty else { return (kept, []) }
        // 전에 두 화자에 같은 이름을 붙여 합쳤을 수 있어 이름마다 모은다. 이름이 없던 화자는 화자마다 따로 센다
        func key(_ speaker: Speaker) -> String { names.given(speaker) ?? "\u{0}\(speaker.rawValue)" }
        var shared: [Speaker: [String: Double]] = [:], total: [String: Double] = [:], length: [Speaker: Double] = [:]
        for after in new {
            length[after.speaker, default: 0] += after.end - after.start
            // 마이크와 맥 소리는 함께 말할 수 있는 다른 트랙이라 따로 견준다
            for before in old where before.speaker.isRemote == after.speaker.isRemote && before.start < after.end && before.end > after.start {
                let time = min(before.end, after.end) - max(before.start, after.start)
                shared[after.speaker, default: [:]][key(before.speaker), default: 0] += time
                total[key(before.speaker), default: 0] += time
            }
        }
        let spoken = old.reduce(into: [String: Double]()) { $0[key($1.speaker), default: 0] += $1.end - $1.start }
        for name in Set(named.compactMap(names.given)).sorted() {
            func time(_ speaker: Speaker) -> Double { shared[speaker]?[name] ?? 0 }
            func mine(_ speaker: Speaker) -> Double { shared[speaker]?.values.reduce(0, +) ?? 0 }
            // 여럿으로 나눴던 것이 한 사람으로 합쳐졌으면 "나"에 남의 이름이 붙는다
            let places = TranscriptEditor.speakers(in: new).filter { time($0) > 0 && (SpeakerNames().isUnnamed($0) || names.given($0) == name) }
            let same = places.filter { time($0) >= mine($0) * share && mine($0) >= (length[$0] ?? 0) * covered }
            if !same.isEmpty, (total[name] ?? 0) >= (spoken[name] ?? 0) * covered, same.count <= named.count(where: { names.given($0) == name }), same.reduce(0, { $0 + time($1) }) >= (total[name] ?? 0) * share {
                for speaker in same { kept.set(name, for: speaker) }
            } else if let best = places.max(by: { time($0) < time($1) }), SpeakerNames().isUnnamed(best), time(best) >= mine(best) * 0.5 {
                asks.append(NameGuess(speaker: best, name: name, sources: []))
            }
        }
        return (kept, asks.filter { kept.isUnnamed($0.speaker) })
    }
}
