import Foundation

/// 최근 삭제에 있는 회의
public struct DeletedMeeting: Sendable, Identifiable, Equatable {
    /// 삭제하고 이만큼(초) 지나면 기한이 지난 것으로 본다
    public static let keeping: TimeInterval = 30 * 86_400
    /// 기한이 지난 것을 처음 본 뒤 이만큼(초) 더 두었다가 지운다. 날짜를 앞당긴 채 앱을 열었을 수 있다
    static let grace: TimeInterval = 86_400

    public let meeting: Meeting
    public let folder: MeetingStore.Folder
    /// nil이면 언제 삭제했는지 알 수 없어 스스로 지우지 않는다
    public let deletedAt: Date?
    /// 회의 폴더를 담은 묶음
    let bundle: URL

    public var id: String { bundle.lastPathComponent }

    /// 완전히 지워지기까지 남은 날. 하루가 안 남았으면 1
    public func daysLeft(now: Date = .now) -> Int? {
        deletedAt.map { max(1, Int(((Self.keeping - now.timeIntervalSince($0)) / 86_400).rounded(.up))) }
    }
}

/// 최근 삭제. 저장 폴더 안의 숨김 폴더라 `loadAll`을 쓰는 목록, 검색, 이어 하기에는 나오지 않는다.
///
///     .최근 삭제/1798000000-<UUID>/2026-12-22 1430 예약 서비스 배포/
///
/// 삭제한 시각은 묶음 이름에 적고 회의 폴더는 손대지 않는다. 옮기기가 이름 바꾸기 한 번이라 도중에 꺼져도 회의는 어느 한쪽에 온전히 있다.
extension MeetingStore {
    private static let erasing = "지움-"
    private static let overdue = ".기한 지남 "
    /// 이보다 앞선 시각은 시계가 맞지 않을 때 적힌 것으로 본다(2026-01-01)
    private static let earliest = Date(timeIntervalSince1970: 1_767_225_600)

    var deletedRoot: URL { root.appending(path: ".최근 삭제", directoryHint: .isDirectory) }

    public func moveToDeleted(_ folder: Folder, now: Date = .now) throws {
        // 시계가 뒤로 틀어진 채 삭제했으면 시계를 맞추자마자 30일이 지난 것이 된다. 회의보다 앞선 시각은 적지 않는다
        let date = max(now, meeting(in: folder)?.startedAt ?? now)
        let bundle = deletedRoot.appending(path: "\(Int(date.timeIntervalSince1970))-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        do {
            try FileManager.default.moveItem(at: folder.url, to: bundle.appending(path: folder.url.lastPathComponent, directoryHint: .isDirectory))
        } catch {
            removeIfEmpty(bundle)
            throw error
        }
    }

    /// 최근에 삭제한 것부터
    public func deleted(now: Date = .now) -> [DeletedMeeting] {
        bundles.filter { !Self.isErasing($0) }.flatMap { bundle in
            children(of: bundle).compactMap { url in
                let folder = Folder(url: url)
                return meeting(in: folder).map { DeletedMeeting(meeting: $0, folder: folder, deletedAt: Self.deletedAt(bundle, now: now), bundle: bundle) }
            }
        }
        .sorted { ($0.deletedAt ?? .distantPast, $0.meeting.startedAt) > ($1.deletedAt ?? .distantPast, $1.meeting.startedAt) }
    }

    /// 원래 이름으로 되돌린다. 같은 이름의 폴더가 있으면 번호를 붙인다.
    public func restore(_ item: DeletedMeeting) throws -> Folder {
        let folder = unused(item.folder.url.lastPathComponent)
        try FileManager.default.moveItem(at: item.folder.url, to: folder.url)
        clearMarks(in: item.bundle)
        removeIfEmpty(item.bundle)
        return folder
    }

    /// 완전히 지운다. 되돌릴 수 없다.
    public func erase(_ item: DeletedMeeting) throws { try erase(item.bundle) }

