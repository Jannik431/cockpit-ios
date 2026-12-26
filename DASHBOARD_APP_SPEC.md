# Cockpit – Trainings-Dashboard für iOS

Projektspezifikation · App-UI Deutsch, Code und Kommentare Englisch

---

## 1. Ziel

Cockpit ist eine persönliche iOS-App zur **Erfassung und Rückmeldung** im eigenen Training. Das Dashboard zeigt:

- Schlaf, HRV und Ruhepuls aus Apple Health im Vergleich zur **eigenen Norm**
- das **anstehende Training** aus einem importierten Wochenplan
- einen kurzen, **personalisierbaren Wohlbefinden-Fragebogen**

Die Daten werden als **versionierter Wochenbericht** (JSON + Markdown) exportiert und dienen als saubere Grundlage für die Trainingsplanung.

**Zweitziel:** Die Daten bilden die Grundlage für ein Data-Science-Projekt (Abschnitt 9).

**Nicht-Ziele:** Social-Funktionen, Cloud-Sync, Accounts, KI-Coach in der App, eigener Server, App-Store-Veröffentlichung.

---

## 2. Architekturentscheidungen

| Thema | Entscheidung | Begründung |
|---|---|---|
| Trainingsplan | Die Planung (außerhalb der App) legt pro Planung eine neue `plan_*.json` im Cloud-Ordner an; der Nutzer lädt sie einmal in die App, die eine lokale Kopie behält | Jede Datei hat genau einen Schreiber; Drive-Ordner lassen sich auf dem iPhone nicht verknüpfen, und die Planung kann Dateien nicht überschreiben |
| Ist-Werte | Die App schreibt `training_log.csv` (eine Zeile pro Übung und Einheit) in denselben Ordner, die Planung liest | Kein Eintragen in einer Tabelle am Handy, trotzdem keine Zwei-Wege-Synchronisation |
| Sync | Keine Zwei-Wege-Synchronisation in v1 | Häufigste Fehlerquelle |
| Datenhaltung | Lokal auf dem Gerät (SwiftData), kein Backend, keine Cloud | Gesundheitsdaten |
| Readiness-Score | Nicht in v1; zuerst nur Rohabweichungen | Ein ungeprüfter Score täuscht Genauigkeit vor |
| Regeln | Vom Nutzer konfigurierbar, erscheinen als **Hinweis**, nie als Entscheidung | Keine medizinischen Aussagen |
| Fragebogen | Fester Kern mit stabiler Skala + bedingte Zusatzfragen | Vergleichbarkeit über die Zeit |
| Export | Datei (JSON/Markdown); Schreiben in die Plan-Tabelle frühestens Phase 3 | Erst einfach, dann ausbauen |

**Tech-Stack:** iOS 17+, SwiftUI, SwiftData, Swift Charts, HealthKit (nur lesen). Keine externen Abhängigkeiten in v1.

---

## 3. Datenquelle: Apple Health

Ein Fitness-Tracker schreibt über seine Hersteller-App in Apple Health. Welche Metriken in welcher Form ankommen, wird zuerst mit einem **Health Explorer** (Debug-Ansicht) geprüft.

Zu lesende Typen: `sleepAnalysis`, `heartRateVariabilitySDNN`, `restingHeartRate`, optional `heartRate` und Workouts.

- **Mehrere Quellen** können parallel schreiben → Quelle je Messwert speichern, Duplikate vermeiden, Quellen nicht mischen.
- **Schlaf** kommt als `asleepUnspecified` oder in Phasen (`core/deep/REM`, `awake`, `inBed`) → beides robust behandeln. Eine Nacht zählt zum **Aufwach-Tag**.
- **HRV** vom Handgelenk ist verrauscht → Trends statt Einzelwerte; Metrik im UI klar benennen.
- Datum immer als **lokaler Kalendertag** (Zeitzone, Sommerzeit).
- Sync-Verzögerung einplanen: „Daten noch nicht da“ ist ein normaler Zustand.

### Erkenntnisse aus dem Health Explorer (30 Tage Realdaten)

