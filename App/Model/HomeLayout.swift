import AppKit
import NotetakerKit
import Observation
import UniformTypeIdentifiers

/// 첫 화면 구성. 설정에서 고른다.
enum HomeLayout: String, CaseIterable, Identifiable {
    case list, home

    var id: Self { self }
    var name: String { self == .list ? "목록과 회의를 나란히" : "전체 목록과 할 일 먼저" }
}
