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
