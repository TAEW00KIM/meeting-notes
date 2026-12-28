import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// 잠금 화면 단추나 끝난 전송이 화면 없이 앱을 깨울 수 있어, 화면이 아니라 여기서 만든다.
    let model = AppModel()

    override init() {
        super.init()
        model.launch()
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        model.keepWorking()
        BackgroundCourier.shared.wake(completionHandler)
    }
}
