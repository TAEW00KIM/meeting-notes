import Foundation

/// 다른 주소로 넘기는 답을 따라가지 않는다. 따라가면 열쇠와 회의가 그쪽으로도 간다.
/// 아이폰이 뒤에서 보내는 전송(`BackgroundCourier`)에는 쓸 수 없다. 백그라운드 세션은 묻지 않고 따라간다.
final class StayHere: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
}