| Typ | Befund | Konsequenz |
|---|---|---|
| Schlaf | Eine Quelle; Phasen (Kern/Tief/REM/Wach) und genau ein „Im Bett“-Eintrag pro Nacht | Längster „Im Bett“-Eintrag pro Aufwach-Tag ist die Nacht; Phasen zählen per Mittelpunkt dazu; Nickerchen werden ignoriert |
| HRV | ~3 Werte pro Nacht. Die Tracker-App zeigt **RMSSD**, in Health steht **SDNN**; die Zahlen weichen ab. Apple Health hat keinen RMSSD-Typ, und der Hersteller bietet keine öffentliche API | Eigene Metrik `healthkit_sdnn`, nie mit Werten aus der Tracker-App mischen; Rohwerte der Nacht speichern, Nachtmittel daraus |
| Ruhepuls | Ein Wert pro Tag, Zeitstempel ist ein Datumsstempel (00:00, in der Sommerzeit 01:00) | Zuordnung nach Kalendertag |
| Herzfrequenz | Mehrere tausend Werte pro Tag, im Training dichter | Wird nicht importiert; bei Bedarf später gezielt pro Workout |
| Workouts | Typen brauchbar: Krafttraining = Gym, „Andere“ (automatische Erkennung) = Handball; Spiele werden teils in mehrere Workouts geteilt | Typ nur als Vorschlag; gleiche Art mit < 30 min Abstand = eine Einheit |

---

## 4. Dashboard (Tageskarte)

1. Schlaf letzte Nacht + Abweichung von der Norm
2. HRV + Abweichung
3. Ruhepuls + Abweichung
4. Fragebogen-Status (heute ausgefüllt?) + Button
5. Anstehendes Training
6. Hinweise aus konfigurierten Regeln, klar als Hinweis markiert

**Baselines** (mit Unit-Tests abgesichert):
- Fenster 7 Tage (kurz) und 30 Tage (Norm); **Median** und Streuung (MAD oder SD)
- HRV vor z-Score ggf. log-transformieren
- Abweichungen erst ab ca. 14 Tagen Daten, sonst „zu wenig Daten“
- Fehlende Werte sichtbar machen, nie still interpolieren
- Ampelfarben nur mit transparenter Schwelle, keine medizinische Bewertung

**Umgesetzt** (`BaselineCalculator`, alle Konstanten an einer Stelle und in der App erklärt):
- **Norm:** Median der 30 Tage *vor* dem Tag (der Tag selbst zählt nicht mit), ab 14 vorhandenen Werten
- **Kurzfristig:** Median der letzten 7 Tage *inklusive* des Tages, ab 4 Werten, als Trend gegen die Norm
- **Abweichung:** Differenz in der Einheit der Metrik und robuster z-Wert `(x − Median) / (1,4826 × MAD)`; HRV auf ln-Skala
- **Einordnung:** |z| < 1 im Normbereich, 1 ≤ |z| < 2 leicht, |z| ≥ 2 deutlich über/unter der Norm; MAD = 0 → „keine Streuung“, kein z
- Fehlende Tage zählen als fehlend (`x von 30`), es wird nichts aufgefüllt

**Tageskarte umgesetzt:**
- **Schlaf:** Dauer und Abweichung zur Norm, dazu der Nachtverlauf der letzten Nacht als Hypnogramm (Tief/Kern/REM/Wach) mit Minuten je Phase. Die Phasen-Intervalle werden dafür pro Nacht gespeichert.
- **HRV und Ruhepuls:** Wert, Abweichung und die letzten 10 Tage (30 Tage wirkten zu flach) mit Normbereich als Band und Median gestrichelt. Jeder Punkt ist gegen die Norm seines eigenen Tages eingefärbt; Lücken bleiben Lücken.
- Darunter das heutige Training aus Apple Health (Art als Vorschlag) und ein Platzhalter für den Fragebogen. Die Methode wird in der App erklärt.
- **Farben nach Auswirkung** (Entscheidung des Nutzers): grün = Normbereich oder günstige Richtung, gelb = ungünstig; ob leicht oder deutlich, steht als Wort dabei (geändert am 26.12.2026, vorher Orange für „deutlich“). Rot nur bei echten Stopps. Günstig: mehr Schlaf, höhere HRV, niedrigerer Ruhepuls. Das ist eine Faustregel zur Orientierung; die App sagt das in der Erklärung auch so. Zahlen bleiben neutral gefärbt (Kontrast), die Farbe steckt im Statuswort und in den Punkten. Alle Regeln: [docs/design-system.md](docs/design-system.md).

---

## 5. Fragebogen

Täglich unter 30 Sekunden.

- **Fester Kern** (stabile IDs, Skala 1–7, angelehnt an den Hooper-Index): `sleep_quality`, `fatigue`, `muscle_soreness`, `stress`, optional `mood`
- **Bedingte Zusatzfragen:** Beschwerden je Körperregion (0–10, Regionen konfigurierbar), Alkohol, Freitext
- **Nach jeder Einheit:** Session-RPE (0–10) und Dauer
- **Wöchentlich:** längerer Check (Motivation, Gesamtbelastung, Besonderheiten)

