import AppKit
import SwiftUI

struct ContentView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(nsColor: .windowBackgroundColor),
                    Color.accentColor.opacity(0.07)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 20) {
                header

                HStack(alignment: .top, spacing: 20) {
                    fileCard
                    passwordCard
                }
                .frame(maxHeight: .infinity)

                statusPanel
                actionRow
                updateRow
            }
            .padding(28)
        }
        .frame(minWidth: 900, minHeight: 720)
        .task {
            await model.checkForUpdates(userInitiated: false)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor, Color.accentColor.opacity(0.72)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
            .frame(width: 60, height: 60)
            .shadow(color: Color.accentColor.opacity(0.25), radius: 10, x: 0, y: 5)

            VStack(alignment: .leading, spacing: 4) {
                Text("PDF-Passwort entfernen")
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                Text("Testet deine Passwortliste und speichert Kopien ohne Passwortschutz.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            Label("Nur lokal", systemImage: "checkmark.shield.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.green)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.green.opacity(0.12)))
        }
    }

    // MARK: - Step 1: PDF

    private var fileCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                sectionTitle(step: "1", title: "PDFs auswählen", systemImage: "doc.text.fill")

                Group {
                    if model.items.isEmpty {
                        emptyFile
                    } else {
                        fileList
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Button {
                    model.choosePDFs()
                } label: {
                    Label(
                        model.items.isEmpty ? "PDFs auswählen …" : "Auswahl ändern …",
                        systemImage: "folder"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(model.isProcessing)

                Text(fileCardHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var fileCardHint: String {
        if model.items.count > 1 {
            return "Die App geht die PDFs nacheinander durch. Die Originaldateien werden nie verändert."
        }
        return "Du kannst mehrere PDFs auswählen. Die Originaldateien werden nie verändert."
    }

    private var fileList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(model.items) { item in
                    fileRow(item)
                }
            }
            .padding(.vertical, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func fileRow(_ item: PDFItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(rowTint(for: item).opacity(0.12))
                Image(systemName: "doc.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(rowTint(for: item))
            }
            .frame(width: 32, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.url.lastPathComponent)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                    .help(item.url.path)

                Text(rowStatusText(for: item))
                    .font(.caption)
                    .foregroundStyle(rowStatusColor(for: item))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(rowStatusText(for: item))
            }

            Spacer(minLength: 4)

            if model.isProcessing {
                if case .processing = item.state {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 18, height: 18)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: rowIconName(for: item))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(rowTint(for: item))

                    Button {
                        model.removeItem(item.id)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                    }
                    .buttonStyle(.plain)
                    .help("PDF entfernen")
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(rowTint(for: item).opacity(0.22), lineWidth: 1)
        )
    }

    private func rowTint(for item: PDFItem) -> Color {
        switch item.state {
        case .waiting, .processing:
            return Color.accentColor
        case .finished(let outcome):
            switch outcome {
            case .unlocked, .restrictionsRemoved:
                return Color.green
            case .notEncrypted:
                return Color.blue
            case .failed:
                return Color.orange
            }
        }
    }

    private func rowIconName(for item: PDFItem) -> String {
        switch item.state {
        case .waiting:
            return "clock"
        case .processing:
            return "hourglass"
        case .finished(let outcome):
            switch outcome {
            case .unlocked, .restrictionsRemoved:
                return "checkmark.circle.fill"
            case .notEncrypted:
                return "info.circle.fill"
            case .failed:
                return "exclamationmark.triangle.fill"
            }
        }
    }

    private func rowStatusText(for item: PDFItem) -> String {
        switch item.state {
        case .waiting:
            return "Wartet"
        case .processing:
            return "Wird getestet …"
        case .finished(let outcome):
            switch outcome {
            case .unlocked(let password, let attempt):
                return "Entsperrt mit Passwort Nr. \(attempt): „\(password)“"
            case .restrictionsRemoved:
                return "Ohne Passwort entsperrt (Einschränkungen entfernt)"
            case .notEncrypted:
                return "War nicht verschlüsselt"
            case .failed(let message):
                return message
            }
        }
    }

    private func rowStatusColor(for item: PDFItem) -> Color {
        switch item.state {
        case .waiting:
            return Color(nsColor: .secondaryLabelColor)
        case .processing:
            return Color.accentColor
        case .finished(let outcome):
            switch outcome {
            case .unlocked, .restrictionsRemoved:
                return Color.green
            case .notEncrypted:
                return Color.blue
            case .failed(let message):
                return Color.orange
            }
        }
    }

    private var emptyFile: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.badge.plus")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(Color.accentColor)
            Text("Noch keine PDFs ausgewählt")
                .font(.headline)
            Text("Wähle eine oder mehrere verschlüsselte PDF-Dateien von deinem Mac.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Step 2: Passwords

    private var passwordCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(step: "2", title: "Passwörter", systemImage: "key.fill")

                Text("Ein Passwort pro Zeile. Die App testet sie der Reihe nach.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $model.passwordText)
                        .font(.system(.body, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .disabled(model.isProcessing)

                    if model.passwordText.isEmpty {
                        Text("z. B. Sommer2024\nUrlaub-2023\n…")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 16)
                            .allowsHitTesting(false)
                    }
                }
                .frame(minHeight: 160)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                )

                HStack {
                    Text(passwordCountLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(model.passwords.isEmpty ? Color(nsColor: .secondaryLabelColor) : Color.accentColor)
                    Spacer()
                    Button("Liste leeren") {
                        model.clearPasswords()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                    .disabled(model.passwordText.isEmpty || model.isProcessing)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Leere und doppelte Zeilen werden ignoriert. Leerzeichen bleiben Teil des Passworts.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: storageIconName)
                        Text(storageLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption)
                    .foregroundStyle(storageTint)
                }
            }
        }
    }

    private var storageLabel: String {
        switch model.storageState {
        case .idle:
            return "Wird automatisch im Schlüsselbund gespeichert."
        case .loaded:
            return "Aus dem Schlüsselbund geladen."
        case .saved:
            return "Im Schlüsselbund gespeichert."
        case .failed(let message):
            return message
        }
    }

    private var storageIconName: String {
        switch model.storageState {
        case .idle:
            return "key.fill"
        case .loaded, .saved:
            return "checkmark.circle.fill"
        case .failed:
            return "exclamationmark.triangle.fill"
        }
    }

    private var storageTint: Color {
        switch model.storageState {
        case .idle:
            return Color(nsColor: .secondaryLabelColor)
        case .loaded, .saved:
            return Color.green
        case .failed:
            return Color.orange
        }
    }

    private var passwordCountLabel: String {
        let count = model.passwords.count
        switch count {
        case 0:
            return "Noch keine Passwörter"
        case 1:
            return "1 Passwort"
        default:
            return "\(count) Passwörter"
        }
    }

    // MARK: - Status

    private var statusPanel: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: statusIconName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(statusTint)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 6) {
                if model.isProcessing {
                    Text(processingTitle)
                        .font(.headline)
                        .lineLimit(2)
                        .truncationMode(.middle)

                    HStack(spacing: 10) {
                        if let progress = model.progress {
                            ProgressView(
                                value: Double(progress.current),
                                total: Double(max(progress.total, 1))
                            )
                            .progressViewStyle(.linear)
                            .frame(maxWidth: 360)

                            Text("Passwort \(progress.current) von \(progress.total)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        } else {
                            ProgressView()
                                .controlSize(.small)

                            Text("Wird geöffnet …")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text("Die App testet die Passwörter nur auf diesem Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(statusTitle)
                        .font(.headline)
                    Text(statusDetail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }

            Spacer(minLength: 12)

            if !model.outputURLs.isEmpty, !model.isProcessing {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting(model.outputURLs)
                } label: {
                    Label("Im Finder zeigen", systemImage: "folder")
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(statusTint.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(statusTint.opacity(0.22), lineWidth: 1)
        )
    }

    private var statusTint: Color {
        if model.isProcessing {
            return Color.accentColor
        }
        switch model.status {
        case .idle:
            return Color.accentColor
        case .info:
            return Color.blue
        case .success:
            return Color.green
        case .failure:
            return Color.orange
        }
    }

    private var statusIconName: String {
        if model.isProcessing {
            return "hourglass"
        }
        switch model.status {
        case .idle:
            return "lock.open"
        case .info:
            return "info.circle.fill"
        case .success:
            return "checkmark.seal.fill"
        case .failure:
            return "exclamationmark.triangle.fill"
        }
    }

    private var statusTitle: String {
        switch model.status {
        case .idle:
            return "Bereit"
        case .info:
            return "Hinweis"
        case .success:
            return "Fertig"
        case .failure:
            return "Nicht entsperrt"
        }
    }

    private var statusDetail: String {
        switch model.status {
        case .idle:
            return "Wähle eine oder mehrere PDFs, trage deine Passwörter ein und starte. Die App geht die PDFs nacheinander durch."
        case .info(let message), .success(let message), .failure(let message):
            return message
        }
    }

    private var processingTitle: String {
        guard let currentID = model.currentItemID,
              let index = model.items.firstIndex(where: { $0.id == currentID }) else {
            return model.items.count > 1 ? "PDFs werden nacheinander geprüft …" : "PDF wird geöffnet …"
        }

        let item = model.items[index]
        if model.items.count > 1 {
            return "PDF \(index + 1) von \(model.items.count): \(item.url.lastPathComponent)"
        }
        return item.url.lastPathComponent
    }

    private var actionButtonTitle: String {
        if model.isProcessing {
            return "Wird getestet …"
        }
        return model.items.count > 1 ? "Alle entsperren & speichern …" : "Entsperren & speichern …"
    }

    // MARK: - Action

    private var actionRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(.secondary)
            Text("Passwörter bleiben auf diesem Mac. Die Originaldateien werden nie verändert.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 16)

            Button {
                model.startUnlock()
            } label: {
                Label(actionButtonTitle, systemImage: "lock.open.fill")
                    .frame(minWidth: 190)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!model.canStart)
        }
    }

    // MARK: - Updates

    @ViewBuilder
    private var updateRow: some View {
        if UpdateChecker.isConfigured {
            HStack(spacing: 10) {
                if model.isUpdateBusy {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.secondary)
                }

                Text(updateText)
                    .font(.caption)
                    .foregroundStyle(updateTint)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 12)

                if case .available(let update) = model.updateState {
                    Button("Im Browser laden") {
                        NSWorkspace.shared.open(update.downloadURL)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Öffnet das DMG im Browser. Die App musst du dann von Hand in den Ordner „Programme“ ziehen.")

                    Button {
                        Task { await model.installUpdate() }
                    } label: {
                        Label("Jetzt aktualisieren", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(model.isProcessing)
                }

                Button("Nach Updates suchen") {
                    Task { await model.checkForUpdates() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.isUpdateBusy)
            }
        }
    }

    private var updateText: String {
        switch model.updateState {
        case .idle:
            return "Version \(UpdateChecker.currentVersion)"
        case .checking:
            return "Suche nach Updates …"
        case .upToDate:
            return "Du hast die neueste Version (\(UpdateChecker.currentVersion))."
        case .available(let update):
            return "Version \(update.version) ist verfügbar. Du hast \(UpdateChecker.currentVersion)."
        case .installing(let message):
            return message
        case .failed(let message):
            return message
        }
    }

    private var updateTint: Color {
        switch model.updateState {
        case .failed:
            return Color.orange
        case .available, .installing:
            return Color.accentColor
        default:
            return Color(nsColor: .secondaryLabelColor)
        }
    }

    // MARK: - Shared pieces

    private func sectionTitle(step: String, title: String, systemImage: String) -> some View {
        HStack(spacing: 10) {
            Text(step)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.accentColor))

            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
                .frame(width: 18)

            Text(title)
                .font(.headline)

            Spacer()
        }
    }
}

private struct Card<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.05), radius: 12, x: 0, y: 5)
    }
}
