import CryptoKit
import Foundation

/// 요청을 대신 맡아 앱이 뒤로 가거나 꺼져도 답을 받아 두는 길. 아이폰에서만 쓴다.
/// 맥은 앱이 계속 떠 있어 보통 세션으로 보낸다.
public protocol Courier: Sendable {
    /// 받아 둔 답이 있으면 그것을, 같은 이름의 요청이 가고 있으면 그 답을 기다려 돌려준다. 그래서 다시 켜도 두 번 보내지 않는다.
    /// - Parameters:
    ///   - name: 파일 이름으로 쓸 수 있는 글자만 쓴다. 같은 내용이면 같은 이름이어야 한다.
    ///   - body: 새로 보낼 때만 부른다. 본문을 담은 파일을 만들어 돌려주면 다 쓴 뒤 지운다.
    /// - Returns: 답과 HTTP 상태 번호. 받아 두는 것은 성공한 답뿐이다.
    func send(_ request: URLRequest, name: String, body: @Sendable () async throws -> URL) async throws -> (Data, Int)
}

/// 회의 하나의 요청을 맡기는 곳
public struct Dispatch: Sendable {
    let courier: any Courier
    /// 이 회의의 요청 이름 앞에 붙는다. 회의가 끝나면 이것으로 찾아 지운다.
    let prefix: String

    public init(_ courier: any Courier, prefix: String) {
        self.courier = courier
        self.prefix = prefix
    }

    func name(_ kind: String, _ content: some Sequence<String>) -> String {
        let digest = SHA256.hash(data: Data(content.joined(separator: "\n").utf8))
        return "\(prefix)-\(kind)-" + digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// 잠깐 바쁜 것이면 `retryDelays`만큼 쉬고 다시 보낸다.
    func send(_ request: URLRequest, name: String, retryDelays: [Double], isBusy: (Int, Data) -> Bool, body: @Sendable () async throws -> URL) async throws -> (Data, Int) {
        var attempt = 0
        while true {
            try Outbound.check()
            let (data, code) = try await courier.send(request, name: name, body: body)
            guard !(200..<300).contains(code), attempt < retryDelays.count, isBusy(code, data) else { return (data, code) }
            try await Task.sleep(for: .seconds(retryDelays[attempt] * Double.random(in: 0.8...1.2)))
            attempt += 1
        }
    }
}