Regeln: Fragen-IDs und Skalen nie stillschweigend ändern; jede Änderung erhöht `schemaVersion`, alte Antworten bleiben. Fehlende Antworten bleiben `null`.

**Umgesetzt: Katalog Version 6** (`QuestionCatalog`), Einheiten-Skalen Version 3 (`SessionScales`). Antworten behalten die Version, in der sie gegeben wurden; Antworten auf nicht mehr gestellte Fragen bleiben gespeichert.

| Zeitpunkt | Fragen (ID) | Skala |
|---|---|---|
| Morgen-Check | `sleep_quality`, `energy`, `training_motivation` | 1–7, höher = besser |
| | `stress_level`, `muscle_soreness_level` → ab 2 `muscle_soreness_region` (Beine, Oberkörper, Schulter, Rücken, Arme) | 1–7, 1 = gering/keiner, 7 = stark; Mehrfachauswahl |
| | `illness` → bei „leichte“/„krank“ `symptoms` (Hals, Schnupfen, Husten, Fieber, Magen-Darm, Gliederschmerzen) | Auswahl; Mehrfachauswahl |
| | `pain_<region>_morning` für Knie links/rechts, Schulter links/rechts, Rücken, Ellenbogen | 0–10 (NRS), Schnellwahl „Keine Beschwerden“ |
| | `hrv_rmssd_zepp` (optional), `body_weight` (optional, Wiegetage Mo/Mi/Fr) | ms, kg |
| Mittag (ab 12 Uhr) | `energy_midday` | 1–5, auch direkt aus der Benachrichtigung |
| Abend-Check (ab 17 Uhr, bis 4 Uhr nachts für den Vortag) | `knee_daily_left/right` (Knie im Alltag, ohne Training) | 0–10 |
| | `knee_red_flag` → `knee_red_flag_types` (Wegknicken, Instabil, Schwellung, Drehschmerz, Blockade, Kniescheibe, Nachtschmerz) | ja/nein; Mehrfachauswahl |
| | `symptoms_time_of_day` (keine / morgens / tagsüber = nach dem Morgen aufgetreten / ganztags; abends jederzeit änderbar, auch per Benachrichtigung), `long_static_posture` (> 2 h am Stück gestanden/gesessen) | Auswahl; ja/nein |
| | `pain_<region>_evening` für Schulter links/rechts, Rücken, Ellenbogen | 0–10 |
| | `food_amount`, `protein_ok`, `caffeine_drinks` (alle Koffein-Getränke) → `last_caffeine_time`, `alcohol_drinks` | Auswahl, ja/nein, Anzahl, Uhrzeit, Anzahl |
| Pro Einheit | Einheit laut Plan (A, B, C, C-Light, D, Handball, Spiel, Sonstiges; daraus Art und Spiel/Training), Session-RPE, Dauer, Beschwerden während der Einheit (Knie und Schulter je links/rechts, Ellenbogen; bei Schulterschmerz Auslöser: Bank, Klimmzug, Wurf, Sonstiges); bei Handball Spielminuten (nur Spiel), Wurfvolumen | Auswahl; Borg CR10 0–10; 0–10; Minuten; kaum/wenig/mittel/viel |

Versionen: Katalog 1 → 2 ersetzt die abendliche Knie-Frage (`pain_knee_*_evening`) durch „Knie im Alltag“ und ergänzt Symptome und die Mittagsfrage. Katalog 3 → 4: Stress und Muskelkater neu beschriftet mit 1 = gering, 7 = stark (neue IDs `stress_level`, `muscle_soreness_level`). Die alten Fragen waren zwar mit 7 = entspannt/keiner beschriftet, wurden aber immer als 1 = gering, 7 = stark beantwortet; ältere Antworten werden deshalb unverändert übernommen. Ein Wert, den eine frühere App-Version beim erneuten Speichern fälschlich umgedreht hat (8 − Wert), wird beim Lesen wieder durch den Originalwert ersetzt. Katalog 2 → 3: Koffein als Anzahl (`caffeine_drinks` statt `caffeine_today`), Symptom-Zeitpunkt, Knie-Warnzeichen, langes Stehen/Sitzen. Einheiten-Skalen 1 → 2 ergänzen Knie und Spielminuten, 2 → 3 die Einheit laut Plan (Schema V3: `CompletedSession.planUnit`), 3 → 4 Schulter- und Ellenbogenschmerz während der Einheit (Schema V4), 4 → 5 feste Einheiten und Schulter-Auslöser (Schema V5). Katalog 4 → 5: Muskelkater-Region. Katalog 5 → 6: Symptom-Zeitpunkt mit „tagsüber“ (`symptoms_time_of_day` statt `symptoms_time`; alte Antworten werden übertragen, „ganztags“ bleibt „ganztags“).

