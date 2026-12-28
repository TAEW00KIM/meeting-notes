#if os(macOS)
import Foundation
import Synchronization

/// 명령줄 도구를 한 번 부른다. 셸을 거치지 않고, 넘길 글은 표준 입력으로만 준다(인자는 다른 프로그램에서도 보인다).
enum ToolRunner {
    struct Output: Sendable {
        var lines: [String]
        var errors: String
        var code: Int32
    }

    struct TimedOut: Error {}

    /// - Parameter accept: 나온 줄을 바로 본다. false를 돌려주면 도구를 끈다.
    static func run(
        _ tool: URL, _ arguments: [String], environment: [String: String], folder: URL, input: String = "", timeout: Double,
        accept: @escaping @Sendable (String) -> Bool = { _ in true }
    ) async throws -> Output {
        let process = Process(), stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.executableURL = tool
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = folder
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        // 도구가 먼저 끝나 관이 닫혀도 앱이 SIGPIPE로 죽지 않게 한다
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        let isLate = Mutex(false)
        let stop: @Sendable () -> Void = {
            guard process.isRunning else { return }
            process.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        }
        let output = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { (done: CheckedContinuation<Output, any Error>) in
                let reading = DispatchGroup(), queue = DispatchQueue.global(qos: .userInitiated)
                let lines = Mutex<[String]>([]), errors = Mutex("")
                reading.enter()
                process.terminationHandler = { _ in reading.leave() }
                do { try process.run() } catch {
                    process.terminationHandler = nil
                    return done.resume(throwing: error)
                }
                // 두 관을 함께 읽는다. 하나만 읽으면 다른 관이 가득 차 도구가 멈춘다
                queue.async(group: reading) {
                    var rest = Data()
                    while case let data = stdout.fileHandleForReading.availableData, !data.isEmpty {
                        rest.append(data)
                        while let end = rest.firstIndex(of: 0x0A) {
                            let line = String(decoding: rest[rest.startIndex..<end], as: UTF8.self)
                            rest = Data(rest[rest.index(after: end)...])
                            lines.withLock { $0.append(line) }
                            if !accept(line) { stop() }
                        }
                    }
                    if !rest.isEmpty { lines.withLock { $0.append(String(decoding: rest, as: UTF8.self)) } }
                }
                queue.async(group: reading) {
                    let data = (try? stderr.fileHandleForReading.readToEnd()) ?? Data()
                    errors.withLock { $0 = String(decoding: data, as: UTF8.self) }
                }
                queue.async {
                    try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
                    try? stdin.fileHandleForWriting.close()
                }
                let deadline = DispatchWorkItem { isLate.withLock { $0 = true }; stop() }
                queue.asyncAfter(deadline: .now() + timeout, execute: deadline)
                reading.notify(queue: queue) {
                    deadline.cancel()
                    done.resume(returning: Output(lines: lines.withLock { $0 }, errors: errors.withLock { $0 }, code: process.terminationStatus))
                }
            }
        } onCancel: { stop() }
        try Task.checkCancellation()
        if isLate.withLock({ $0 }) { throw TimedOut() }
        return output
    }
}
#endif
