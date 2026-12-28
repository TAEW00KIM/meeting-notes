import NotetakerKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsPage) {
            Tab("받아쓰기", systemImage: "text.quote", value: SettingsPage.speech) { SpeechSettings() }
            Tab("정리", systemImage: "text.badge.checkmark", value: SettingsPage.summary) { SummarySettings() }
            Tab("보내는 곳", systemImage: "hand.raised", value: SettingsPage.sending) { SendingSettings() }
            Tab("다른 도구", systemImage: "terminal", value: SettingsPage.tools) { ToolSettings() }
            Tab("용어 사전", systemImage: "character.book.closed", value: SettingsPage.glossary) { GlossarySettings() }
            if AppID.hasCloud { Tab("아이폰", systemImage: "iphone", value: SettingsPage.phone) { PhoneSettings() } }
            Tab("화면", systemImage: "macwindow", value: SettingsPage.layout) { LayoutSettings() }
        }
        .frame(width: 640, height: 460)
    }
}