- **Timing:** Die Tageskarte zeigt Morgen-Check, Mittagsfrage und Abend-Check mit Status. Eine Einheit aus Apple Health, die vor mindestens 30 Minuten geendet hat und noch kein RPE hat, erscheint oben als Hinweis. Vor 4 Uhr gilt noch der Vortag („logischer Tag“).
- **Vergangene Tage:** Über den Tagesumschalter lassen sich frühere Tage ansehen und Check-ins und Einheiten nachtragen.
- **Einheiten:** Selbst erfasste Einheiten lassen sich löschen; falsch erkannte Workouts aus Apple Health lassen sich ausblenden (zählen dann nirgends mit, wieder einblendbar).
- **Push-Erinnerungen** (lokal, `ReminderPlanner`): Wiegen Mo/Mi/Fr/So 8:30, Spielminuten am Spieltag, wenn ein Spiel ohne Minuten erfasst ist, 21:00 „Hattest du heute Symptome?“ mit Antwortknöpfen (entfällt, wenn schon beantwortet), Morgen-Check 9:00, Mittag 13:30 (mit Antwortknöpfen 1–5), Abend-Check 22:30. Sie werden 10 Tage im Voraus geplant (iOS erlaubt höchstens 64 gleichzeitig), bei jedem App-Start und nach jedem gespeicherten Bogen neu berechnet und entfallen, wenn der Check schon erledigt ist. Antippen öffnet den passenden Bogen. Alle Erinnerungen haben Ton; ob das iPhone dabei vibriert, hängt von den Haptik-Einstellungen ab. „Zeitkritische“ Benachrichtigungen (durchbrechen Fokus-Modi) gibt es mit dem kostenlosen Entwickler-Account nicht.
- **RPE bei Eingang der Einheit:** HealthKit-Hintergrundzustellung (`HKObserverQuery`, Entitlement `healthkit.background-delivery`, funktioniert mit dem kostenlosen Account). Kommt ein neues Workout in Apple Health an, importiert die App im Hintergrund und plant eine Erinnerung 30 Minuten nach Ende der Einheit (bei später Synchronisierung sofort, aber nur einmal). Bei Handball fragt sie Session-RPE und Wurfvolumen ab. Wann iOS die App weckt, entscheidet das System; bei gesperrtem iPhone kann es sich verzögern.
- **Speicherung:** `QuestionnaireEntry` (Tag, Phase, Katalog-Version, Antworten als JSON) und `CompletedSession` (bestätigte Art, Dauer, RPE, Last = RPE × Dauer, verknüpfte Workout-IDs). Ab hier gibt es ein versioniertes SwiftData-Schema mit Migrationsplan; der alte, unversionierte Speicher (nur Health-Daten) wird einmalig neu angelegt und neu importiert.
- **Zepp-RMSSD** bekommt ab 14 Werten eine eigene Norm und erscheint als eigene Zeile in der HRV-Kachel, nie vermischt mit SDNN.

---

## 6. Datenmodell (Skizze)

Umgesetzt (Phase 1): `DailyMetrics` und `HealthWorkout`. Der Rest ist noch Skizze.

```swift
@Model final class DailyMetrics {              // re-importable from Apple Health
    @Attribute(.unique) var day: Date          // local wake day (start of day)
    var inBedStart: Date?, inBedEnd: Date?
    var asleepMin: Int?, awakeMin: Int?
    var coreMin: Int?, deepMin: Int?, remMin: Int?, unspecifiedMin: Int?
    var sleepSource: String?
    var hrvMetric: String?                     // "healthkit_sdnn"
    var hrvSamplesJSON: Data?                  // raw night samples [{time, ms}]
    var hrvNightMeanMs: Double?
    var hrvSource: String?
    var restingHR: Double?
    var restingHRSource: String?
    var fetchedAt: Date
}

@Model final class HealthWorkout {
    @Attribute(.unique) var healthID: UUID     // HealthKit UUID
    var day: Date
    var start: Date, end: Date
    var activityTypeRaw: Int                   // kind is only suggested from this
    var activityTypeName: String?
    var sourceBundleID: String
}

@Model final class QuestionnaireEntry {
    var day: Date
    var schemaVersion: Int
    var coreAnswersJSON: Data                  // {"sleep_quality":5,...}
    var extraAnswersJSON: Data?
    var note: String?
    var completedAt: Date
}

@Model final class PlannedSession {
    var date: Date
    var kind: String                           // "gym" | "handball" | "other"
    var title: String
    var exercisesJSON: Data?
    var sourceWeekLabel: String?
}

@Model final class CompletedSession {
    var date: Date
    var kind: String
    var durationMin: Int?
    var sessionRPE: Int?                       // 0-10
    var note: String?
    var plannedSessionID: UUID?
}

@Model final class Rule {                      // user-configured hints, not decisions
    var id: UUID
    var name: String
    var definitionJSON: Data
    var message: String
    var enabled: Bool
}
```

