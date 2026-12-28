import NotetakerKit
import SwiftUI

/// 최근 삭제. 되살리기는 바로 하고, 완전히 지울 때만 묻는다.
struct DeletedView: View {
    @Environment(AppModel.self) private var model
    @State private var erasing: [DeletedMeeting] = []

    var body: some View {
        List {
            if !model.deleted.isEmpty {
                // 목록 머리글로 두면 붙박이로 남아, 글씨가 클 때 화면 절반을 가린다
                Text("30일 뒤 완전히 지워집니다. 그때까지 저장 공간을 차지합니다.").font(Typo.meta).foregroundStyle(.secondary).listRowSeparator(.hidden)
            }
            ForEach(model.deleted) { meeting in
                DeletedRow(meeting: meeting) { withAnimation { model.restore(meeting) } }
                    .swipeActions {
                        // 물어본 뒤에 지우므로 destructive 역할은 주지 않는다. 주면 답하기 전에 줄이 사라진다
                        Button("완전히 삭제", systemImage: "trash") { erasing = [meeting] }.tint(.red)
                    }
            }
        }
        .listStyle(.plain)
        .overlay { if model.deleted.isEmpty { ContentUnavailableView("최근 삭제한 회의가 없습니다", systemImage: "trash") } }
        .navigationTitle("최근 삭제")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !model.deleted.isEmpty { ToolbarItem(placement: .primaryAction) { Button("모두 삭제") { erasing = model.deleted } } }
        }
        // 확인 말풍선은 다른 회의를 가리킬 수 있어 알림 창으로 묻는다
        .alert(erasing.count > 1 ? "회의 \(erasing.count)건을 완전히 삭제할까요?" : "회의를 완전히 삭제할까요?", isPresented: isErasing, presenting: erasing) { meetings in
            Button(meetings.count == 1 ? "완전히 삭제" : "모두 삭제", role: .destructive) { withAnimation { model.erase(meetings) } }
            Button("취소", role: .cancel) {}
        } message: { meetings in
            Text("\(meetings.count == 1 ? "\"\(meetings[0].meeting.title)\"의 " : "")녹음, 받아쓴 글, 정리가 지워지고 되돌릴 수 없습니다.")
        }
    }

    private var isErasing: Binding<Bool> { Binding { !erasing.isEmpty } set: { if !$0 { erasing = [] } } }
}
