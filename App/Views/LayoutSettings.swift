import NotetakerKit
import SwiftUI

struct LayoutSettings: View {
    @AppStorage(Setting.layout, store: Setting.store) private var layout = HomeLayout.list
    @AppStorage(Setting.showsMini, store: Setting.store) private var showsMini = true

    var body: some View {
        Form {
            Picker("첫 화면", selection: $layout) {
                ForEach(HomeLayout.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.radioGroup)
            TextScalePicker()
            Toggle(isOn: $showsMini) {
                Text("다른 앱을 쓰는 동안 작은 녹음 창 보이기")
                Text("녹음한 시간과 소리가 들어오는지 보입니다. 끌어서 옮기면 그 자리에 다시 뜹니다.")
            }
        }
        .formStyle(.grouped)
    }
}
