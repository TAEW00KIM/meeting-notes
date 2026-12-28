import Network
import NotetakerKit
import os
import UIKit

/// 요청을 시스템에 맡겨 앱이 뒤로 가거나 꺼져도 끝나게 한다. 답은 파일로 받아 두어, 앱이 꺼졌다 켜져도 다시 보내지 않는다.
///
/// 길은 백그라운드 세션 하나다. 뒤에 있을 때(잠금 화면에서 마쳤을 때) 맡긴 것은 시스템이 충전 중이거나 Wi-Fi일 때까지 미룰 수 있다.
/// 그래서 앱이 앞으로 오면 아직 나가지 않은 것을 새로 맡긴다. 보통 세션을 섞으면 넘겨받을 때 같은 요청이 두 번 나갈 수 있다.
@MainActor
final class BackgroundCourier: NSObject, Courier {
    static let shared = BackgroundCourier()
    static let identifier = "\(AppID.value).transfers"
    /// 요청 하나의 한도(초). 백그라운드 세션은 제한 시간을 어떻게 적든 65초쯤 답이 없으면 같은 요청을 스스로 다시 보내고
    /// 그때마다 비용이 든다. 그래서 요청은 그 안에 답이 오기 시작하게 만들고, 한도를 짧게 두어 되풀이가 쌓이지 않게 한다.
    private static let limit = 900.0
    /// 앱을 보고 있는데 이만큼(초) 아무것도 오가지 않으면 그만둔다
    static var patience = 300

    private let folder = URL.applicationSupportDirectory.appending(path: "\(AppID.value)/transfers", directoryHint: .isDirectory)
    private var session = URLSession.shared
    private var running: [String: URLSessionTask] = [:]
    /// 뒤에서 맡겨 시스템이 미룰 수 있는 요청
    private var deferred: Set<String> = []
    /// 앞서 켰을 때 맡긴 요청
    private var adopted: Set<String> = []
    /// 스스로 거둔 전송. 늦게 온 답도 쓰지 않는다
    private var dropped: Set<ObjectIdentifier> = []
    private var received: [ObjectIdentifier: Data] = [:]
    private var waiting: [String: [CheckedContinuation<(Data, Int), any Error>]] = [:]
    private let log = Logger(subsystem: AppID.value, category: "전송")
    private var adoption: Task<Void, Never>?
    private var finishedEvents: (() -> Void)?

