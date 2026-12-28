import NotetakerKit
import SwiftUI

/// 설정의 "나를 먼저 찾기". 켜기, 등록, 지우기가 모두 여기에 있다.
struct OwnerVoiceSection: View {
    let owner: OwnerVoice
    /// 녹음하는 동안에는 마이크를 함께 쓸 수 없다
    let isRecording: Bool
    @State private var isReading = false
    @State private var isRemoving = false

    var body: some View {
        Section {
            Toggle("회의에서 나를 먼저 찾기", isOn: Binding { owner.voice.isOn } set: { owner.setOn($0) })
            if owner.voice.isOn || !owner.voice.samples.isEmpty {
                LabeledContent("내 목소리", value: owner.voice.samples.isEmpty ? "등록하지 않음" : owner.voice.isReady ? owner.summary : "모델이 바뀌어 다시 등록해야 합니다")
                Button(owner.voice.samples.isEmpty ? "읽어서 등록…" : "더 등록…") { isReading = true }.disabled(isRecording || !owner.voice.isOn)
                    // Section에 붙이면 칸마다 창을 띄우려다 아이폰에서는 설정까지 닫힌다
                    .sheet(isPresented: $isReading) { VoiceReadingSheet(owner: owner) }
                if !owner.voice.samples.isEmpty {
                    Button("등록한 목소리 지우기", role: .destructive) { isRemoving = true }
                        .confirmationDialog("등록한 목소리를 지울까요?", isPresented: $isRemoving) {
                            Button("지우기", role: .destructive) { owner.remove() }
                        } message: {
                            Text("나를 먼저 찾기도 꺼집니다. 이미 만든 회의록은 바뀌지 않습니다.")
                        }
                }
            }
        } footer: {
            Text("여럿이 말한 회의에서 등록한 목소리와 비슷한 사람을 \"나\"로 적습니다. 확실하지 않으면 화자 번호로 둡니다. 목소리의 특징만 \(SendingText.device)에 두고 iCloud, 백업, 정리 요청에는 넣지 않습니다.")
                .foregroundStyle(.secondary)
        }
    }
}
