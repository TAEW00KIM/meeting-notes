import Foundation
import Security

public protocol KeyStore: Sendable {
    func read() -> String?
    func save(_ key: String?) throws
}

/// API 키를 로그인 키체인에 둔다. 파일이나 설정에는 남기지 않는다.
public struct KeychainKeyStore: KeyStore {
    public struct Failure: LocalizedError {
        let status: OSStatus
        public var errorDescription: String? {
            "키체인에 저장하지 못했습니다. \(SecCopyErrorMessageString(status, nil) as String? ?? "\(status)")"
        }
    }

    nonisolated(unsafe) private let query: [CFString: Any]

    public init(account: String = "gemini-api-key") {
        query = [kSecClass: kSecClassGenericPassword, kSecAttrService: AppID.value, kSecAttrAccount: account]
    }

    public func read() -> String? {
        var item: CFTypeRef?
        let search = query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func save(_ key: String?) throws {
        SecItemDelete(query as CFDictionary)
        guard let key, !key.isEmpty else { return }
        var item = query.merging([kSecValueData: Data(key.utf8)]) { $1 }
        #if os(iOS)
        // 잠금 화면에서 녹음을 마쳐도 읽을 수 있게 한다. 다른 기기나 백업으로는 옮겨지지 않는다
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        #endif
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure(status: status) }
    }
}