**Import:** Beim ersten Start die letzten 90 Tage, danach ab dem letzten gespeicherten Tag minus 3 Tage (spät synchronisierte Werte werden nachgezogen). Upsert nach Tag bzw. HealthKit-UUID. Pro Metrik wird nur die Quelle mit den meisten Werten verwendet.

**Hinweis:** Sobald nicht wiederherstellbare Daten (Fragebogen, Session-RPE) gespeichert werden, kommt ein versioniertes SwiftData-Schema (`VersionedSchema`) mit Migrationsplan dazu.

---

## 7. Import und Export

**Plan und Trainingslog (Entwurf):** `plan_*.json` (von der Planung geschrieben, von der App gelesen) und `training_log.csv` (von der App geschrieben). Formate, Felder und Regeln in [docs/plan-format.md](docs/plan-format.md). Jeder Plan ist eine neue Datei, weil die Planung über ihren Drive-Zugang nur anlegen, nicht überschreiben kann. Geprüft auf dem Gerät: Eine einzelne Drive-Datei lässt sich öffnen und lesen, einen Drive-Ordner bietet die Dateiauswahl nicht an. Deshalb lädt der Nutzer jeden neuen Plan einmal in die App (Daten → Trainingsplan), die App behält eine lokale Kopie.

**Export (Tages-CSV, umgesetzt):** `cockpit_export.csv` (`CSVExport`, `ExportService`). Die Trainingsplanung liest diese eine Datei direkt.
- UTF-8, Komma als Trenner, Dezimalpunkt, Datum `JJJJ-MM-TT`, eine Zeile pro Tag, immer alle Tage vom ersten Tag mit Daten bis heute.
- Leer = nicht erfasst, nie 0. Einheit steht im Spaltennamen. Spalten werden nur hinten ergänzt; `schema_version` steigt, wenn sich eine Bedeutung ändert.
- Spalten: `datum, knie_morgen_links, knie_morgen_rechts, knie_belastung_links, knie_belastung_rechts, knie_alltag_links, knie_alltag_rechts, schulter_links, schulter_rechts, ruecken, ellenbogen, schlaf_h, hrv_rmssd_ms, gewicht_kg, notiz, ruhepuls_bpm, alkohol_drinks, krank, symptome, handball_belastung, spielminuten, wurfvolumen, kaffee, letzter_kaffee_uhrzeit, energie_mittag, trainingslast_au, schema_version, fieber, symptome_zeit, knie_rote_flagge, knie_rote_flagge_art, einheit_1, minuten_1, rpe_1, einheit_2, minuten_2, rpe_2, einheit_3, minuten_3, rpe_3, kaffee_tassen, stehen_sitzen_lang, muskelkater, stress, schulter_belastung_links, schulter_belastung_rechts, ellenbogen_belastung, schulter_ausloeser, muskelkater_region, hrv_messart, einschlafzeit, einheit_4, minuten_4, rpe_4` – bei mehr als 4 Einheiten an einem Tag ganz hinten zusätzlich `einheit_5, minuten_5, rpe_5` usw.
- Herkunft: Schmerzen morgens aus dem Morgen-Check; `knie_alltag` aus dem Abend-Check; `knie_belastung`, `schulter_belastung`, `ellenbogen_belastung` = höchster Wert der Einheiten des Tages; `schlaf_h` = Nacht, die am Morgen des Tages endet; `hrv_rmssd_ms` nur aus dem Zepp-Feld (RMSSD), nie SDNN; `krank` = 1 schon bei leichten Anzeichen, Details in `symptome` (mit `;` getrennt); `handball_belastung` aus dem höchsten Handball-RPE (bis 4 leicht, 5–6 mittel, ab 7 hart); `wurfvolumen` = höchste Stufe des Tages; `kaffee` 0/1, die Uhrzeit nur bei 1; `trainingslast_au` = Summe RPE × Minuten der Einheiten mit RPE; `notiz` = Notizen von morgens, abends und aus den Einheiten, mit „ | “ getrennt; `fieber` = 1, wenn bei den Symptomen „Fieber“ angekreuzt ist (0 bei keinen Krankheitszeichen); `knie_rote_flagge_art` mit `;` getrennt; `einheit_n/minuten_n/rpe_n` = Einheiten des Tages nach Startzeit, auch Workouts aus Apple Health ohne Eintrag (dann nur Minuten); ältere Einträge ohne Plan-Einheit: Handball/Spiel/Sonstiges abgeleitet, Gym leer; `kaffee_tassen` = Anzahl Koffein-Getränke, `kaffee` daraus 0/1 (vorher ja/nein); `symptome` und `symptome_zeit` = „keine“ bei krank = 0 (sonst leer, wenn nicht erfasst); `symptome_zeit` ∈ keine, morgens, tagsüber, ganztags, es zählt der letzte Stand des Tages; `einheit_n` immer einer von A, B, C, C-Light, D, Handball, Spiel, Sonstiges (ältere Werte: A-moderat/A_kurz → A, C-kurz → C, Plyo2 → Sonstiges); `schulter_ausloeser` und `muskelkater_region` mit „|“ getrennt; `muskelkater_region` nur bei muskelkater ≥ 2 (1 = keiner); `hrv_messart` = „Zepp“, sobald `hrv_rmssd_ms` gefüllt ist (Apple-HRV wird nie in diese Spalte geschrieben); `einschlafzeit` = Beginn der ersten Schlafphase in der Nacht nach diesem Tag (also am Abend dieses Tages, auch nach Mitternacht), damit sie in derselben Zeile wie der letzte Kaffee steht; `muskelkater` und `stress` = 1–7, 1 = gering, 7 = stark (ab `schema_version` 2; in Version 1 war `muskelkater` 0–6).
- **Ablage:** Die Datei wird einmal über die Dateien-App verknüpft (z. B. in einem Cloud-Ordner der Trainingsplanung) und danach nach jedem gespeicherten Check-in, jeder Einheit und beim Öffnen überschrieben. Auf dem Gerät mit Google Drive geprüft: Die verknüpfte Datei wird zuverlässig überschrieben. Als Rückfall gibt es „Datei teilen“.

