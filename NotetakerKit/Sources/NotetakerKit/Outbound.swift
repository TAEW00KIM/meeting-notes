import Foundation
import Synchronization

/// 회의의 녹음과 글이 기기 밖으로 나가는 문. "이 맥에서만"인 회의는 여기 한 곳에서 막는다.
///
/// Gemini와 Claude로 보내는 코드와 iCloud 우편함에 넣는 코드(`PhoneMail`)는 보내기 직전마다 `check()`를 부른다. 바빠서 다시 보낼 때와 다른 방법으로 넘어갈 때도 지나므로,
/// 처리하는 중에 표시를 켜도 다음 전송부터 막힌다. 어느 회의인지 모르면 보내지 않는다. 새로 보내는 길을 만들면 거기서도 부른다.
public enum Outbound {
    /// 지금 처리하는 회의. `sending`이 정한다
    @TaskLocal private static var meeting: Meeting?
    /// 처리하는 중에 표시를 켠 회의. 처리하는 쪽은 시작할 때의 회의를 들고 있어 따로 둔다
    private static let held = Mutex<Set<UUID>>([])

    /// 이 회의의 녹음과 글을 보내도 되는지. 고른 적이 없는 예전 회의(nil)는 보내지 않는다.
    public static func allows(_ meeting: Meeting) -> Bool {
        meeting.staysLocal == false && !held.withLock { $0.contains(meeting.id) }
    }

    static func check() throws {
        guard let meeting, allows(meeting) else { throw LocalOnly() }
    }

    /// 우편함에 넣기 직전에 부른다. 처리하는 중이 아니어도 어느 회의인지 아는 곳에서 쓴다.
    static func check(_ meeting: Meeting) throws {
        guard allows(meeting) else { throw LocalOnly() }
    }

    /// 안에서 하는 전송이 이 회의의 것임을 알린다.
    public static func sending<T>(_ meeting: Meeting, isolation: isolated (any Actor)? = #isolation, _ work: () async throws -> T) async rethrows -> T {
        try await $meeting.withValue(meeting, operation: work, isolation: isolation)
    }

    /// 사용자가 표시를 바꾼다. 파일에 적는 것까지 함께 해, 처리하는 쪽이 옛 값으로 덮지 못하게 한다.
    public static func mark(_ id: UUID, staysLocal: Bool, save: () throws -> Void) rethrows {
        try held.withLock {
            if staysLocal { $0.insert(id) } else { $0.remove(id) }
            try save()
        }
    }

    /// 처리하는 쪽이 회의를 적을 때 쓴다. 그사이 켠 표시를 지우지 않는다.
    static func save(_ meeting: inout Meeting, _ write: (Meeting) throws -> Void) rethrows {
        try held.withLock {
            if $0.contains(meeting.id) { meeting.staysLocal = true }
            try write(meeting)
        }
    }
}

/// "이 맥에서만"으로 둔 회의를 보내려 했을 때
public struct LocalOnly: LocalizedError, Equatable {
    public init() {}

    #if os(iOS)
    static let device = "이 아이폰"
    #else
    static let device = "이 맥"
    #endif

    public var errorDescription: String? { "\"\(Self.device)에서만\"으로 둔 회의라 글을 보내지 않아 정리하지 않았습니다. 표시를 풀면 정리할 수 있습니다." }
}
