import Foundation
import Security

/// Login i hasło Profilu Zaufanego. Leżą tylko w Pęku kluczy, nigdy w ustawieniach aplikacji.
struct Credentials: Sendable {
    let login: String
    let password: String

    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "local.szybkie-prawko-macos.profil-zaufany"]

    /// Sam login. W odróżnieniu od hasła macOS oddaje go bez pytania.
    static var savedLogin: String? { find([kSecReturnAttributes: true])?[kSecAttrAccount] as? String }

    /// Po wymianie aplikacji na nową wersję macOS może tu zapytać o zgodę i czekać na odpowiedź.
    static func load() -> Credentials? {
        guard let found = find([kSecReturnAttributes: true, kSecReturnData: true]), let login = found[kSecAttrAccount] as? String,
              let password = (found[kSecValueData] as? Data).map({ String(decoding: $0, as: UTF8.self) }) else { return nil }
        return Credentials(login: login, password: password)
    }

    func save() -> OSStatus {
        let values: [CFString: Any] = [kSecAttrAccount: login, kSecValueData: Data(password.utf8)]
        let status = SecItemUpdate(Credentials.item as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status }
        return SecItemAdd(Credentials.item.merging(values) { $1 } as CFDictionary, nil)
    }

    static func delete() { SecItemDelete(item as CFDictionary) }

    private static func find(_ options: [CFString: Any]) -> [CFString: Any]? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(item.merging(options) { $1 } as CFDictionary, &found) == errSecSuccess else { return nil }
        return found as? [CFString: Any]
    }
}
