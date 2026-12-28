import Foundation

/// 말한 쪽. 여럿이 말하면 목소리로 나눠, 마이크 쪽은 person(1), person(2)…, 맥에서 나온 소리는 remote(1), remote(2)…로 둔다.
public enum Speaker: Sendable, Hashable, RawRepresentable, Codable {
    /// 마이크에 혼자 말한 사람
    case me
    /// 맥에서 나온 소리에서 혼자 말한 사람(화상회의 상대)
    case other
    /// 가져온 파일에서 혼자 말한 사람
    case unknown
    case person(Int)
    /// 화상회의 상대가 여럿일 때
    case remote(Int)

    public init?(rawValue: String) {
        switch rawValue {
        case "me": self = .me
        case "other": self = .other
        case "unknown": self = .unknown
        default:
            guard let number = Int(rawValue.drop { !$0.isNumber }) else { return nil }
            switch rawValue.prefix(6) {
            case "person": self = .person(number)
            case "remote": self = .remote(number)
            default: return nil
            }
        }
    }

    public var rawValue: String {
        switch self {
        case .me: "me"
        case .other: "other"
        case .unknown: "unknown"
        case .person(let number): "person\(number)"
        case .remote(let number): "remote\(number)"
        }
    }

    /// 맥에서 나온 소리로 들린 사람인지
    public var isRemote: Bool {
        switch self {
        case .other, .remote: true
        case .me, .unknown, .person: false
        }
    }

    /// 사용자가 이름을 붙이기 전에 보이는 말. 말한 쪽을 모르면 nil
    public var defaultLabel: String? {
        switch self {
        case .me: SpeakerNames.me
        case .other: "화상 상대"
        case .unknown: nil
        case .person(let number): "화자 \(number)"
        case .remote(let number): "상대 \(number)"
        }
    }
}

/// 회의마다 사용자가 붙인 이름. 이름을 "나"로 두면 이 회의록의 주인이 된다.
public struct SpeakerNames: Codable, Sendable, Equatable {
    public static let me = "나"
    private var names: [String: String]

    public init(_ names: [Speaker: String] = [:]) {
        self.names = Dictionary(uniqueKeysWithValues: names.map { ($0.key.rawValue, $0.value) })
    }

    public init(from decoder: any Decoder) throws { names = try decoder.singleValueContainer().decode([String: String].self) }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(names)
    }

    public func label(_ speaker: Speaker) -> String? { names[speaker.rawValue] ?? speaker.defaultLabel }

    /// 이 화자에게 붙인 이름. "나"도 들어간다. 붙이지 않았으면 nil
    public func given(_ speaker: Speaker) -> String? { names[speaker.rawValue] }

    /// 이름을 붙이지 않아 "화자 1"이나 "화상 상대"로 보이는 화자인지
    public func isUnnamed(_ speaker: Speaker) -> Bool { given(speaker) == nil && speaker.defaultLabel.map(Self.isPlaceholder) == true }

    /// 이미 누군가에게 붙인 이름인지
    public func uses(_ name: String) -> Bool { names.values.contains(name) }

    /// 사용자가 붙인 이름. "나"는 뺀다.
    public var custom: [String] { names.values.filter { $0 != Self.me }.sorted() }

    /// 사용자가 붙인 이름이 아니라 앱이 임시로 붙인 이름인지
    public static func isPlaceholder(_ name: String) -> Bool { name.wholeMatch(of: /(화자|상대) \d+/) != nil || name == Speaker.other.defaultLabel }

    /// "나"로 적은 사람
    public var owner: Speaker? { names.first { $0.value == Self.me }.flatMap { Speaker(rawValue: $0.key) } }

    /// 목소리로 찾은 사람을 "나"로 적는다. 사용자가 이미 "나"를 골랐거나 그 사람에게 이름을 붙였으면 그대로 둔다.
    public mutating func findMe(_ speaker: Speaker) {
        guard owner == nil, names[speaker.rawValue] == nil else { return }
        names[speaker.rawValue] = Self.me
    }

    /// 빈 이름이면 처음 이름으로 되돌린다.
    public mutating func set(_ name: String, for speaker: Speaker) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        names[speaker.rawValue] = name.isEmpty || name == speaker.defaultLabel ? nil : name
    }
}
