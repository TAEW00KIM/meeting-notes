import Foundation

/// 앱 식별자. 키체인, 설정, 내려받은 모델, iCloud 보관함의 이름에 쓴다.
/// `Config/App.xcconfig`의 `APP_ID`가 Info.plist의 `AppID`로 들어온다. 앱이 아닌 곳(시험)에서는 기본값이다.
public enum AppID {
    public static let value = Bundle.main.object(forInfoDictionaryKey: "AppID") as? String ?? "com.example.meetingnotes"
    /// iCloud 권한을 넣고 빌드했다. 아니면 아이폰과 맥이 주고받는 설정을 보이지 않는다
    public static let hasCloud = Bundle.main.object(forInfoDictionaryKey: "AppHasCloud") as? String == "YES"
}
