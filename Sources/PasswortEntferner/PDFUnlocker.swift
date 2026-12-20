import Foundation
import PDFKit

enum PDFUnlockError: LocalizedError, Equatable {
    case unreadable
    case writeFailed
    case sameFile
    case noPasswords
    case noPasswordMatched(attempts: Int)

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "Die PDF konnte nicht geöffnet werden. Die Datei ist beschädigt oder kein PDF."
        case .writeFailed:
            return "Die entsperrte PDF konnte nicht gespeichert werden. Prüfe den Speicherort und den freien Speicherplatz."
        case .sameFile:
            return "Bitte wähle einen anderen Speicherort. Die Originaldatei wird nicht überschrieben."
        case .noPasswords:
            return "Gib mindestens ein Passwort ein."
        case .noPasswordMatched(let attempts):
            if attempts == 1 {
                return "Das eingegebene Passwort passt nicht. Die PDF bleibt unverändert."
            }
            return "Keines der \(attempts) eingegebenen Passwörter passt. Die PDF bleibt unverändert."
        }
    }
}

struct AttemptProgress: Sendable {
    let current: Int
    let total: Int
}

enum UnlockOutcome: Equatable, Sendable {
    /// The PDF has no encryption at all, so there is nothing to remove.
    case notEncrypted
    /// The PDF opens without a password, but restricts printing, copying or editing.
    case ownerRestricted(pages: Int)
    /// A password from the list unlocked the PDF.
    case unlocked(password: String, attempt: Int, pages: Int)
}

enum PDFUnlocker {
    /// Tries each password once, in order, and writes an unencrypted copy only after a match.
    static func unlock(
        source: URL,
        destination: URL,
        passwords: [String],
        progress: @escaping @Sendable (AttemptProgress) -> Void
    ) throws -> UnlockOutcome {
        guard !passwords.isEmpty else { throw PDFUnlockError.noPasswords }
        guard !isSameFile(source, destination) else { throw PDFUnlockError.sameFile }
        guard let document = PDFDocument(url: source) else { throw PDFUnlockError.unreadable }
        guard document.isEncrypted else { return .notEncrypted }

        let pageCount = document.pageCount
        var matchedPassword: String?
        var matchedAttempt = 0

        if document.isLocked {
            for (index, password) in passwords.enumerated() {
                progress(AttemptProgress(current: index + 1, total: passwords.count))

                if document.unlock(withPassword: password), !document.isLocked {
                    matchedPassword = password
                    matchedAttempt = index + 1
                    break
                }
            }

            guard matchedPassword != nil else {
                throw PDFUnlockError.noPasswordMatched(attempts: passwords.count)
            }
        }

        try writeUnencryptedCopy(of: document, to: destination)

        if let matchedPassword {
            return .unlocked(password: matchedPassword, attempt: matchedAttempt, pages: pageCount)
        }
        return .ownerRestricted(pages: pageCount)
    }

    /// Unlocking only grants access in memory. Writing the unlocked document can keep
    /// the source encryption, so the pages are copied into a fresh document instead.
    private static func writeUnencryptedCopy(of document: PDFDocument, to destination: URL) throws {
        let rebuilt = PDFDocument()

        for index in 0..<document.pageCount {
            guard let page = document.page(at: index)?.copy() as? PDFPage else {
                throw PDFUnlockError.writeFailed
            }
            rebuilt.insert(page, at: rebuilt.pageCount)
        }

        rebuilt.documentAttributes = document.documentAttributes

        if let outline = document.outlineRoot {
            rebuilt.outlineRoot = copyOutline(outline, from: document, to: rebuilt)
        }

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PasswortEntferner-\(UUID().uuidString)")
            .appendingPathExtension("pdf")
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        guard rebuilt.write(to: temporaryURL) else {
            throw PDFUnlockError.writeFailed
        }

        // Read the new file back before it replaces anything. If PDFKit still sees
        // encryption, the user must not be told that the copy is unprotected.
        guard let verification = PDFDocument(url: temporaryURL), !verification.isEncrypted else {
            throw PDFUnlockError.writeFailed
        }

        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporaryURL)
            } else {
                try FileManager.default.moveItem(at: temporaryURL, to: destination)
            }
        } catch {
            throw PDFUnlockError.writeFailed
        }
    }

    private static func copyOutline(_ node: PDFOutline, from source: PDFDocument, to target: PDFDocument) -> PDFOutline {
        let copy = PDFOutline()
        copy.label = node.label

        if let destination = node.destination, let page = destination.page {
            let index = source.index(for: page)
            if index != NSNotFound, let newPage = target.page(at: index) {
                copy.destination = PDFDestination(page: newPage, at: destination.point)
            }
        }

        for childIndex in 0..<node.numberOfChildren {
            guard let child = node.child(at: childIndex) else { continue }
            copy.insertChild(copyOutline(child, from: source, to: target), at: copy.numberOfChildren)
        }

        return copy
    }

    private static func isSameFile(_ first: URL, _ second: URL) -> Bool {
        let firstURL = first.standardizedFileURL.resolvingSymlinksInPath()
        let secondURL = second.standardizedFileURL.resolvingSymlinksInPath()

        if firstURL.path == secondURL.path {
            return true
        }

        let firstID = try? firstURL.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        let secondID = try? secondURL.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier

        if let firstID, let secondID {
            return firstID.isEqual(secondID)
        }
        return false
    }
}
