import AppKit
import Foundation

enum UpdateInstallError: LocalizedError {
    case invalidDownload
    case unzipFailed(String)
    case appNotFound
    case wrongApp
    case wrongVersion(found: String, expected: String)
    case invalidSignature(String)
    case lockedLocation
    case installFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidDownload:
            return "Die Datei konnte nicht heruntergeladen werden."
        case .unzipFailed(let message):
            return "Das Update konnte nicht entpackt werden: \(message)"
        case .appNotFound:
            return "Im Update-Paket wurde keine App gefunden."
        case .wrongApp:
            return "Das Update-Paket enthält nicht den Passwort-Entferner."
        case .wrongVersion(let found, let expected):
            return "Die Version im Update-Paket (\(found)) passt nicht zur erwarteten Version (\(expected))."
        case .invalidSignature(let message):
            return "Die Signatur der neuen App ist ungültig: \(message)"
        case .lockedLocation:
            return "Die App liegt an einem Ort, den sie nicht selbst ersetzen kann. Ziehe sie in den Ordner „Programme“ und versuche es erneut."
        case .installFailed(let message):
            return "Die neue App konnte nicht eingesetzt werden: \(message)"
        }
    }
}

enum UpdateInstaller {
    static let bundleIdentifier = "de.freebuff.passwortentferner"
    static let expectedAppName = "Passwort-Entferner.app"

    /// Lädt das ZIP-Paket herunter, entpackt es und prüft die neue App.
    /// Gibt den Pfad der neuen App im temporären Ordner zurück.
    static func downloadApp(from zipURL: URL, expectedVersion: String) async throws -> URL {
        let (tempFile, response) = try await URLSession.shared.download(from: zipURL)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw UpdateInstallError.invalidDownload
        }

        let fileManager = FileManager.default
        let workDir = fileManager.temporaryDirectory
            .appendingPathComponent("PasswortEntferner-Update-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: workDir, withIntermediateDirectories: true)

        let localZip = workDir.appendingPathComponent("Update.zip")
        try fileManager.moveItem(at: tempFile, to: localZip)

        let extractDir = workDir.appendingPathComponent("Entpackt", isDirectory: true)
        try fileManager.createDirectory(at: extractDir, withIntermediateDirectories: true)

        do {
            _ = try runProcess("/usr/bin/ditto", ["-x", "-k", localZip.path, extractDir.path])
        } catch {
            throw UpdateInstallError.unzipFailed(error.localizedDescription)
        }

        let appURL = extractDir.appendingPathComponent(expectedAppName, isDirectory: true)
        guard fileManager.fileExists(atPath: appURL.path) else {
            throw UpdateInstallError.appNotFound
        }
        guard let bundle = Bundle(url: appURL), bundle.bundleIdentifier == bundleIdentifier else {
            throw UpdateInstallError.wrongApp
        }
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard version == expectedVersion else {
            throw UpdateInstallError.wrongVersion(found: version, expected: expectedVersion)
        }

        do {
            _ = try runProcess("/usr/bin/codesign", ["--verify", "--deep", "--strict", appURL.path])
        } catch {
            throw UpdateInstallError.invalidSignature(error.localizedDescription)
        }

        // Entfernt eine eventuelle Quarantäne-Markierung der neuen App.
        _ = try? runProcess("/usr/bin/xattr", ["-dr", "com.apple.quarantine", appURL.path])

        return appURL
    }

    /// Ersetzt die laufende App durch die neue App und startet sie neu.
    @MainActor
    static func installAndRelaunch(newAppURL: URL) async throws {
        let fileManager = FileManager.default
        let currentAppURL = Bundle.main.bundleURL.standardizedFileURL

        guard !currentAppURL.path.contains("/AppTranslocation/") else {
            throw UpdateInstallError.lockedLocation
        }
        let parent = currentAppURL.deletingLastPathComponent()
        guard fileManager.isWritableFile(atPath: parent.path) else {
            throw UpdateInstallError.lockedLocation
        }

        let token = UUID().uuidString
        let backupURL = parent.appendingPathComponent("Passwort-Entferner-Alt-\(token).app", isDirectory: true)
        let stagedURL = parent.appendingPathComponent("Passwort-Entferner-Neu-\(token).app", isDirectory: true)

        // Neue App neben die alte legen, damit beide auf demselben Volume sind.
        do {
            try fileManager.copyItem(at: newAppURL, to: stagedURL)
        } catch {
            throw UpdateInstallError.installFailed(error.localizedDescription)
        }

        // Alte App beiseiteschieben.
        do {
            try fileManager.moveItem(at: currentAppURL, to: backupURL)
        } catch {
            try? fileManager.removeItem(at: stagedURL)
            throw UpdateInstallError.installFailed(error.localizedDescription)
        }

        // Neue App an den alten Platz legen. Bei einem Fehler zurückrollen.
        do {
            try fileManager.moveItem(at: stagedURL, to: currentAppURL)
        } catch {
            try? fileManager.moveItem(at: backupURL, to: currentAppURL)
            try? fileManager.removeItem(at: stagedURL)
            throw UpdateInstallError.installFailed(error.localizedDescription)
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: currentAppURL, configuration: configuration) { _, error in
                DispatchQueue.main.async {
                    if let error {
                        try? fileManager.removeItem(at: currentAppURL)
                        try? fileManager.moveItem(at: backupURL, to: currentAppURL)
                        continuation.resume(throwing: UpdateInstallError.installFailed(error.localizedDescription))
                    } else {
                        try? fileManager.removeItem(at: backupURL)
                        continuation.resume()
                        NSApp.terminate(nil)
                    }
                }
            }
        }
    }

    private static func runProcess(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let output = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        guard process.terminationStatus == 0 else {
            throw UpdateInstallError.installFailed(output.isEmpty ? "Fehler beim Aufruf von \(executable)" : output)
        }
        return output
    }
}
