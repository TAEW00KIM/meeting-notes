import SwiftUI

/// 사용자가 방금 한 일이 실패했을 때. 녹음 화면이 떠 있으면 그 위에서 보여야 해서 두 곳에 붙인다.
struct ProblemAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    var isActive = true

    func body(content: Content) -> some View {
        content.alert("알림", isPresented: Binding { isActive && model.alert != nil } set: { if !$0 { model.alert = nil } }) {
            Button("확인", role: .cancel) {}
        } message: { Text(model.alert ?? "") }
    }
}
