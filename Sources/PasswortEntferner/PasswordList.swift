import Foundation

/// Turns the text field into the ordered, duplicate-free list of passwords to try.
enum PasswordList {
    static func parse(_ text: String) -> [String] {
        var seen = Set<String>()
        var passwords: [String] = []

        for line in text.split(whereSeparator: \.isNewline) {
            let password = String(line)
            guard !password.isEmpty else { continue }
            guard seen.insert(password).inserted else { continue }
            passwords.append(password)
        }

        return passwords
    }
}