**Export (Wochenbericht, geplant):** `weekly_report_<YYYY>-W<ww>.json` (versioniert) und `.md` (kompakte Zusammenfassung ohne Interpretation).

```json
{
  "schemaVersion": 1,
  "week": { "isoWeek": "2026-W47", "from": "2026-11-16", "to": "2026-11-22" },
  "baselines": { "windowDays": 30, "sleepMedianMin": 440, "hrvMedianMs": 60, "restingHrMedian": 55 },
  "days": [
    {
      "date": "2026-11-16",
      "sleep": { "durationMin": 432, "stages": null },
      "hrv": { "ms": 58, "source": "Tracker", "zVsBaseline": -0.3 },
      "restingHr": { "bpm": 54 },
      "questionnaire": { "schemaVersion": 1, "core": { "sleep_quality": 5, "fatigue": 3 }, "extra": null, "note": null },
      "sessions": [ { "kind": "gym", "durationMin": 70, "sessionRPE": 7 } ]
    }
  ],
  "dataQuality": { "missingDays": [], "notes": [] }
}
```
*(Beispielwerte, synthetisch)*

Regeln: Schema nur additiv erweitern; fehlende Werte `null`, nie 0; Qualitätshinweise (fehlende Tage, Quellenwechsel) immer mitliefern.

---

## 8. Phasen

**Phase 1 – Daten und Tageskarte:** HealthKit-Zugriff und Health Explorer, Baselines mit Tests, Tageskarte, Fragebogen-Kern, JSON-Export.
*Abnahme:* Eine Woche Realdaten ohne Absturz; Werte stimmen stichprobenartig mit Apple Health überein; „zu wenig Daten“ und „nicht synchronisiert“ werden sauber angezeigt.

**Bereits zusätzlich umgesetzt:** Belastungs-Monitoring (Wochenlast nach Art, Tageslast, akut 7 Tage vs. Ø 28 Tage mit Hinweis auf die umstrittene ACWR, Monotonie und Strain nach Foster, Wurfvolumen pro Woche, Knie neben der Last) und Gewichtsverlauf (Trend = Mittel der letzten 3 Wiegungen).

