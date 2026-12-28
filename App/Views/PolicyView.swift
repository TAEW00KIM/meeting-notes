import SwiftUI

/// 앱에 넣은 문서. 개인정보 처리방침(한국어, 영어)과 쓰인 코드와 모델
struct PolicyView: View {
    enum Document: String, Identifiable {
        case privacy = "개인정보 처리방침", notice = "쓰인 코드와 모델"
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    let document: Document
    @State private var isEnglish = false

    var body: some View {
        #if os(iOS)
        content.navigationTitle(document.rawValue).navigationBarTitleDisplayMode(.inline)
        #else
        VStack(spacing: 0) {
            content
            Divider()
            HStack {
                Spacer()
                Button("닫기") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(Space.m)
        }
        .frame(width: 600, height: 560)
        #endif
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                if document == .privacy {
                    Picker("언어", selection: $isEnglish) {
                        Text("한국어").tag(false)
                        Text("English").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                ForEach(lines.enumerated(), id: \.offset) { _, line in
                    if line.hasPrefix("#") {
                        Text(line.drop { "# ".contains($0) }).font(line.hasPrefix("##") ? .headline : .title2.bold()).padding(.top, Space.s).accessibilityAddTraits(.isHeader)
                    } else {
                        Text(line)
                    }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.m)
        }
    }

    /// 제목, 목록, 글만 쓴 문서라 줄마다 그대로 보인다
    private var lines: [String] {
        let name = document == .notice ? "NOTICE" : isEnglish ? "PRIVACY.en" : "PRIVACY.ko"
        let text = Bundle.main.url(forResource: name, withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        // 뒤쪽은 시험에만 쓴 자료의 목록이라 앱에서는 보이지 않는다
        let shown = text.components(separatedBy: "\n## 시험에만")[0]
        return shown.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}
