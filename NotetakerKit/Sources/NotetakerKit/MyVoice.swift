import Foundation

/// 이 기기의 주인이 직접 등록한 목소리. 소리가 아니라 특징값만 있고, 이것으로 말을 되살릴 수는 없다.
public struct MyVoice: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable { case reading, meeting }

    public struct Sample: Codable, Sendable, Equatable {
        public let source: Source
        public let date: Date
        let vector: [Float]
    }

    /// 회의에서 나를 먼저 찾을지. 꺼 두면 등록한 목소리가 있어도 견주지 않는다
    public internal(set) var isOn = false
    /// 특징을 뽑은 모델. 다르면 견줄 수 없어 다시 등록해야 한다
    var model = VoiceFeatures.model
    public internal(set) var samples: [Sample] = []

    /// 이보다 많으면 회의에서 등록한 것부터 오래된 차례로 버린다
    public static let most = 5

    /// 지금 모델로 견줄 수 있는 목소리가 등록되어 있는지
    public var isReady: Bool { center != nil }

    var center: [Float]? { samples.isEmpty || model != VoiceFeatures.model ? nil : VoiceFeatures.center(samples.map(\.vector)) }

    mutating func add(_ sample: Sample) {
        if model != VoiceFeatures.model { (model, samples) = (VoiceFeatures.model, []) }
        samples.append(sample)
        if samples.count > Self.most { samples.remove(at: samples.firstIndex { $0.source == .meeting } ?? 0) }
    }
}

/// 내 목소리를 두는 파일 하나. 회의 폴더와 떨어져 있어 iCloud 우편함, MCP, 회의록 내보내기가 닿지 않고, 백업에서도 뺀다.
/// 다른 사람의 목소리를 두는 자리는 없다.
public struct MyVoiceStore: Sendable {
    let folder: URL
    private var file: URL { folder.appending(path: "my-voice.json") }

    public init(folder: URL) { self.folder = folder }

    /// 시험할 때(NOTETAKER_HOME)는 그 폴더 옆에 따로 둔다
    public static var standard: MyVoiceStore {
        #if DEBUG || !os(iOS)
        if let path = ProcessInfo.processInfo.environment["NOTETAKER_HOME"], !path.isEmpty {
            let home = URL(filePath: path, directoryHint: .isDirectory)
            return MyVoiceStore(folder: home.deletingLastPathComponent().appending(path: home.lastPathComponent + ".voice", directoryHint: .isDirectory))
        }
        #endif
        return MyVoiceStore(folder: .applicationSupportDirectory.appending(path: "\(AppID.value)/voice", directoryHint: .isDirectory))
    }

    public func load() -> MyVoice {
        (try? JSONDecoder().decode(MyVoice.self, from: Data(contentsOf: file))) ?? MyVoice()
    }

    public func setOn(_ isOn: Bool) throws {
        var voice = load()
        voice.isOn = isOn
        try save(voice)
    }

    func add(_ sample: MyVoice.Sample) throws {
        var voice = load()
        voice.add(sample)
        try save(voice)
    }

    /// 등록한 목소리와 켜 둔 설정을 함께 지운다.
    public func remove() throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.removeItem(at: folder)
    }

    private func save(_ voice: MyVoice) throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // 폴더를 먼저 백업에서 뺀 뒤에 적는다
        try Self.keepOutOfBackup(folder)
        var options: Data.WritingOptions = .atomic
        #if os(iOS)
        // 잠긴 채 녹음을 마쳐도 읽을 수 있어야 한다
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try JSONEncoder().encode(voice).write(to: file, options: options)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try Self.keepOutOfBackup(file)
    }

    private static func keepOutOfBackup(_ url: URL) throws {
        var url = url, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