**Phase 2 – Plan und Logging:**
- 2.0 Formate abstimmen (`plan_*.json`, `training_log.csv`), Drive-Lesetest, Plan laden mit lokaler Kopie.
- 2.1 Plan anzeigen (umgesetzt): Karte „Plan heute“ mit Einheit, Übungen (Pflicht/optional, Superset, Soll-Werte), Knie-Ampel, aktiven Regeln und Bedingungen als Hinweis mit Alternative; noch offene flexible Einheiten der Woche; Wochenansicht; Einheit beim RPE aus dem Tagesplan vorausgewählt; Warnung auf „Heute“ 48 h vor Ablauf der App-Signatur und Erinnerung am Vorabend um 19 Uhr.
- 2.2 Logging pro Übung (umgesetzt): „Training eintragen“ an der Plan-Karte, je Übung Gewicht (±2,5 kg oder getippt), Wiederholungen je Satz, RIR des letzten Satzes, Notiz oder „entfallen“; vorausgefüllt aus Plan und letztem Mal (gleiche Übung und Rolle), Status automatisch, e1RM und Vorschlag fürs nächste Mal nach `progression`. Datenmodell `ExerciseLog` als Schema V6. `training_log.csv` wird nach jeder Übung geschrieben, nie mit weniger Zeilen; beim Verknüpfen werden fehlende Einträge aus der Datei übernommen. Den Schrumpfschutz hat jetzt auch der Tages-Export. Einige Wochen parallel zur Tabelle.
- 2.2b Trainingsmodus (umgesetzt): Vollbild-Seite pro Einheit, Übungen als Karten, Sätze einzeln abhaken (jeder Haken speichert sofort), Pausentimer nach jedem Satz mit der Pause aus dem Plan (Superset: erst zum Partner, dann Pause), Mitteilung bei Pausenende auch bei gesperrtem Bildschirm, Trainingstimer, Bildschirm bleibt an. Ein laufendes Training übersteht das Schließen der App und erscheint als Banner auf „Heute“. Ohne Uhr-Workout fragt die App nach dem Beenden, ob die Belastung jetzt eingetragen werden soll. Einheiten an anderen Tagen oder aufgeteilt: Einträge tragen immer das echte Datum; „Heute“ zeigt alle noch offenen Einheiten der Woche (angefangene, verpasste, flexible, spätere); eine Einheit ist fertig, wenn alle Pflichtübungen eingetragen oder als entfallen markiert sind. Export-Dateien werden im Hintergrund geschrieben.
- 2.2c Schulter-Ampel (umgesetzt) analog zur Knie-Ampel, aus Schulter morgens, Schulterschmerz in der Einheit und Wurfvolumen am Vortag; auf der Plan-Karte neben der Knie-Ampel und als Bedingung `shoulder_light` für Plan-Regeln. App-Icon (Anzeige mit Ampelzonen) per Skript erzeugt.
- 2.2d Nach dem ersten Gym-Test (umgesetzt): mehrere angefangene Trainings, eins läuft, die anderen sind pausiert und behalten ihre Zeit bis „Training beenden“; Pause verlängern/verkürzen verschiebt auch die Mitteilung; Abschlussblatt nach dem Training (Dauer, Übungen, Sätze, Volumen, Steigerungen fürs nächste Mal, Belastung eintragen nur ohne Uhr-Workout); Gewichtstrend als durchgehende Linie; Mehrfachauswahl (Symptome, Schulter-Auslöser) einheitlich zweispaltig.
- 2.2e Tagesform und Kraftform (umgesetzt, Grenzwerte als Entwurf), Abschlussblatt mit allen Übungen des Tages:
  - **Tagesform** (Karte auf „Heute“ nach dem Morgen-Check, statt eines Readiness-Scores): Stufe in Worten mit den Gründen. Signale: Schlafqualität, Energie, Lust, Muskelkater, Stress gegen den eigenen Median der letzten 28 Tage (2 Punkte schlechter = leicht, 3 = deutlich; mit weniger als 7 Vergleichstagen nur die zwei schlechtesten Skalenwerte); Schlafdauer, Ruhepuls, HRV (Zepp, sonst Apple) mit denselben Normbändern wie die Kacheln; Knie- und Schulter-Ampel (Gelb leicht, Rot deutlich); Last der letzten 7 Tage bis gestern gegen den 4-Wochen-Schnitt (> 1,3 leicht, > 1,5 deutlich); Krankheitszeichen. Leicht = 1, deutlich = 2 Punkte: 0 Bereit, 1–2 Normal, 3–5 Eher locker, ab 6 Schonen. Krank oder eine rote Ampel = Schonen, leichte Krankheitszeichen mindestens Eher locker. Die Stufe erscheint ab 3 von 5 beantworteten Befinden-Fragen; krank oder eine rote Ampel zeigt sie immer. Keine Zahl, kein Export.
  - **Leistungsform:** im Training e1RM gegen den Schnitt der letzten 3 Einträge derselben Übung und Rolle, „Neuer Bestwert“; unter Verlauf → Kraft „Kraftform“ je Grundübung letzter e1RM in % vom Bestwert und Trend (Schnitt der letzten zwei gegen die zwei davor, ±2 %).
  - **Abschlussblatt:** alle Übungen des Tages, auch aus anderen Einheiten, mit bewegtem Gewicht (Last × Wdh) und Bestwerten; Gesamtzeit aller Trainings des Tages.
