import Foundation

/// 회의에 온 사람의 이름. 녹음 전이나 녹음 중에 적는다. 내 쪽에는 내가 늘 있으므로 "나"는 적지 않고, 셀 때만 더한다.
public struct Attendees: Codable, Sendable, Equatable {
    /// 마이크로 함께 말하는 사람. 나는 빼고 적는다
    public private(set) var mine: [String]
    /// 화상회의 건너편 사람
    public private(set) var remote: [String]

    public init(mine: [String] = [], remote: [String] = []) {
        (self.mine, self.remote) = ([], [])
        for name in mine { add(name, isRemote: false) }
        for name in remote { add(name, isRemote: true) }
    }

    public var all: [String] { mine + remote }
    public var isEmpty: Bool { all.isEmpty }
    public func names(isRemote: Bool) -> [String] { isRemote ? remote : mine }

    /// 적은 이름으로 본 사람 수. 이름을 적지 않은 쪽은 모르는 것이라 nil이다. 내 쪽은 나를 더한다
    public func people(isRemote: Bool) -> Int? {
        let names = names(isRemote: isRemote)
        return names.isEmpty ? nil : names.count + (isRemote ? 0 : 1)
    }

    /// 쉼표나 줄바꿈으로 나눈 이름을 넣는다. 이미 있는 이름, "나", "화자 1"처럼 앱이 붙이는 이름은 넣지 않는다.
    public mutating func add(_ text: String, isRemote: Bool) {
        for part in text.split(whereSeparator: { ",，、".contains($0) || $0.isNewline }) {
            let name = String(part.trimmingCharacters(in: .whitespaces).prefix(30))
            guard !name.isEmpty, name != SpeakerNames.me, !SpeakerNames.isPlaceholder(name), !all.contains(name) else { continue }
            if isRemote { remote.append(name) } else { mine.append(name) }
        }
    }

    public mutating func remove(_ name: String) {
        mine.removeAll { $0 == name }
        remote.removeAll { $0 == name }
    }

    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        self.init(mine: try box.decodeIfPresent([String].self, forKey: .mine) ?? [], remote: try box.decodeIfPresent([String].self, forKey: .remote) ?? [])
    }
}