    /// 삭제한 지 30일이 지난 것을, 처음 본 뒤 하루 더 두었다가 완전히 지운다. 삭제한 시각을 읽을 수 없거나 아직 오지 않은 시각이면 남긴다.
    ///
    /// 하루는 날짜와 `uptime` 둘 다로 잰다. 기기를 켠 뒤 흐른 시간은 날짜를 돌려도 바뀌지 않는다. 다시 켜면 0부터 세므로
    /// 적어 둔 값보다 하루 넘게 크면 실제로도 하루가 넘게 지난 것이다. 날짜를 되돌려 기한 전이 되면 본 것을 없던 일로 한다.
    /// - Parameter uptime: 기기를 켠 뒤 흐른 시간(초). 잠든 동안도 센다
    public func eraseExpired(now: Date = .now, uptime: TimeInterval = Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9) {
        for bundle in bundles {
            if Self.isErasing(bundle) {
                try? FileManager.default.removeItem(at: bundle)
                continue
            }
            guard let date = Self.deletedAt(bundle, now: now), now.timeIntervalSince(date) >= DeletedMeeting.keeping else {
                clearMarks(in: bundle)
                continue
            }
            let marks = marks(in: bundle)
            if marks.count == 1, let mark = Self.times(marks[0]), mark.date <= now, mark.uptime <= uptime {
                if now.timeIntervalSince(mark.date) >= DeletedMeeting.grace, uptime - mark.uptime >= DeletedMeeting.grace { try? erase(bundle) }
            } else {
                // 처음 봤거나, 그 뒤 날짜를 되돌렸거나 기기를 다시 켰다. 지금부터 하루를 센다. 적지 못하면 지우지 않는다
                clearMarks(in: bundle)
                try? Data().write(to: bundle.appending(path: "\(Self.overdue)\(Int(now.timeIntervalSince1970)) \(Int(uptime))"))
            }
        }
    }

    private func marks(in bundle: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: bundle, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.precomposedStringWithCanonicalMapping.hasPrefix(Self.overdue) }
    }

    private func clearMarks(in bundle: URL) { for mark in marks(in: bundle) { try? FileManager.default.removeItem(at: mark) } }

    private static func times(_ mark: URL) -> (date: Date, uptime: TimeInterval)? {
        let parts = mark.lastPathComponent.precomposedStringWithCanonicalMapping.dropFirst(overdue.count).split(separator: " ").compactMap { Int($0) }
        return parts.count == 2 ? (Date(timeIntervalSince1970: Double(parts[0])), Double(parts[1])) : nil
    }

    /// 지우다가 꺼지면 녹음만 사라진 회의가 목록에 남는다. 이름부터 바꿔 목록에서 빼고, 못 지운 것은 다음에 마저 지운다.
    private func erase(_ bundle: URL) throws {
        // 묻는 사이 30일이 지나 이미 지워졌다
        guard FileManager.default.fileExists(atPath: bundle.path) else { return }
        let doomed = deletedRoot.appending(path: Self.erasing + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: bundle, to: doomed)
        try? FileManager.default.removeItem(at: doomed)
    }

    private var bundles: [URL] { children(of: deletedRoot) }

    private func children(of url: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
    }

    private static func isErasing(_ bundle: URL) -> Bool {
        let name = bundle.lastPathComponent.precomposedStringWithCanonicalMapping
        return name.hasPrefix(erasing) && UUID(uuidString: String(name.dropFirst(erasing.count))) != nil
    }

    private static func deletedAt(_ bundle: URL, now: Date) -> Date? {
        let parts = bundle.lastPathComponent.split(separator: "-", maxSplits: 1)
        guard parts.count == 2, UUID(uuidString: String(parts[1])) != nil, let seconds = Int(parts[0]) else { return nil }
        let date = Date(timeIntervalSince1970: Double(seconds))
        return date >= earliest && date <= now ? date : nil
    }

    /// rmdir은 비어 있지 않으면 실패한다
    private func removeIfEmpty(_ bundle: URL) { rmdir(bundle.path) }
}
