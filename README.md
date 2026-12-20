# Passwort-Entferner für macOS

Eine native Mac-App mit SwiftUI und PDFKit. Sie entfernt den Passwortschutz von PDFs, für die du das richtige Passwort kennst.

Du wählst eine oder mehrere PDFs und trägst mehrere Passwörter ein, ein Passwort pro Zeile. Die Passwortliste wird automatisch im macOS-Schlüsselbund gespeichert und beim nächsten Start geladen. Die App geht die PDFs nacheinander durch und testet bei jeder PDF die Passwörter der Reihe nach, jedes einmal. Sobald eines passt, speichert sie eine unverschlüsselte Kopie. Die Originaldateien bleiben unverändert. Alles läuft lokal auf deinem Mac.

![App-Icon](Support/AppIcon-1024.png)

## Fertige App ohne eigenes Bauen

Auf GitHub baut ein Automat (GitHub Actions) die App auf einem Mac. Du lädst danach nur noch das fertige DMG herunter. Du brauchst dafür kein Xcode und keinen Compiler.

### Einmalig einrichten

1. Lege auf [github.com](https://github.com) ein neues, leeres Repository an, zum Beispiel `passwort-entferner`. Öffentlich ist am einfachsten, weil GitHub Actions dort kostenlos ist.
2. Entpacke den Projektordner auf deinem Mac. Öffne das Terminal im Ordner `Passwort-Entferner` und führe aus (ersetze `DEIN-NAME`):

   ```bash
   git init -b main
   git add -A
   git commit -m "Passwort-Entferner"
   git remote add origin https://github.com/DEIN-NAME/passwort-entferner.git
   git push -u origin main
   ```

   Alternativ kannst du die Dateien im Browser auf der leeren Repository-Seite hochladen. Wichtig: Der Ordner `.github` muss mit hochgeladen werden.
3. Öffne das Repository auf GitHub, gehe zu **Actions**, wähle links **Release** und klicke auf **Run workflow**. Nach etwa 3 Minuten kannst du unter dem Lauf das Artefakt `Passwort-Entferner-1.1.0` herunterladen. Darin liegen DMG, ZIP und Prüfsummen. So testest du den Bau, ohne etwas zu veröffentlichen.

### Version veröffentlichen

```bash
git tag v1.1.0
git push origin v1.1.0
```

Der Automat baut die App und legt unter **Releases** die Version mit DMG und ZIP ab. Lade das DMG herunter, öffne es und ziehe **Passwort-Entferner** in den Ordner **Programme**.

Das Repository und die Versionsnummer werden automatisch in die App eingetragen. Die Versionsnummer kommt aus dem Tag (`v1.1.0` wird zu `1.1.0`).

### Erster Start

Die App ist nur ad hoc signiert, weil eine Freigabe durch Apple ein kostenpflichtiges Entwicklerkonto (99 $ pro Jahr) verlangt. Deshalb blockiert macOS die App beim ersten Start:

- Rechtsklick auf die App und **Öffnen** wählen.
- Falls das nicht hilft: **Systemeinstellungen → Datenschutz & Sicherheit → Trotzdem öffnen**.

Wenn dich das stört, kannst du später ein Apple-Entwicklerkonto einrichten und die App mit Developer ID signieren und notarisieren lassen.

### Updates

Die App prüft beim Start und über **Nach Updates suchen** (unten im Fenster), ob auf GitHub eine neuere Version liegt. Wenn ja, zeigt sie **Version X.Y.Z herunterladen**. Der Knopf öffnet das DMG im Browser. Ziehe die neue App in **Programme** und bestätige **Ersetzen**.

Eine neue Version veröffentlichst du so:

1. Optional: Setze in `Support/Info.plist` `CFBundleShortVersionString` auf die neue Version, zum Beispiel `1.2.0`.
2. Committe die Änderung, setze einen Tag und pushe ihn:

   ```bash
   git add -A
   git commit -m "Version 1.2.0"
   git tag v1.2.0
   git push origin main
   git push origin v1.2.0
   ```

Die Passwortliste bleibt beim Update im Schlüsselbund. Weil sich die Signatur mit jedem Bau ändert, kann macOS nach dem Update einmal wieder nach der Freigabe fragen. Wähle **Immer erlauben**.

## Selbst bauen (optional)

Du brauchst macOS 13 Ventura oder neuer und Xcode 15 oder neuer (oder die Swift-Command-Line-Tools 5.9 oder neuer). Die App braucht Apples PDFKit und lässt sich deshalb nur auf einem Mac bauen und ausführen.

```bash
./scripts/build-app.sh
open "dist/Passwort-Entferner.app"
```

Das Skript baut die App im Release-Modus, erstellt `dist/Passwort-Entferner.app` und signiert sie lokal (ad hoc). Mit `UNIVERSAL=1 ./scripts/build-app.sh` entsteht ein Programm für Apple Silicon und Intel. Mit `./scripts/make-dmg.sh "dist/Passwort-Entferner.app" "dist/Passwort-Entferner.dmg"` erzeugst du ein DMG. In einem lokalen Bau ist die Update-Prüfung ausgeschaltet.

Alternativ öffnest du `Package.swift` in Xcode, wählst das Schema `PasswortEntferner` und drückst **Run**.

## Benutzung

1. Klicke auf **PDFs auswählen …** und wähle eine oder mehrere geschützte PDFs. Mit **Auswahl ändern …** ersetzt du die Liste. Mit dem **×** in einer Zeile entfernst du eine PDF.
2. Trage deine Passwörter ein, ein Passwort pro Zeile. Die Reihenfolge wird beibehalten. Die Liste wird automatisch im Schlüsselbund gespeichert und beim nächsten Start wieder angezeigt.
3. Klicke auf **Entsperren & speichern …** (bei mehreren PDFs auf **Alle entsperren & speichern …**).
   - Bei einer PDF wählst du wie bisher den Speicherort und Namen der Kopie.
   - Bei mehreren PDFs wählst du einen Zielordner. Die App speichert dort für jede PDF eine Kopie `<Name>-entsperrt.pdf`.
4. Die App geht die PDFs nacheinander durch. Der Fortschritt zeigt, welche PDF gerade dran ist und welches Passwort geprüft wird. Jede Zeile in der Liste zeigt danach das Ergebnis für diese PDF.
5. Bei Erfolg zeigt die App das gefundene Passwort und eine Zusammenfassung. Mit **Im Finder zeigen** öffnest du den Ordner mit den Kopien.

Leere und doppelte Zeilen werden ignoriert. Leerzeichen am Anfang oder Ende eines Passworts bleiben erhalten. **Liste leeren** entfernt den Eintrag aus dem Schlüsselbund.

## Verhalten

- Die Passwortliste liegt als ein Eintrag im lokalen Anmeldeschlüsselbund von macOS (Dienst `de.freebuff.passwortentferner`, Konto `passwortliste`). Sie wird nicht in den App-Einstellungen oder in einer Datei gespeichert, nicht in iCloud synchronisiert und nicht gesendet.
- Der Schlüsselbund ist durch deine macOS-Anmeldung geschützt. Beim ersten Zugriff kann macOS nach der Freigabe fragen. Wähle **Immer erlauben**, damit die App die Liste ohne weitere Nachfrage laden und speichern kann.
- Die Update-Prüfung fragt nur die neueste Veröffentlichung auf GitHub ab. Dabei werden keine Passwörter und keine PDF-Daten gesendet.
- Die App probiert nur die Passwörter, die du einträgst. Sie hat keine Wörterbücher und kein automatisches Durchprobieren aller Möglichkeiten.
- Eine Kopie wird erst geschrieben, wenn ein Passwort passt. Danach liest die App die neue Datei erneut und prüft, dass sie nicht mehr verschlüsselt ist.
- Bei mehreren PDFs läuft eine PDF nach der anderen. Ein Fehler bei einer PDF stoppt die anderen nicht. Am Ende siehst du eine Zusammenfassung und das Ergebnis pro PDF in der Liste.
- Bei mehreren PDFs werden vorhandene Dateien im Zielordner nicht überschrieben. Gibt es `<Name>-entsperrt.pdf` schon, nimmt die App `<Name>-entsperrt-2.pdf`, `<Name>-entsperrt-3.pdf` und so weiter. Auch Namen von ausgewählten Originaldateien werden nie als Ziel verwendet.
- Ist die PDF nur mit einem Besitzer-Passwort geschützt (kein Passwort zum Öffnen, aber Einschränkungen beim Drucken oder Kopieren), entfernt die App diese Einschränkungen ohne Passwort-Test.
- Ist eine PDF gar nicht verschlüsselt, speichert die App dafür keine Kopie und zeigt einen Hinweis. Die anderen PDFs werden weiter bearbeitet.
- Originaldateien werden nie überschrieben. Bei einer einzelnen PDF kann die Originaldatei nicht als Speicherort gewählt werden.
- Die App ist für PDFs gedacht, die du selbst öffnen und bearbeiten darfst. DRM-geschützte PDFs aus Shops werden nicht unterstützt.

## Projektstruktur

```text
.github/workflows/release.yml         Automatischer Bau und Veröffentlichung auf GitHub
Package.swift                         Swift-Paket (macOS 13+, Swift 5.9)
Sources/PasswortEntferner/
  PasswortEntfernerApp.swift          App-Einstieg und Fenster
  ContentView.swift                   Oberfläche
  AppModel.swift                      Zustand, Dateidialoge, Ablauf
  PDFUnlocker.swift                   Passwort-Test und Entfernen der Verschlüsselung
  PasswordList.swift                  Einlesen der Passwortliste
  PasswordStore.swift                 Speichern und Laden im Schlüsselbund
  UpdateChecker.swift                 Suche nach neuen Versionen auf GitHub
Support/
  Info.plist                          App-Bundle-Metadaten
  AppIcon.icns, AppIcon-1024.png      App-Icon
scripts/
  build-app.sh                        Baut das .app-Bundle
  make-dmg.sh                         Erzeugt ein DMG mit Programme-Verknüpfung
  make-icon.py                        Erzeugt das Icon neu (benötigt Pillow)
```
