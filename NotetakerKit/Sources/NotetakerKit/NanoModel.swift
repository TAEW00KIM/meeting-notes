import CryptoKit
import Foundation

/// 기기 안에서 도는 한국어 받아쓰기 모델(Cohere Transcribe 2.0 Nano를 CoreML로 바꾼 것). 소리는 기기 밖으로 나가지 않는다.
/// 처음 한 번 huggingface.co의 고정된 커밋에서 내려받는다. 출처와 라이선스는 NOTICE.md
public enum NanoModel {
    struct File: Sendable {
        let path: String
        let size: Int
        /// 큰 파일은 SHA-256, 작은 파일은 "git:"으로 시작하는 git 해시
        let hash: String

        init(_ path: String, _ size: Int, _ hash: String) {
            self.path = path
            self.size = size
            self.hash = hash
        }

        func matches(_ url: URL) -> Bool {
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count == size else { return false }
            func hex(_ digest: some Sequence<UInt8>) -> String { digest.map { String(format: "%02x", $0) }.joined() }
            if hash.hasPrefix("git:") { return hex(Insecure.SHA1.hash(data: Data("blob \(size)\0".utf8) + data)) == hash.dropFirst(4) }
            return hex(SHA256.hash(data: data)) == hash
        }
    }

    public struct DownloadError: LocalizedError {
        public var errorDescription: String? { "받아쓰기 모델을 내려받지 못했습니다. 인터넷 연결을 확인하고 다시 시도해 주세요." }
    }

    private static let source = URL(string: "https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml/resolve/e7abe35295a4d6e7cea3d8c81655f7223f10b31f/q8/")!

    /// 커밋을 바꾸면 폴더 이름도 바꿔, 예전 파일과 섞이지 않게 한다.
    static let folder = URL.applicationSupportDirectory.appending(path: "\(AppID.value)/models/cohere-transcribe-2.0-nano-e7abe35", directoryHint: .isDirectory)

    /// 다 받아 확인까지 끝난 폴더만 이 이름을 갖는다.
    public static var isReady: Bool { FileManager.default.fileExists(atPath: folder.path) }

    public static let megabytes = files.reduce(0) { $0 + $1.size } / 1_000_000

