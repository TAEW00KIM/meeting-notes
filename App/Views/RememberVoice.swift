import NotetakerKit
import SwiftUI

/// 회의에서 누군가를 "나"로 고른 뒤, 그 목소리를 기억할지 묻는다.
struct RememberVoice: ViewModifier {
    @Bindable var owner: OwnerVoice

    func body(content: Content) -> some View {
        content
            .alert("이 사람의 목소리를 내 목소리로 기억할까요?", isPresented: Binding { owner.question != nil } set: { if !$0 { owner.question = nil } }, presenting: owner.question) { question in
                Button("내 목소리로 기억") { Task { await owner.remember(question) } }
                Button("이번 회의만", role: .cancel) {}
            } message: { _ in
                Text("다음 회의부터 이 목소리를 \"나\"로 찾습니다. 내 목소리가 아니면 기억하지 마세요. 목소리의 특징만 \(SendingText.device)에 저장합니다.")
            }
            .background {
                // 한 자리에 알림을 두 개 붙이면 하나만 뜬다
                Color.clear.alert(owner.notice ?? "", isPresented: Binding { owner.notice != nil } set: { if !$0 { owner.notice = nil } }) {}
            }
    }
}
