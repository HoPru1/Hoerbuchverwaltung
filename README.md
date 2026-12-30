# Hoerbuchverwaltung

iOS-App (SwiftUI, SwiftData, ab iOS 18) für iPhone und iPad zur Verwaltung von Hörbüchern.
Sie hat denselben Aufbau wie die App DigitalSpiele.

- `Hoerbuchverwaltung.xcodeproj` in Xcode öffnen, Simulator oder iPhone wählen, Start.
- Vor dem ersten Start auf dem eigenen iPhone in Xcode unter „Signing & Capabilities“ das eigene Team wählen.
- Mit kostenlosem Apple-Account läuft die App auf dem eigenen iPhone 7 Tage, danach erneut aus Xcode starten.
  Die Daten bleiben erhalten, solange die App nicht gelöscht wird.
- Tests: in Xcode mit ⌘U.

## Hörbücher

- Angaben: Autor, Titel, Serie, Kategorie, Quelle, Status, „Gehört am“, Tags, Bild und Notizen. Nur der Titel ist Pflicht.
- Der Status ist „gehört“, „zu hören“ oder leer. Ein Datum bei „Gehört am“ heißt immer „gehört“;
  der Wechsel auf „zu hören“ oder „leer“ entfernt es.
- Wer ein Hörbuch in der App auf „gehört“ stellt, bekommt bei „Gehört am“ das heutige Datum, wenn dort noch keines steht.
  Beim Import wird kein Datum ergänzt.
- Die Seite „Fortschritt“ zeigt die gehörten und die zu hörenden Hörbücher in zwei Listen.
  Hörbücher ohne Status stehen in keiner davon.
  Nach links wischen ändert dort den Status; mit einem älteren Datum geht das nur unter „Bearbeiten“.
- Ein Hörbuch kann mehrere Quellen haben. Vorgegeben sind Audible und Lokale Datei.
  Die Liste lässt sich unter „Einstellungen“ → „Quellen“ ändern.
- Nach Quellen gruppiert steht ein Hörbuch in jeder passenden Gruppe.

## Import und Export

- Liste aus Numbers übernehmen: in Numbers „Ablage“ → „Exportieren“ → „CSV“, die Datei in iCloud Drive sichern
  und in der App unter „Einstellungen“ → „Importieren“ auswählen. Die Spalten lassen sich dort zuordnen.
- Export mit Bildern: ZIP mit `Hoerbuecher.csv`, `Notizen.csv`, dem Ordner `Bilder` und dem Hintergrundbild.
- CSV-Spalten: Autor, Titel, Serie, Kategorie, Quelle, Status, Gehört am, Tags, in der ZIP-Datei auch Bild.
  Reihenfolge und Trennzeichen sind egal. Mehrere Quellen oder Tags stehen durch Komma getrennt in einer Zelle.
- Die Spalten „Gelesen“ und „Gelesen am“ aus älteren Tabellen erkennt der Import weiterhin.
- Steht bei „Gehört“ oder „Gelesen“ statt eines Datums „Ja“ oder „Nein“, wird daraus der Status.
- Unbekannte Quellen und Tags aus der Datei werden neu angelegt.
- Beim Abgleichen zählen Titel und Autor. Fehlt der Autor in der Datei oder in der App, zählt nur der Titel.
  Leere Zellen ändern nichts, gelöscht wird nichts.

## Version

- Die letzte Stelle der Version (etwa 1.0.12) steigt automatisch, sobald ein Build geänderten Code enthält.
  Ohne Änderung bleibt sie gleich. Als Code zählen die Ordner `Hoerbuchverwaltung` und `Config`.
- Die Nummern liegen auf dem Mac in `~/Library/Application Support/de.brettspielverwaltung.hoerbuecher/Versionen`.
  Auf einem anderen Mac beginnt die Zählung bei `CURRENT_PROJECT_VERSION` neu; dort bei Bedarf den letzten Stand eintragen.
- Die Stellen davor (`MARKETING_VERSION`) werden in Xcode von Hand geändert.

## iCloud-Sync

Abgeglichen werden Hörbücher, Notizen, Bilder, Tags und Quellen über die private iCloud-Datenbank des eigenen Accounts.
Darstellung und Hintergrundbild bleiben je Gerät. Der Stand steht unter „Einstellungen“ → „iCloud-Sync“.

- Nötig ist eine bezahlte Mitgliedschaft im Apple Developer Program. Ohne sie in `Config/iCloud.xcconfig`
  `ICLOUD_SYNC = NO` setzen.
- Hörbücher, die schon auf dem Gerät sind, bleiben erhalten und werden hochgeladen.
- Doppelte Tags und Quellen führt die App nach dem Abgleich zusammen, doppelte Hörbücher nicht. Haben zwei Geräte
  schon dieselbe Sammlung, auf dem zweiten die App vor der Umstellung löschen (vorher als ZIP exportieren).
- „Alle Daten löschen“ löscht auf allen Geräten.
- Vor TestFlight oder App Store muss das Schema in der [CloudKit Console](https://icloud.developer.apple.com) in die
  Produktionsumgebung übernommen werden. Danach lassen sich Felder nur noch ergänzen.
