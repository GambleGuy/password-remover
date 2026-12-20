import Foundation

struct AppUpdate: Equatable {
    let version: String
    let downloadURL: URL
    let zipURL: URL?
    let releaseURL: URL
}

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate(String)
    case available(AppUpdate)
    case installing(String)
    case failed(String)
}

enum UpdateError: LocalizedError {
    case invalidResponse
    case server(Int)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Die Antwort des Servers war ungültig."
        case .server(let status):
            return "Der Server antwortete mit Code \(status)."
        }
    }
}

struct UpdateChecker {
    static let placeholderRepository = "OWNER/REPO"

    static var repository: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "UpdateRepository") as? String else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("/"),
              !trimmed.contains(" "),
              trimmed != placeholderRepository,
              !trimmed.hasPrefix("OWNER/") else {
            return nil
        }
        return trimmed
    }

    static var isConfigured: Bool {
        repository != nil
    }

    static var currentVersion: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return value.isEmpty ? "0" : value
    }

    /// Fragt die neueste Veröffentlichung auf GitHub ab.
    /// Gibt `nil` zurück, wenn es keine neuere Version gibt oder das Repository nicht eingerichtet ist.
    static func fetchLatestUpdate() async throws -> AppUpdate? {
        guard let repository,
              let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Passwort-Entferner/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.invalidResponse
        }
        if http.statusCode == 404 {
            return nil
        }
        guard http.statusCode == 200 else {
            throw UpdateError.server(http.statusCode)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UpdateError.invalidResponse
        }

        let tag = json["tag_name"] as? String ?? ""
        let latest = normalizedVersion(tag)
        guard !latest.isEmpty, isNewer(latest, than: normalizedVersion(currentVersion)) else {
            return nil
        }

        let releaseURL = (json["html_url"] as? String).flatMap(URL.init(string:))
        let assets = json["assets"] as? [[String: Any]] ?? []
        let dmgURL = assetURL(in: assets, extensions: [".dmg"])
        let zipURL = assetURL(in: assets, extensions: [".zip"])
        let downloadURL = dmgURL ?? zipURL ?? releaseURL

        guard let downloadURL else {
            throw UpdateError.invalidResponse
        }

        return AppUpdate(
            version: latest,
            downloadURL: downloadURL,
            zipURL: zipURL,
            releaseURL: releaseURL ?? downloadURL
        )
    }

    private static func assetURL(in assets: [[String: Any]], extensions: [String]) -> URL? {
        for ext in extensions {
            if let asset = assets.first(where: { (($0["name"] as? String) ?? "").lowercased().hasSuffix(ext) }),
               let link = asset["browser_download_url"] as? String,
               let url = URL(string: link) {
                return url
            }
        }
        return nil
    }

    static func normalizedVersion(_ version: String) -> String {
        var value = version.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasPrefix("v") || value.hasPrefix("V") {
            value.removeFirst()
        }
        return value
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let lhs = numericComponents(candidate)
        let rhs = numericComponents(current)
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let a = index < lhs.count ? lhs[index] : 0
            let b = index < rhs.count ? rhs[index] : 0
            if a != b {
                return a > b
            }
        }
        return false
    }

    private static func numericComponents(_ version: String) -> [Int] {
        let core = version.components(separatedBy: CharacterSet(charactersIn: "-+")).first ?? version
        return core.split(separator: ".").map { Int($0) ?? 0 }
    }
}
