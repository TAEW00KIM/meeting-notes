import NotetakerKit
import SwiftUI

/// 작은 창의 내용: 상태와 시간, 두 소리, 멈춤, 마치기. 마치기는 한 번 더 물어 실수로 끝나지 않게 한다.
struct MiniRecorderView: View {
    @Environment(AppModel.self) private var model
    let recorder: Recorder
    @State private var isConfirming = false

    var body: some View {
        HStack(spacing: Space.m) {
            if isConfirming { confirm } else { status; Spacer(minLength: 0); controls }
        }
        .padding(.leading, 14).padding(.trailing, 10)
        // 상태가 바뀌어도 단추가 같은 자리에 있게 폭을 고정한다
        .frame(width: 276, height: 48)
        .background(.regularMaterial, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.1)) }
        .tint(.brand)
        // 이 창은 늘 뒤에 있는 창이라, 그대로 두면 단추가 꺼진 것처럼 회색으로 보인다
        .environment(\.controlActiveState, .key)
        .contextMenu {
            Button("회의노트 열기", action: model.openMain)
            Button(recorder.isPaused ? "이어서 녹음" : "녹음 멈춤") { Task { await recorder.togglePause() } }
            Divider()
            Button("이번 녹음에서 작은 창 숨기기") { recorder.hidesMini = true }
        }
        .task(id: isConfirming) {
            // 답하지 않으면 원래대로 돌아간다
            guard isConfirming else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { isConfirming = false }
        }
    }

    private var status: some View {
        Button(action: model.openMain) {
            HStack(spacing: 10) {
                Group {
                    if recorder.isPaused { Image(systemName: "pause.fill").font(.system(size: 11)).foregroundStyle(.secondary) } else { Circle().fill(Color.brand).frame(width: 9, height: 9) }
                }
                .frame(width: 12)
                Text(Timecode.string(Double(recorder.elapsed)))
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(recorder.isPaused ? .secondary : .primary)
                if recorder.isPaused {
                    Text("멈춤").font(.system(size: 13)).foregroundStyle(.secondary)
                } else {
                    MiniLevel(symbol: "person.fill", name: "내 소리", color: TrackName.color(.me), level: recorder.levels[.mic] ?? 0, isOff: recorder.problems[.mic] != nil)
                    MiniLevel(symbol: "macbook", name: "맥 소리", color: TrackName.color(.other), level: recorder.levels[.system] ?? 0, isOff: recorder.problems[.system] != nil)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("회의노트로 돌아가기")
        .accessibilityLabel("\(recorder.isPaused ? "녹음 멈춤" : "녹음 중"), \(Timecode.string(Double(recorder.elapsed))). 회의노트로 돌아가기")
    }

    private var controls: some View {
        HStack(spacing: 2) {
            MiniButton(name: recorder.isPaused ? "이어서 녹음" : "녹음 멈춤", symbol: recorder.isPaused ? "record.circle" : "pause.fill") { Task { await recorder.togglePause() } }
                .disabled(recorder.isChangingPause)
            MiniButton(name: "녹음 마치기", symbol: "stop.fill") { isConfirming = true }
        }
    }

    private var confirm: some View {
        HStack(spacing: Space.s) {
            Text("녹음을 마칠까요?").font(.system(size: 13, weight: .medium)).fixedSize()
            Spacer(minLength: 0)
            Button("계속 녹음") { isConfirming = false }
            Button("마치기") { Task { await model.stopRecording() } }.buttonStyle(.borderedProminent)
        }
    }
}

private struct MiniButton: View {
    let name: String
    let symbol: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13)).frame(width: 30, height: 30)
                .background(isHovered ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(name)
        .accessibilityLabel(name)
    }
}

/// 소리가 들어오는지. 막대 네 개가 크기를 따라 움직이고, 꺼져 있으면 그림에 빗금이 생긴다.
private struct MiniLevel: View {
    let symbol: String
    let name: String
    let color: Color
    let level: Double
    let isOff: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 10)).foregroundStyle(isOff ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    // 크기 값은 말하는 동안 0.5~0.8에 몰려 있다
                    let part = min(1, max(0, (level - 0.45) / 0.35 * 1.6 - Double(index) * 0.2))
                    RoundedRectangle(cornerRadius: 1).fill(part > 0 ? AnyShapeStyle(color) : AnyShapeStyle(.quaternary)).frame(width: 2.5, height: 4 + 12 * part)
                }
            }
            .frame(height: 16)
            .animation(.linear(duration: 0.1), value: level)
            .opacity(isOff ? 0.3 : 1)
        }
        .help(isOff ? "\(name)가 꺼져 있습니다" : name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(isOff ? "꺼짐" : level > 0.05 ? "들어옴" : "조용함")
    }
}
