import Foundation

/// 가져오기 전에 정하는 것
struct ImportRequest: Identifiable {
    let id = UUID()
    let url: URL
    var people: Int?
    var staysLocal: Bool
}
