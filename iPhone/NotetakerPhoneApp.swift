import SwiftUI

@main
struct NotetakerPhoneApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            MeetingListView().environment(delegate.model).tint(.brand)
        }
    }
}