    /// 임시 폴더에 받아 해시를 확인한 뒤 제자리로 옮긴다. 중간에 끊기면 받은 파일은 다음에 이어서 쓴다.
    /// - Parameter progress: 0에서 1 사이
    public static func download(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard !isReady else { return }
        let partial = folder.appendingPathExtension("partial")
        let total = Double(files.reduce(0) { $0 + $1.size })
        var done = 0.0
        for file in files {
            try Task.checkCancellation()
            let target = partial.appending(path: file.path)
            if !file.matches(target) {
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                let watcher = Watcher { [done] in progress((done + $0 * Double(file.size)) / total) }
                let (temporary, response) = try await URLSession.shared.download(from: source.appending(path: file.path), delegate: watcher)
                guard (response as? HTTPURLResponse)?.statusCode == 200, file.matches(temporary) else { throw DownloadError() }
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: temporary, to: target)
            }
            done += Double(file.size)
            progress(done / total)
        }
        guard !isReady else { return }
        try FileManager.default.moveItem(at: partial, to: folder)
    }

    /// 내려받은 모델을 지운다.
    public static func remove() throws {
        for url in [folder, folder.appendingPathExtension("partial")] where FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    private final class Watcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let report: @Sendable (Double) -> Void
        private var observation: NSKeyValueObservation?

        init(_ report: @escaping @Sendable (Double) -> Void) { self.report = report }

        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            observation = task.progress.observe(\.fractionCompleted) { [report] progress, _ in report(progress.fractionCompleted) }
        }
    }

    static let files: [File] = [
        .init("alignment_tokenizer.json", 1639617, "git:6945f556ff731cf5188098aaefa083aac70f6ad3"),
        .init("cohere_alignment_head.mlmodelc/analytics/coremldata.bin", 243, "80194757ad5bf93ade57a102ee9c1dd9af4537eb0d7090d47fcd88b0c2100f4f"),
        .init("cohere_alignment_head.mlmodelc/coremldata.bin", 738, "3477c0b78200a83872070a506e9dd0ab75118866750d23a3dccd5e35e4960abe"),
        .init("cohere_alignment_head.mlmodelc/metadata.json", 3485, "git:ab1eb70afefa8e4c0490191dc8a8af4df50ec8fb"),
        .init("cohere_alignment_head.mlmodelc/model.mil", 55308, "git:e24439b81a5cf315601c65c0e28db87ed3ccfd8c"),
        .init("cohere_alignment_head.mlmodelc/weights/weight.bin", 53796416, "f7d7d7f7b0554a406c1955d85b8a018df8e9460b08c18aae1d60f19a93540f2e"),
        .init("cohere_cross_kv.mlmodelc/analytics/coremldata.bin", 243, "d0a57fa09e967b8dc6cf4c7eee3f18573851e5fad59f88ec8d9342c87e544393"),
        .init("cohere_cross_kv.mlmodelc/coremldata.bin", 708, "31d91870cebca71a254aaac74d610a9bfb5255a69e35314b0c4acaf1979fdf56"),
        .init("cohere_cross_kv.mlmodelc/metadata.json", 4245, "git:0afe6f5b39fcde525c9ab1150e46d6b6d06eebc6"),
        .init("cohere_cross_kv.mlmodelc/model.mil", 22127, "git:048e9b6f6ce3a8181d11c75cf76d18667453eb7c"),
        .init("cohere_cross_kv.mlmodelc/weights/weight.bin", 16781184, "9bb78b81803bcbf2e4d194dfebf2e84a96359fc56d94404bab3a80b661d328d7"),
        .init("cohere_decoder_cache_external_v4.mlmodelc/analytics/coremldata.bin", 243, "a41164899ccfa5303fe62d87796f4bf5df43bb415d72abc46f7b88c8b9d0cb08"),
        .init("cohere_decoder_cache_external_v4.mlmodelc/coremldata.bin", 1127, "00c43be36ed504cc3a3b32c1e7b16e8ed41c9d8e55fdcf4a16f7def5a191cbba"),
        .init("cohere_decoder_cache_external_v4.mlmodelc/metadata.json", 8703, "git:3db1b06dd409c10f5e9900d0e14cdcf2a3ef27e8"),
        .init("cohere_decoder_cache_external_v4.mlmodelc/model.mil", 193766, "git:2c37e34a555bd443552b0a05e2a72e4873b96c57"),
        .init("cohere_decoder_cache_external_v4.mlmodelc/weights/weight.bin", 167981120, "466109cd7329c4c821a9dcd6fe100280aa07a64c7f2882a40788243d6403417f"),
        .init("cohere_encoder_v3.mlmodelc/analytics/coremldata.bin", 243, "c467108ec9242bedfdc18019cd433fd7af1aeaeee579b1ca7282f7cb78cc0287"),
        .init("cohere_encoder_v3.mlmodelc/coremldata.bin", 758, "a8a91233101c67e7cf5b20651960075b78cb84ddfefe5ddcbf2ff364c1505192"),
        .init("cohere_encoder_v3.mlmodelc/metadata.json", 3600, "git:328abf9517b200afc48fd468287e640dd9cf0700"),
        .init("cohere_encoder_v3.mlmodelc/model.mil", 1276775, "git:441fb11941de499ccd9363c15f3a47f1fbba28dc"),
        .init("cohere_encoder_v3.mlmodelc/weights/weight.bin", 359977728, "6c7432dab450c7ada136c3b7efaceaac68cbddfba32c0cf664b07e79c8229475"),
        .init("vocab.json", 322131, "git:fc627b9ed1759b38fa65b18ac01be88ef9c35bcc"),
    ]
}
