import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

enum RunStatus: Equatable {
    case idle
    case info(String)
    case success(String)
    case failure(String)
}

enum PasswordStorageState: Equatable {
    case idle
    case loaded
    case saved
    case failed(String)
}

struct PDFItem: Identifiable, Equatable {
    let id: UUID
    let url: URL
    var state: PDFItemState = .waiting
    var outputURL: URL?

    init(id: UUID = UUID(), url: URL) {
        self.id = id
        self.url = url
    }
}

enum PDFItemState: Equatable {
    case waiting
    case processing
    case finished(PDFItemOutcome)
}

enum PDFItemOutcome: Equatable {
    case unlocked(password: String, attempt: Int)
    case restrictionsRemoved
    case notEncrypted
    case failed(String)
}

private struct UnlockJob: Sendable {
    let index: Int
    let itemID: UUID
    let sourceURL: URL
    let destinationURL: URL
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var items: [PDFItem] = []
    @Published var passwordText = "" {
        didSet {
            guard !isRestoringPasswords, passwordText != oldValue else { return }
            savePasswords(passwordText)
        }
    }
    @Published private(set) var storageState: PasswordStorageState = .idle
    @Published private(set) var isProcessing = false
    @Published private(set) var progress: AttemptProgress?
    @Published private(set) var currentItemID: UUID?
    @Published private(set) var status: RunStatus = .idle
    @Published private(set) var updateState: UpdateState = .idle

    private let passwordStore = PasswordStore()
    private var isRestoringPasswords = false

    init() {
        loadStoredPasswords()
    }

    var passwords: [String] {
        PasswordList.parse(passwordText)
    }

    var canStart: Bool {
        !items.isEmpty && !passwords.isEmpty && !isProcessing && !isUpdateBusy
    }

    var isUpdateBusy: Bool {
        switch updateState {
        case .checking, .installing:
            return true
        default:
            return false
        }
    }

    var outputURLs: [URL] {
        items.compactMap { $0.outputURL }
    }

    func choosePDFs() {
        guard !isProcessing else { return }

        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = "PDFs auswählen"
        panel.message = "Wähle eine oder mehrere PDF-Dateien aus."
        panel.prompt = "Auswählen"

        if panel.runModal() == .OK {
            setSources(panel.urls)
        }
    }

    func setSources(_ urls: [URL]) {
        guard !isProcessing else { return }

        var seen = Set<String>()
        let uniqueURLs = urls.filter { url in
            let key = url.standardizedFileURL.resolvingSymlinksInPath().path
            return seen.insert(key).inserted
        }

        items = uniqueURLs.map { PDFItem(url: $0) }
        progress = nil
        currentItemID = nil
        status = .idle
    }

    func removeItem(_ id: UUID) {
        guard !isProcessing else { return }
        items.removeAll { $0.id == id }
        for index in items.indices {
            items[index].state = .waiting
            items[index].outputURL = nil
        }
        progress = nil
        currentItemID = nil
        status = .idle
    }

    func clearPasswords() {
        guard !isProcessing else { return }
        passwordText = ""
    }

