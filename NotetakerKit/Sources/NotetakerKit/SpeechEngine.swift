import Foundation

/// 소리를 글로 바꾼 엔진
public enum SpeechEngine: String, Codable, Sendable {
    /// Google 서버
    case gemini
    /// 내려받은 모델. 기기 안
    case nano
    /// macOS에 들어 있는 받아쓰기. 기기 안
    case apple
}

/// 소리 파일 하나를 받아쓴다. 화자는 나누지 않는다.
public protocol SpeechRecognizer: Sendable {
    var engine: SpeechEngine { get }
    /// - Parameter progress: 0에서 1 사이
    func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double)
}

public struct AppleRecognizer: SpeechRecognizer {
    public let engine = SpeechEngine.apple
    public init() {}

    public func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
        guard try await AudioDecoder.hasSound(url) else { return ([], 0) }
        return try await FileTranscriber.transcribe(url, speaker: speaker, glossary: glossary, progress: progress)
    }
}

public struct NanoRecognizer: SpeechRecognizer {
    public let engine = SpeechEngine.nano
    public init() {}

    public func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
        try await NanoTranscriber.transcribe(url, speaker: speaker, progress: progress)
    }
}

/// 차례대로 써 볼 엔진. 앞의 것이 안 되면 다음 것으로 넘어가 글이 비는 일이 없게 한다.
public struct SpeechEngines: Sendable {
    /// 녹음을 밖으로 보내는 엔진. 키가 없으면 nil
    public var cloud: (any SpeechRecognizer)?
    public var local: [any SpeechRecognizer]

    public init(cloud: (any SpeechRecognizer)? = nil, local: [any SpeechRecognizer] = [AppleRecognizer()]) {
        self.cloud = cloud
        self.local = local
    }

    /// 모델을 내려받아 두었으면 그것부터 쓴다.
    public static func onDevice() -> [any SpeechRecognizer] { NanoModel.isReady ? [NanoRecognizer(), AppleRecognizer()] : [AppleRecognizer()] }
}