- 2.2f Design-Umbau (umgesetzt): drei Tabs **Heute / Training / Verlauf**, Einstellungen (Export, Daten, Diagnose) hinter dem Zahnrad. „Heute“ hat eine feste Hauptaktion nach Tageszeit: laufendes Training, Morgen-Check (bis 17 Uhr), Belastung, Training starten, Abend-Check. Werte sind kompakte Zeilen, Hypnogramm und 10-Tage-Grafik öffnen sich beim Antippen. Tagesform mit vier Segmenten. Training: Tagesplan, offene Einheiten, Woche, Plan laden. Verlauf: Belastung, Körper, Kraft. Fehlgeschlagenes Speichern wird gemeldet, Formulare lassen sich mit ungespeicherten Eingaben nicht wegwischen, Löschen fragt nach. Mitteilungen fragt iOS erst nach dem ersten Check-in ab.
- 2.2g Automatische Zuordnung (umgesetzt): Beim Eintragen der Belastung bestimmt die App die Einheit selbst. Reihenfolge: Übungen, die während der Aufzeichnung abgehakt wurden (± 20 min, bei mehreren Einheiten die mit den meisten Einträgen), sonst Übungen desselben Tages ohne eigenen Eintrag, sonst Tagesplan, sonst „Handball“ bei erkanntem Handball. Handball wird nie einer Gym-Einheit zugeordnet. Eine Zeile zeigt Ergebnis und Herkunft, „Ändern“ korrigiert. Ohne Anhaltspunkt bleibt die Einheit leer.
- 2.3 Verlauf pro Übung (Gewicht, Wdh, e1RM), optional Übernahme der Altdaten aus der Tabelle.
*Abnahme:* Eine Trainingswoche wird ausschließlich in der App geloggt, und die Planung kann daraus ohne Nacharbeit die nächste Woche planen.

**Phase 3 – Ausbau:** Wochenbericht JSON + Markdown (falls Tages-CSV und Trainingslog nicht reichen), Pausen-Timer/Live Activity, Auswertungen und Charts.

---

## 9. Data-Science-Anschluss

- **Frage:** Sagt ein Readiness-Maß (Schlaf, HRV, Ruhepuls, Belastung) das Befinden am nächsten Tag besser voraus als einfache Baselines?
- **Methode:** gleitende Mittel und z-Scores gegen die eigene Norm vs. kleines ML-Modell (z. B. Ridge, Gradient Boosting); zeitliche Kreuzvalidierung ohne Zukunfts-Leckage.
- **Ehrliche Erwartung:** n = 1, verrauschte Daten; auch „nicht besser als die Baseline“ ist ein gültiges Ergebnis.

Deshalb schon in der App: stabile Fragen-IDs, versionierte Schemata, Quelle je Messwert, fehlende Werte als `null`.

---

## 10. Datenschutz

- Gesundheitsdaten bleiben lokal, keine Cloud, kein Tracking.
- **Keine echten Daten im Repository**; Tests und Beispiele nutzen synthetische Daten.
- Exportdateien sind sensibel. Ausnahme (Entscheidung des Nutzers): Die Tages-CSV wird automatisch in die einmal bewusst verknüpfte Datei geschrieben, auch wenn diese in einem Cloud-Ordner liegt. Andere Exporte werden nur bewusst geteilt.
- Die App trifft **keine medizinischen Aussagen**; Hinweise sind Orientierung.
