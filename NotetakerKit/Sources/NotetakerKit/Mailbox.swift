import Foundation
import Synchronization

/// 아이폰과 맥이 회의를 주고받는 우편함. 내 iCloud의 앱 전용 보관함 안에 있는 폴더 둘이다.
///
/// 넣은 것은 시스템이 올리고, 다른 기기의 시스템이 내려받는다. 받는 쪽이 온전히 저장한 뒤 지운다.
/// 시험에서는 보통 폴더를 준다. iCloud 상태를 물으면 답이 없으므로 다 올라가고 다 내려온 것으로 본다.
public final class Mailbox: Sendable {
    public static let container = "iCloud.\(AppID.value)"

    enum Box: String, CaseIterable { case toMac = "to-mac", toPhone = "to-phone" }

    public enum Problem: LocalizedError, Equatable {
        case signedOut, unavailable, full, other(String)

        public var errorDescription: String? {
            switch self {
            case .signedOut: "iCloud에 로그인되어 있지 않거나 iCloud Drive가 꺼져 있습니다."
            case .unavailable: "iCloud 보관함을 열지 못했습니다."
            case .full: "iCloud 저장 공간이 모자라 올리지 못하고 있습니다."
            case .other(let reason): "iCloud에 올리지 못하고 있습니다. \(reason)"
            }
        }
    }

    let root: URL
    /// 폴더에는 아직 나타나지 않았지만 iCloud에 있다고 알려진 것
    private let announced = Mutex<Set<URL>>([])

    public init(root: URL) { self.root = root }

    /// 내 iCloud의 우편함. 처음 부를 때 오래 걸릴 수 있어 주 스레드에서 부르지 않는다.
    @concurrent public static func cloud() async throws -> Mailbox {
        guard FileManager.default.ubiquityIdentityToken != nil else { throw Problem.signedOut }
        guard let url = FileManager.default.url(forUbiquityContainerIdentifier: container) else { throw Problem.unavailable }
        return Mailbox(root: url.appending(path: "Mail", directoryHint: .isDirectory))
    }

    /// 앱이 쓸 우편함. 시험할 때(NOTETAKER_HOME)는 NOTETAKER_MAILBOX로 준 보통 폴더만 쓰고, 주지 않았으면 nil이다.
    public static func standard() async throws -> Mailbox? {
        #if DEBUG || !os(iOS)
        let environment = ProcessInfo.processInfo.environment
        if let path = environment["NOTETAKER_MAILBOX"], !path.isEmpty { return Mailbox(root: URL(filePath: path, directoryHint: .isDirectory)) }
        if environment["NOTETAKER_HOME"] != nil { return nil }
        #endif
        return try await cloud()
    }

    /// iCloud가 아닌 보통 폴더라 바뀐 것을 알려 주지 않는다
    public var isPlain: Bool { !FileManager.default.isUbiquitousItem(at: root.deletingLastPathComponent()) && !root.path.contains("/Mobile Documents/") }

    func announce(_ urls: [URL]) { announced.withLock { $0 = Set(urls.map(\.standardizedFileURL)) } }

    private func folder(_ box: Box) -> URL { root.appending(path: box.rawValue, directoryHint: .isDirectory) }
    func url(_ name: String, in box: Box) -> URL { folder(box).appending(path: name) }