    func startUnlock() {
        guard !isProcessing, !items.isEmpty else { return }

        let passwords = self.passwords
        guard !passwords.isEmpty else {
            status = .failure("Gib mindestens ein Passwort ein.")
            return
        }

        let jobs: [UnlockJob]

        if items.count == 1 {
            let item = items[0]
            guard let destinationURL = chooseDestination(for: item.url) else { return }
            jobs = [
                UnlockJob(
                    index: 0,
                    itemID: item.id,
                    sourceURL: item.url,
                    destinationURL: destinationURL
                )
            ]
        } else {
            let defaultFolder = items[0].url.deletingLastPathComponent()
            guard let folder = chooseOutputFolder(defaultLocation: defaultFolder) else { return }

            var sourcePaths = Set<String>()
            for item in items {
                sourcePaths.insert(item.url.path.lowercased())
                sourcePaths.insert(item.url.standardizedFileURL.resolvingSymlinksInPath().path.lowercased())
            }

            var reservedNames = Set<String>()
            var plannedJobs: [UnlockJob] = []

            for (index, item) in items.enumerated() {
                let destination = uniqueDestination(
                    in: folder,
                    sourceURL: item.url,
                    reservedNames: &reservedNames,
                    sourcePaths: sourcePaths
                )
                plannedJobs.append(
                    UnlockJob(
                        index: index,
                        itemID: item.id,
                        sourceURL: item.url,
                        destinationURL: destination
                    )
                )
            }

            jobs = plannedJobs
        }

        for index in items.indices {
            items[index].state = .waiting
            items[index].outputURL = nil
        }

        isProcessing = true
        progress = nil
        currentItemID = nil
        status = .idle

        Task {
            for job in jobs {
                currentItemID = job.itemID
                progress = nil
                items[job.index].state = .processing

                let reportProgress: @Sendable (AttemptProgress) -> Void = { [weak self] update in
                    Task { @MainActor in
                        guard let self, self.isProcessing, self.currentItemID == job.itemID else { return }
                        self.progress = update
                    }
                }

                do {
                    let outcome = try await Task.detached(priority: .userInitiated) {
                        try PDFUnlocker.unlock(
                            source: job.sourceURL,
                            destination: job.destinationURL,
                            passwords: passwords,
                            progress: reportProgress
                        )
                    }.value
                    apply(outcome, to: job)
                } catch {
                    items[job.index].state = .finished(.failed(error.localizedDescription))
                }
            }

            finishBatch()
        }
    }

    private func apply(_ outcome: UnlockOutcome, to job: UnlockJob) {
        guard items.indices.contains(job.index), items[job.index].id == job.itemID else { return }

        switch outcome {
        case .notEncrypted:
            items[job.index].state = .finished(.notEncrypted)
        case .ownerRestricted:
            items[job.index].outputURL = job.destinationURL
            items[job.index].state = .finished(.restrictionsRemoved)
        case .unlocked(let password, let attempt, _):
            items[job.index].outputURL = job.destinationURL
            items[job.index].state = .finished(.unlocked(password: password, attempt: attempt))
        }
    }

    private func finishBatch() {
        isProcessing = false
        progress = nil
        currentItemID = nil

        if items.count == 1, let item = items.first, case .finished(let outcome) = item.state {
            switch outcome {
            case .unlocked(let password, let attempt):
                status = .success("Passwort gefunden (Nr. \(attempt)): „\(password)“\nDie Kopie ist unverschlüsselt gespeichert.")
            case .restrictionsRemoved:
                status = .success("Die PDF ließ sich ohne Passwort öffnen. Die Einschränkungen sind entfernt. Die Kopie ist unverschlüsselt gespeichert.")
            case .notEncrypted:
                status = .info("Diese PDF ist nicht verschlüsselt. Es gibt nichts zu entfernen. Es wurde keine Kopie gespeichert.")
            case .failed(let message):
                status = .failure(message)
            }
            return
        }

        let total = items.count
        var successCount = 0
        var notEncryptedCount = 0
        var failedCount = 0

        for item in items {
            guard case .finished(let outcome) = item.state else { continue }

            switch outcome {
            case .unlocked, .restrictionsRemoved:
                successCount += 1
            case .notEncrypted:
                notEncryptedCount += 1
            case .failed:
                failedCount += 1
            }
        }

        if successCount == total {
            status = .success("Alle \(total) PDFs entsperrt. Die Kopien sind unverschlüsselt gespeichert.")
        } else if successCount > 0 {
            status = .info("\(successCount) von \(total) PDFs entsperrt und gespeichert. Nicht alle PDFs wurden entsperrt. Details stehen in der Liste.")
        } else if failedCount == 0 && notEncryptedCount == total {
            status = .info("Keine PDF war verschlüsselt. Es wurde keine Kopie gespeichert.")
        } else {
            status = .failure("Keine der \(total) PDFs wurde entsperrt. Details stehen in der Liste.")
        }
    }

