import NotetakerKit
import SwiftUI

/// 받아쓴 글에서 보여 줄 자리. 첫 번호로 옮겨 가고 나머지도 함께 표시한다. 같은 곳을 다시 눌러도 움직이도록 매번 새 값이다.
struct TranscriptTarget: Equatable {
    let id = UUID()
    let segments: [Int]
}
