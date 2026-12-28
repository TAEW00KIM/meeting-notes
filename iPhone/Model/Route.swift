import Foundation

/// 목록에서 들어가는 화면
enum Route: Hashable {
    case meeting(UUID), deleted
}
