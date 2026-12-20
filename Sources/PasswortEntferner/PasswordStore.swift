import Foundation
import Security

enum PasswordStoreError: LocalizedError {
    case unreadable
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "Die gespeicherte Passwortliste konnte nicht gelesen werden."
        case .keychain(let status):
            return "Der Schlüsselbund meldet einen Fehler (Code \(status))."
        }
    }
}

/// Stores the password list as one generic-password item in the login keychain.
/// The text never goes to UserDefaults, a file, or the network.
struct PasswordStore {
    private let service = "de.freebuff.passwortentferner"
    private let account = "passwortliste"
    private let label = "Passwortliste (Passwort-Entferner)"

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    func load() throws -> String {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        switch status {
        case errSecSuccess:
            guard let data = result as? Data,
                  let text = String(data: data, encoding: .utf8) else {
                throw PasswordStoreError.unreadable
            }
            return text
        case errSecItemNotFound:
            return ""
        default:
            throw PasswordStoreError.keychain(status)
        }
    }

    func save(_ text: String) throws {
        let data = Data(text.utf8)
        let changes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrLabel as String: label
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, changes as CFDictionary)

        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrLabel as String] = label
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw PasswordStoreError.keychain(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw PasswordStoreError.keychain(updateStatus)
        }
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw PasswordStoreError.keychain(status)
        }
    }
}