    private override init() {
        super.init()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        configuration.timeoutIntervalForResource = Self.limit
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
        adoption = Task {
            for task in await session.allTasks where task.state != .completed {
                guard let name = task.taskDescription, running[name] == nil else { continue }
                log.info("이어받음 \(name, privacy: .public) 상태 \(task.state.rawValue) 보낸 양 \(task.countOfBytesSent)")
                running[name] = task
                adopted.insert(name)
                deferred.insert(name)
            }
        }
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification).map({ _ in () }) { await self?.hurry() }
        }
    }

    private func answer(_ name: String) -> URL { folder.appending(path: name + ".answer") }
    private func body(_ name: String) -> URL { folder.appending(path: name + ".body") }

    func send(_ request: URLRequest, name: String, body make: @Sendable () async throws -> URL) async throws -> (Data, Int) {
        await adoption?.value
        let wasAdopted = adopted.contains(name)
        do {
            return try await deliver(request, name, make)
        } catch let error as URLError where wasAdopted {
            // 앱을 밀어서 끄면 시스템이 맡긴 전송을 취소한다. 그 소식이 이제 온 것이니 한 번 새로 보낸다
            guard error.code == .networkConnectionLost else { throw error }
            return try await deliver(request, name, make)
        }
    }

    private func deliver(_ request: URLRequest, _ name: String, _ make: @Sendable () async throws -> URL) async throws -> (Data, Int) {
        // 보낸 적이 있는데 가고 있지 않으면, 꺼진 사이에 온 답이 곧 전해질 수 있다. 다시 켠 뒤 3초 넘게 걸리기도 한다
        for _ in 0..<60 where running[name] == nil && !isAnswered(name) && FileManager.default.fileExists(atPath: body(name).path) {
            try await Task.sleep(for: .milliseconds(200))
        }
        if let data = try? Data(contentsOf: answer(name)) { return (data, 200) }
        if running[name] == nil {
            // 백그라운드 세션은 연결되지 않아도 알리지 않고 기다리기만 한다. 닿지 않으면 바로 알려 기기에서 받아쓰게 한다
            try await reach(request)
            let made = try await make()
            // 준비하는 사이에 답이 왔으면 보내지 않는다
            if let data = try? Data(contentsOf: answer(name)) {
                try? FileManager.default.removeItem(at: made)
                return (data, 200)
            }
            try? FileManager.default.removeItem(at: body(name))
            try FileManager.default.moveItem(at: made, to: body(name))
            start(request, name)
        }
        let watch = Task { await giveUpIfStuck(name) }
        defer { watch.cancel() }
        return try await withCheckedThrowingContinuation { waiting[name, default: []].append($0) }
    }

    /// 서버에 닿는지만 본다. 키도 본문도 보내지 않으며, 어떤 답이든 오면 된다.
    private func reach(_ request: URLRequest) async throws {
        guard await Self.isOnline() else { throw URLError(.notConnectedToInternet) }
        guard let url = request.url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        parts.path = "/"
        parts.query = nil
        guard let root = parts.url else { return }
        var probe = URLRequest(url: root, timeoutInterval: 15)
        probe.httpMethod = "HEAD"
        _ = try await URLSession.shared.data(for: probe)
    }

    private func giveUpIfStuck(_ name: String) async {
        var moved: Int64 = -1, idle = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let task = running[name] else { return }
            let now = task.countOfBytesSent + task.countOfBytesReceived
            if now != moved { moved = now; idle = 0 } else if UIApplication.shared.applicationState == .active { idle += 5 }
            if idle >= Self.patience { return drop(name, URLError(.timedOut)) }
        }
    }

    private func isAnswered(_ name: String) -> Bool { FileManager.default.fileExists(atPath: answer(name).path) }

    private func start(_ request: URLRequest, _ name: String) {
        let task = session.uploadTask(with: request, fromFile: body(name))
        task.taskDescription = name
        running[name] = task
        if UIApplication.shared.applicationState == .background { deferred.insert(name) } else { deferred.remove(name) }
        task.resume()
    }

    /// 앱이 앞으로 왔다. 시스템이 미루고 있던 요청은 새로 맡겨 바로 보낸다.
    private func hurry() async {
        await adoption?.value
        guard !deferred.isEmpty else { return }
        // 멈춰 있던 동안 보낸 양이 이제 전해진다. 이미 나가고 있는 것을 또 보내지 않게 잠깐 기다렸다 본다
        try? await Task.sleep(for: .seconds(2))
        guard UIApplication.shared.applicationState == .active else { return }
        for name in deferred {
            guard let task = running[name], task.state == .running, task.countOfBytesSent == 0, let request = task.originalRequest,
                  FileManager.default.fileExists(atPath: body(name).path) else { continue }
            log.info("미뤄진 것을 새로 맡김 \(name, privacy: .public)")
            start(request, name)
            task.cancel()
        }
        deferred = []
    }

    /// 전송을 그만두고 기다리던 쪽에 알린다.
    private func drop(_ name: String, _ error: any Error) {
        if let task = running[name] { cancel(task) }
        settle(name, .failure(error))
    }

    private func settle(_ name: String, _ result: Result<(Data, Int), any Error>) {
        running[name] = nil
        deferred.remove(name)
        adopted.remove(name)
        try? FileManager.default.removeItem(at: body(name))
        for waiter in waiting.removeValue(forKey: name) ?? [] { waiter.resume(with: result) }
    }

    /// 이 회의의 전송을 그만둔다.
    /// - Parameter keepsAnswers: 받아 둔 답은 남긴다. 조각 하나가 실패했을 때, 다시 하면 성공한 조각은 또 보내지 않는다.
    func forget(_ prefix: String, keepsAnswers: Bool = false) {
        for name in Array(running.keys) where name.hasPrefix(prefix) { drop(name, CancellationError()) }
        guard !keepsAnswers else { return }
        for file in files where file.lastPathComponent.hasPrefix(prefix) { try? FileManager.default.removeItem(at: file) }
    }

    /// 지운 회의의 것이 남아 있으면 치운다.
    func keepOnly(_ prefixes: Set<String>) async {
        await adoption?.value
        func isKnown(_ name: String) -> Bool { prefixes.contains { name.hasPrefix($0) } }
        for name in Array(running.keys) where !isKnown(name) { drop(name, CancellationError()) }
        for file in files where !isKnown(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
    }

    private var files: [URL] { (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }

    /// 전송이 끝나 시스템이 앱을 깨웠다. 답을 다 받은 뒤 `completion`을 부른다.
    func wake(_ completion: @escaping () -> Void) { finishedEvents = completion }

    private static func isOnline() async -> Bool {
        for await path in NWPathMonitor() { return path.status == .satisfied }
        return true
    }

    private func finish(_ task: URLSessionTask, _ error: (any Error)?) {
        let data = received.removeValue(forKey: ObjectIdentifier(task)) ?? Data()
        guard let name = task.taskDescription, dropped.remove(ObjectIdentifier(task)) == nil else { return }
        let code = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        let current = running[name]
        log.info("끝남 \(name, privacy: .public) 번호 \(code) 오류 \((error as? URLError)?.code.rawValue ?? 0)")
        if error == nil, (200..<300).contains(code) {
            // 새로 맡긴 뒤에 앞의 것이 성공했으면 그 답을 쓰고 새것을 거둔다. 꺼진 사이에 온 답도 받아 둔다
            try? data.write(to: answer(name), options: .atomic)
            if let current, current !== task { cancel(current) }
            return settle(name, .success((data, code)))
        }
        // 새로 맡긴 뒤에 앞의 것이 실패했으면 새것을 기다린다
        guard current == nil || current === task else { return }
        // 시스템이 미루기만 하다 한도가 지났다. 나간 적이 없으니 다시 맡긴다
        if (error as? URLError)?.code == .timedOut, task.countOfBytesSent == 0, let request = task.originalRequest, FileManager.default.fileExists(atPath: body(name).path) {
            return start(request, name)
        }
        if let error {
            // 스스로 거둔 것은 여기 오지 않는다. 시스템이 취소한 것이니 연결이 끊긴 것으로 본다
            settle(name, .failure((error as? URLError)?.code == .cancelled ? URLError(.networkConnectionLost) : error))
        } else {
            settle(name, .success((data, code)))
        }
    }

    private func cancel(_ task: URLSessionTask) {
        dropped.insert(ObjectIdentifier(task))
        task.cancel()
    }
}

extension BackgroundCourier: URLSessionDataDelegate {
    // delegateQueue가 main이라 모두 주 스레드에서 불린다
    nonisolated func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        MainActor.assumeIsolated { received[ObjectIdentifier(dataTask), default: Data()].append(data) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        MainActor.assumeIsolated { finish(task, error) }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            finishedEvents?()
            finishedEvents = nil
        }
    }
}