    // MARK: - Destinations

    private func chooseDestination(for sourceURL: URL) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.directoryURL = sourceURL.deletingLastPathComponent()
        panel.nameFieldStringValue = "\(sourceURL.deletingPathExtension().lastPathComponent)-entsperrt.pdf"
        panel.title = "Entsperrte PDF speichern"
        panel.message = "Die Originaldatei bleibt unverändert."
        panel.prompt = "Speichern"

        guard panel.runModal() == .OK, var url = panel.url else { return nil }

        if url.pathExtension.lowercased() != "pdf" {
            url.appendPathExtension("pdf")
        }
        return url
    }

    private func chooseOutputFolder(defaultLocation: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = defaultLocation
        panel.title = "Zielordner wählen"
        panel.message = "Wähle den Ordner für die entsperrten Kopien. Vorhandene Dateien werden nicht überschrieben."
        panel.prompt = "Diesen Ordner wählen"

        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url
    }

    private func uniqueDestination(
        in folder: URL,
        sourceURL: URL,
        reservedNames: inout Set<String>,
        sourcePaths: Set<String>
    ) -> URL {
        let rawBase = sourceURL.deletingPathExtension().lastPathComponent
        let base = rawBase.isEmpty ? "PDF" : rawBase
        var counter = 1

        while true {
            let suffix = counter == 1 ? "" : "-\(counter)"
            let candidate = folder.appendingPathComponent("\(base)-entsperrt\(suffix).pdf")
            let nameKey = candidate.lastPathComponent.lowercased()
            let pathKey = candidate.standardizedFileURL.resolvingSymlinksInPath().path.lowercased()
            let isTaken = reservedNames.contains(nameKey)
                || FileManager.default.fileExists(atPath: candidate.path)
                || sourcePaths.contains(pathKey)

            if !isTaken {
                reservedNames.insert(nameKey)
                return candidate
            }

            counter += 1
        }
    }

    // MARK: - Updates

    func checkForUpdates(userInitiated: Bool = true) async {
        guard UpdateChecker.isConfigured else { return }
        if isUpdateBusy { return }

        updateState = .checking
        do {
            let latest = try await UpdateChecker.fetchLatestUpdate()
            if let update = latest {
                updateState = .available(update)
            } else {
                updateState = .upToDate(UpdateChecker.currentVersion)
            }
        } catch {
            updateState = userInitiated ? .failed("Update-Prüfung fehlgeschlagen: \(error.localizedDescription)") : .idle
        }
    }

    func installUpdate() async {
        guard !isProcessing, !isUpdateBusy else { return }
        guard case .available(let update) = updateState else { return }

        guard let zipURL = update.zipURL else {
            // Kein ZIP im Release: im Browser öffnen.
            NSWorkspace.shared.open(update.downloadURL)
            return
        }

        updateState = .installing("Update wird geladen …")
        do {
            let newAppURL = try await UpdateInstaller.downloadApp(
                from: zipURL,
                expectedVersion: update.version
            )
            updateState = .installing("Update wird eingesetzt, die App startet neu …")
            try await UpdateInstaller.installAndRelaunch(newAppURL: newAppURL)
        } catch {
            updateState = .failed("Update fehlgeschlagen: \(error.localizedDescription)")
        }
    }

    // MARK: - Saved passwords

    private func loadStoredPasswords() {
        do {
            let stored = try passwordStore.load()
            guard !stored.isEmpty else { return }

            isRestoringPasswords = true
            passwordText = stored
            isRestoringPasswords = false
            storageState = .loaded
        } catch {
            storageState = .failed("Laden fehlgeschlagen: \(error.localizedDescription)")
        }
    }

    private func savePasswords(_ text: String) {
        do {
            if PasswordList.parse(text).isEmpty {
                try passwordStore.delete()
            } else {
                try passwordStore.save(text)
            }
            storageState = .saved
        } catch {
            storageState = .failed("Speichern fehlgeschlagen: \(error.localizedDescription)")
        }
    }
}
