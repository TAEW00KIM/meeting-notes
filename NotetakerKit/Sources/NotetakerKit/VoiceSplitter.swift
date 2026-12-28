import Foundation

/// `VoiceTracker`가 비슷한 두 사람을 한 사람으로 묶었는지 목소리 특징으로 확인해, 두 무리로 뚜렷이 갈리면 나눈다.
struct VoiceSplitter: Sendable {
    let usesGPU: Bool

    /// 두 무리 모두 이만큼은 말해야 한다. 웃음이나 잡음 섞인 몇 마디가 떨어져 나오는 것을 막는다.
    static let least = 10.0
    /// 제 무리와의 가까움에서 다른 무리와의 가까움을 뺀 값.
    /// 만든 자료에서 한 사람의 말은 시끄러워도 0.25를 넘지 않았고, 두 사람이 섞인 말은 조용하면 모두 0.28을 넘었다.
    static let gap = 0.27

    /// - Parameter limit: 나눈 뒤의 사람 수가 이보다 많아지지 않게 한다.
    func split(_ turns: [SpeakerTurn], in url: URL, limit: Int?) async throws -> [SpeakerTurn] {
        guard limit.map({ Set(turns.map(\.speaker)).count < $0 }) ?? true else { return turns }
        let pieces = turns.flatMap(Self.pieces)
        // 짧은 말의 특징은 흔들려서, 갈라 볼 때는 쓰지 않고 가른 뒤에 가까운 쪽에 붙인다
        let long = pieces.indices.filter { pieces[$0].end - pieces[$0].start >= VoiceFeatures.clear }
        guard !long.isEmpty else { return turns }
        let features = try await VoiceFeatures.open(url, usesGPU: usesGPU)
        func voices(_ indices: [Int]) async throws -> [Int: [Float]] {
            Dictionary(uniqueKeysWithValues: zip(indices, try await features.vectors(indices.map { pieces[$0].start..<pieces[$0].end })))
        }
        var known = try await voices(long)
        let groups = Self.groups(pieces, known, limit: limit)
        guard groups.count > Set(turns.map(\.speaker)).count else { return turns }
        // 갈라진 사람의 짧은 말도 목소리를 들어 보고 붙인다
        let halves = Dictionary(grouping: groups, by: { pieces[$0[0]].speaker }).filter { $0.value.count > 1 }
        known.merge(try await voices(pieces.indices.filter { known[$0] == nil && halves[pieces[$0].speaker] != nil })) { $1 }
        return Self.renumbered(pieces, known, halves)
    }

    /// 긴 말은 4초쯤으로 잘라 본다. 묶인 두 사람이 이어 말하면 한 구간으로 붙어 있다.
    static func pieces(_ turn: SpeakerTurn) -> [SpeakerTurn] {
        let count = max(1, Int(((turn.end - turn.start) / 4).rounded()))
        let step = (turn.end - turn.start) / Double(count)
        return (0..<count).map { SpeakerTurn(speaker: turn.speaker, start: turn.start + Double($0) * step, end: turn.start + Double($0 + 1) * step) }
    }

    /// 사람마다 말의 번호를 모은다. 뚜렷이 갈리는 사람은 여럿으로 나뉜다.
    static func groups(_ pieces: [SpeakerTurn], _ voices: [Int: [Float]], limit: Int?) -> [[Int]] {
        var waiting = Dictionary(grouping: voices.keys.sorted(), by: { pieces[$0].speaker }).sorted { $0.key < $1.key }.map(\.value)
        var done: [[Int]] = []
        while let group = waiting.popLast() {
            if limit.map({ waiting.count + done.count + 1 < $0 }) ?? true, let (a, b) = halves(group, pieces, voices) { waiting += [a, b] } else { done.append(group) }
        }
        return done
    }

    private static func halves(_ group: [Int], _ pieces: [SpeakerTurn], _ voices: [Int: [Float]]) -> ([Int], [Int])? {
        let points = group.map { voices[$0] ?? [] }
        guard group.count >= 4, let first = points.indices.max(by: { near(points[$0], points[0]) > near(points[$1], points[0]) }),
              let second = points.indices.max(by: { near(points[$0], points[first]) > near(points[$1], points[first]) }) else { return nil }
        var centers = [points[first], points[second]], sides: [Int] = []
        for _ in 0..<20 {
            let next = points.map { near($0, centers[0]) >= near($0, centers[1]) ? 0 : 1 }
            guard next != sides, Set(next).count == 2 else { break }
            sides = next
            centers = [0, 1].map { side in VoiceFeatures.center(points.indices.filter { sides[$0] == side }.map { points[$0] }) }
        }
        guard sides.count == points.count else { return nil }
        let apart = zip(points, sides).reduce(0) { $0 + near($1.0, centers[$1.1]) - near($1.0, centers[1 - $1.1]) } / Double(points.count)
        let split = [0, 1].map { side in points.indices.filter { sides[$0] == side }.map { group[$0] } }
        guard apart > gap, split.allSatisfy({ $0.reduce(0) { $0 + pieces[$1].end - pieces[$1].start } >= least }) else { return nil }
        return (split[0], split[1])
    }

    private static func renumbered(_ pieces: [SpeakerTurn], _ voices: [Int: [Float]], _ halves: [Int: [[Int]]]) -> [SpeakerTurn] {
        struct Voice: Hashable { let speaker: Int; let half: Int }
        let centers = halves.mapValues { $0.map { VoiceFeatures.center($0.map { voices[$0] ?? [] }) } }
        var numbers: [Voice: Int] = [:]
        return pieces.enumerated().reduce(into: []) { result, item in
            let (index, piece) = item
            let half = centers[piece.speaker].flatMap { centers in voices[index].flatMap { voice in centers.indices.max { near(voice, centers[$0]) < near(voice, centers[$1]) } } } ?? 0
            let voice = Voice(speaker: piece.speaker, half: half), number = numbers[voice] ?? numbers.count + 1
            numbers[voice] = number
            if let last = result.last, last.speaker == number, piece.start - last.end < 0.001 {
                result[result.count - 1].end = piece.end
            } else {
                result.append(SpeakerTurn(speaker: number, start: piece.start, end: piece.end))
            }
        }
    }

    private static func near(_ a: [Float], _ b: [Float]) -> Double { 1 - VoiceMerger.distance(a, b) }
}
