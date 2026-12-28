import NotetakerKit
import SwiftUI

/// 소리에서 다시 받아쓰고 사람을 나누기 전에 참석자와 인원을 정한다.
struct RedoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let item: MeetingItem
    @State private var mine: Int?
    @State private var remote: Int?
    @State private var draft = AttendeeDraft()
    @State private var staysLocal = true
    @State private var hasKey = true

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("다시 받아쓰고 사람 나누기").font(.system(size: 17, weight: .semibold))
            Text("소리에서 새로 만들어 바꿉니다. 손으로 고친 글은 사라지고, 메모\(item.meeting.wantsSummary ? "와 끝낸 할 일은" : "는") 남습니다.\(item.meeting.names.custom.isEmpty ? "" : " 붙인 이름은 같은 사람이 확실할 때만 옮기고, 아니면 다시 묻습니다.")")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Form {
                Picker("받아쓰기", selection: $staysLocal) {
                    Text(hasKey ? "Gemini" : model.route.summary == nil ? "이 맥에서 받아쓰기" : "이 맥에서 받아쓰고 정리").tag(false)
                    Text("이 맥에서만").tag(true)
                }
            }
            if item.meeting.importedFrom == nil { AttendeeEditor(draft: $draft, mine: $mine, remote: $remote) } else { AttendeeSide(isRemote: false, isFile: true, draft: $draft, people: $mine) }
            Text(SendingText.afterRedo(staysLocal: staysLocal, summarizes: item.meeting.wantsSummary, route: model.route)).font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Text("인원은 보통 자동이 낫습니다. 자동으로 나눈 수가 틀렸을 때만 정하세요. 거의 말하지 않은 사람은 세지 않습니다.").font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("취소", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("다시 받아쓰기") {
                    model.retranscribe(item.id, people: mine, remotePeople: remote, attendees: draft.settled, staysLocal: staysLocal)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.l)
        .frame(width: 440)
        .onAppear {
            draft.attendees = item.meeting.attendees
            hasKey = model.route.audio
            staysLocal = item.meeting.staysLocal ?? !(hasKey && Setting.store.bool(forKey: Setting.usesGemini))
        }
    }
}