    func names(in box: Box) -> Set<String> {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder(box).path)) ?? []
        // 아직 내려받지 않은 파일은 ".이름.icloud"로 보이기도 한다
        let here = files.map { $0.hasPrefix(".") && $0.hasSuffix(".icloud") ? String($0.dropFirst().dropLast(7)) : $0 }.filter { !$0.hasPrefix(".") }
        let place = folder(box).standardizedFileURL.path
        let far = announced.withLock { $0.filter { $0.deletingLastPathComponent().path == place }.map(\.lastPathComponent) }
        return Set(here).union(far)
    }

    /// 파일을 우편함으로 옮긴다. 이름 바꾸기 한 번이라 반쯤 들어간 것은 없다. 같은 이름이 있으면 같은 내용이므로 그대로 둔다.
    func put(_ file: URL, as name: String, in box: Box) throws {
        let place = url(name, in: box)
        try FileManager.default.createDirectory(at: folder(box), withIntermediateDirectories: true)
        // iCloud가 알려 준 목록은 늦을 수 있다. 받는 쪽이 이미 가져간 것을 있다고 믿으면 편지가 사라지므로 폴더만 본다
        guard !FileManager.default.fileExists(atPath: place.path) else { return try FileManager.default.removeItem(at: file) }
        if FileManager.default.isUbiquitousItem(at: root) { try FileManager.default.setUbiquitous(true, itemAt: file, destinationURL: place) } else { try FileManager.default.moveItem(at: file, to: place) }
    }

    /// 다 내려온 것을 `copy`로 복사한다. 아직이면 내려받기를 시작하고 false를 돌려준다.
    func fetch(_ name: String, in box: Box, to copy: URL) throws -> Bool {
        var place = url(name, in: box)
        place.removeAllCachedResourceValues()
        let status = (try? place.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?.ubiquitousItemDownloadingStatus
        if status == .notDownloaded || !FileManager.default.fileExists(atPath: place.path) {
            try? FileManager.default.startDownloadingUbiquitousItem(at: place)
            return false
        }
        var problem: NSError?, failure: (any Error)?
        NSFileCoordinator().coordinate(readingItemAt: place, options: .withoutChanges, error: &problem) { url in
            do { try FileManager.default.copyItem(at: url, to: copy) } catch { failure = error }
        }
        if let error = problem ?? failure { throw error }
        return true
    }

    func remove(_ name: String, in box: Box) throws {
        let place = url(name, in: box)
        announced.withLock { _ = $0.remove(place.standardizedFileURL) }
        var problem: NSError?, failure: (any Error)?
        NSFileCoordinator().coordinate(writingItemAt: place, options: .forDeleting, error: &problem) { url in
            do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {} catch { failure = error }
        }
        if let error = problem ?? failure { throw error }
    }

    enum Upload: Equatable { case waiting, uploaded, failed(Problem) }

    func upload(_ name: String, in box: Box) -> Upload {
        var place = url(name, in: box)
        place.removeAllCachedResourceValues()
        guard let values = try? place.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemUploadingErrorKey]), values.isUbiquitousItem == true else { return .uploaded }
        if values.ubiquitousItemIsUploaded == true { return .uploaded }
        guard let error = values.ubiquitousItemUploadingError else { return .waiting }
        return .failed(error.code == CocoaError.ubiquitousFileNotUploadedDueToQuota.rawValue ? .full : .other(error.localizedDescription))
    }
}

/// iCloud 우편함에 무엇이 오거나 사라졌는지 지켜본다.
@MainActor public final class MailWatch {
    private let query = NSMetadataQuery()
    private var observers: [any NSObjectProtocol] = []
    /// iCloud에 무엇이 있는지 한 번은 다 봤다
    public private(set) var hasGathered = false

    public init(_ mailbox: Mailbox, onChange: @escaping @MainActor () -> Void) {
        query.searchScopes = [NSMetadataQueryUbiquitousDataScope]
        query.predicate = NSPredicate(format: "%K LIKE '*'", NSMetadataItemFSNameKey)
        query.notificationBatchingInterval = 1
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    mailbox.announce(self.urls)
                    self.hasGathered = true
                    onChange()
                }
            })
        }
        query.start()
    }

    private var urls: [URL] {
        query.disableUpdates()
        defer { query.enableUpdates() }
        return query.results.compactMap { ($0 as? NSMetadataItem)?.value(forAttribute: NSMetadataItemURLKey) as? URL }
    }

    public func stop() {
        query.stop()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }
}
