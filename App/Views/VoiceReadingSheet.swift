import NotetakerKit
import SwiftUI

/// 짧은 글을 읽어 내 목소리를 등록한다.
struct VoiceReadingSheet: View {
    @Environment(\.dismiss) private var dismiss
    let owner: OwnerVoice

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("내 목소리 등록").font(.title3.bold())
            Text("조용한 곳에서 평소 회의하듯 읽어 주세요. 15초쯤 걸립니다.").foregroundStyle(.secondary)
            Text(VoiceEnroller.script)
                .font(.title3)
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, Space.s)
            status.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            Text("목소리의 특징만 \(SendingText.device)에 저장합니다. 읽은 소리는 저장하지 않습니다.").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button(owner.step == .done ? "닫기" : "취소", role: .cancel) { dismiss() }
                Spacer()
                action
            }
        }
        .padding(Space.l)
        #if os(iOS)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.large])
        #else
        .frame(width: 460)
        #endif
        .onDisappear { Task { await owner.cancelReading() } }
    }

    @ViewBuilder private var status: some View {
        switch owner.step {
        case .ready: EmptyView()
        case .listening:
            HStack {
                ProgressView(value: owner.level).accessibilityLabel("소리 크기")
                Text("\(Int(owner.seconds))초").monospacedDigit().foregroundStyle(.secondary)
            }
        case .working: HStack { ProgressView().controlSize(.small); Text("목소리의 특징을 찾는 중입니다. 처음에는 1분쯤 걸릴 수 있습니다.") }
        case .done: Label("등록했습니다. 다음 회의부터 나를 먼저 찾습니다.", systemImage: "checkmark")
        case .failed(let reason): Text(reason).foregroundStyle(.red)
        }
    }

    @ViewBuilder private var action: some View {
        switch owner.step {
        case .ready: Button("읽기 시작") { Task { await owner.startReading() } }.buttonStyle(.borderedProminent)
        case .listening: Button("다 읽었습니다") { Task { await owner.finishReading() } }.buttonStyle(.borderedProminent).disabled(owner.seconds < 6)
        case .working, .done: EmptyView()
        case .failed: Button("다시 읽기") { Task { await owner.startReading() } }.buttonStyle(.borderedProminent)
        }
    }
}
