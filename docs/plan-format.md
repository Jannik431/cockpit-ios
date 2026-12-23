# Plan und Trainingslog: Dateiformate (Entwurf v1)

Status: **Entwurf zur Abstimmung**, noch nicht umgesetzt. Alle Werte in den Beispielen sind synthetisch.

## Rollen

| Datei | Schreibt | Liest | Inhalt |
|---|---|---|---|
| `plan_<JJJJ-MM-TT>T<HHMM>.json` | Planung (Claude, außerhalb der App) | App | aktuelle Phase, Regeln, Übungskatalog, Wochen mit Einheiten und Übungen |
| `training_log.csv` | App | Planung, Nutzer | Ist-Werte: eine Zeile pro Übung und Einheit |
| `cockpit_export.csv` | App | Planung | Tageswerte wie bisher, unverändert |

Jede Datei hat genau **einen Schreiber**. Es gibt keine Zwei-Wege-Synchronisation. Alle Dateien liegen im selben Cloud-Ordner.

**Jeder Plan ist eine neue Datei, die der Nutzer einmal lädt.** Die Planung kann über ihren Drive-Zugang Dateien nur anlegen, nicht überschreiben. Sie legt deshalb bei jeder Planung eine neue Datei `plan_<JJJJ-MM-TT>T<HHMM>.json` an (Zeitpunkt der Planung, lokale Zeit). Die App kann auf dem iPhone keinen Google-Drive-Ordner verknüpfen, nur einzelne Dateien öffnen. Der Nutzer lädt die neue Datei deshalb über „Daten → Trainingsplan → Plan laden“. Die App behält eine lokale Kopie, damit der Plan auch ohne Netz verfügbar ist; die zuletzt geladene Datei ist der aktuelle Plan, frühere Kopien bleiben als Historie. Phasenplanung, Ziele und Begründungen bleiben im Übergabe-Dokument der Planung, nicht in der App.

## Plan-Datei (`plan_*.json`)

Grundsätze:

- `schema_version` steigt, wenn sich die Bedeutung eines Feldes ändert. Neue optionale Felder erhöhen die Version nicht. Die App ignoriert unbekannte Felder.
- **IDs sind stabil.** Eine Übungs-ID (`exercises[].id`) bezeichnet immer dieselbe Bewegung, auch wenn sich Name oder Notiz ändern. Nur so ist der Verlauf über Wochen auswertbar. Eine neue Variante bekommt eine neue ID.
- Fehlende Werte fehlen oder sind `null`, nie 0.
- Datum als `JJJJ-MM-TT` (lokaler Kalendertag), Zeitpunkte als ISO 8601 mit Zeitzone.
- Zahlen mit Dezimalpunkt.

### Aufbau

```json
{
  "schema_version": 1,
  "written_at": "2027-01-04T18:30:00+01:00",
  "phase": {
    "id": "aufbau-2",
    "title": "Aufbau 2",
    "from": "2027-01-04",
    "until": "2027-01-31",
    "note": "Kurzbeschreibung der Phase"
  },
  "rules": [
    {
      "id": "schulter_3",
      "text": "Schulter morgens ≥ 3: kein Überkopfdrücken, Klimmzug als Band-Latzug.",
      "when": [{ "metric": "shoulder_morning", "min": 3 }]
    }
  ],
  "exercises": [
    { "id": "trap_bar", "name": "Trap Bar Deadlift", "category": "leg", "measure": "kg" },
    { "id": "bench", "name": "Bankdrücken", "category": "push", "measure": "kg" },
    { "id": "pullup", "name": "Klimmzug (Gesamtlast)", "category": "pull", "measure": "kg" },
    { "id": "split_squat", "name": "Split Squat", "category": "leg", "measure": "kg", "per_side": true },
    { "id": "shoulder_core", "name": "Schulter-Kern", "category": "prehab", "measure": "check" },
    { "id": "wall_sit", "name": "Wall Sit", "category": "prehab", "measure": "s" },
    { "id": "plyo", "name": "Plyo-Block", "category": "plyo", "measure": "contacts" }
  ],
  "weeks": [
    {
      "label": "W17",
      "start": "2027-01-04",
      "title": "Aufbau, Spiel am Samstag",
      "note": "Freitext der Planung zur Woche",
      "sessions": [
        {
          "id": "w17-a",
          "unit": "A",
          "title": "A · Beine schwer + Zug",
          "planned_date": null,
          "suggested_day": "Mo",
          "priority": 1,
          "duration_min": 55,
          "note": null,
          "items": [
            {
              "id": "w17-a-1",
              "exercise": "shoulder_core",
              "core": true,
              "sets": 1,
              "note": "kurze Version"
            },
            {
              "id": "w17-a-2",
              "exercise": "trap_bar",
              "role": "top",
              "core": true,
              "sets": 2,
              "reps": { "min": 3, "max": 5 },
              "target": 100,
              "rir": { "min": 1, "max": 2 },
              "rest_s": 180,
              "progression": { "reps_top": 5, "rir_min": 1, "step_kg": 2.5 },
              "requires": [{ "metric": "back_morning", "max": 2 }],
              "alternative": "Rücken > 2: Split Squat statt Trap Bar"
            },
            {
              "id": "w17-a-3",
              "exercise": "trap_bar",
              "role": "backoff",
              "core": true,
              "sets": 1,
              "reps": { "min": 5, "max": 5 },
              "target": 90,
              "rir": { "min": 2, "max": 3 },
              "rest_s": 180
            },
            {
              "id": "w17-a-4",
              "exercise": "pullup",
              "core": true,
              "sets": 3,
              "reps": { "min": 4, "max": 6 },
              "target": 90,
              "rir": { "min": 2, "max": 3 },
              "superset": "a"
            },
            {
              "id": "w17-a-5",
              "exercise": "split_squat",
              "core": true,
              "sets": 2,
              "reps": { "min": 6, "max": 10 },
              "target": 40,
              "rir": { "min": 2, "max": 2 },
              "tempo": "3-1-1",
              "superset": "a"
            },
            {
              "id": "w17-a-6",
              "exercise": "wall_sit",
              "sets": 4,
              "target": 45,
              "status": "dropped",
              "note": "entfällt diese Woche"
            }
          ]
        },
        {
          "id": "w17-spiel",
          "unit": "Spiel",
          "title": "Spiel",
          "planned_date": "2027-01-09",
          "items": []
        }
      ]
    }
  ]
}
```

### Felder

**Einheit (`sessions[]`)**

| Feld | Pflicht | Bedeutung |
|---|---|---|
| `id` | ja | eindeutig innerhalb der Datei |
| `unit` | ja | Einheit laut Plan, einer von A, B, C, C-Light, D, Handball, Spiel, Sonstiges. Wird beim RPE vorausgewählt und landet wie bisher im Export. |
| `title` | ja | Anzeige, z. B. „L1 · Beine schwer“ |
| `planned_date` | nein | fester Tag. `null` = frei innerhalb der Woche, die Einheit hängt am Spiel, nicht am Wochentag |
| `suggested_day` | nein | Vorschlag (Mo–So), nur Anzeige |
| `priority` | nein | 1 = am wichtigsten; zeigt, was bei Zeitmangel zuerst wegfällt |
| `duration_min`, `note` | nein | Anzeige |
| `items` | ja | Übungen in Reihenfolge; leer bei Handball und Spiel |

**Übung in der Einheit (`items[]`)**

| Feld | Pflicht | Bedeutung |
|---|---|---|
| `id` | ja | eindeutig innerhalb der Datei, landet im Log |
| `exercise` | ja | ID aus `exercises` |
| `role` | nein | `top`, `backoff`, `volume`, `warmup` |
| `core` | nein | Pflicht-Kern (zuerst machen) |
| `sets` | nein | Anzahl Sätze |
| `reps` | nein | Spanne `{min, max}`; bei `per_side` je Seite |
| `target` | nein | Sollwert in der Einheit der Übung (`measure`) |
| `rir` | nein | Spanne `{min, max}` |
| `tempo`, `rest_s` | nein | Anzeige |
| `superset` | nein | gleiche Kennung = im Wechsel ausführen |
| `progression` | nein | `reps_top`, `rir_min`, `step_kg`: Regel für den Vorschlag „nächstes Mal“ (obere Wdh beim Ziel-RIR → +`step_kg`) |
| `requires` | nein | Bedingungen, unter denen die Übung wie geplant gilt (siehe unten) |
| `alternative` | nein | Text, was sonst zu tun ist |
| `status` | nein | `planned` (Standard) oder `dropped` (wird durchgestrichen mit `note` angezeigt) |
| `note` | nein | Freitext |

**Übungskatalog (`exercises[]`)**

| Feld | Bedeutung |
|---|---|
| `id` | stabil, Kleinbuchstaben und `_` |
| `name` | Anzeige |
| `category` | `push`, `pull`, `leg`, `plyo`, `prehab`, `core`, `iso` (für Zug:Druck und Auswertungen) |
| `measure` | `kg` (Gesamtgewicht), `reps` (Körpergewicht, nur Wiederholungen), `band`, `s` (Sekunden je Satz), `m` (Meter je Satz), `contacts`, `check` (nur erledigt ja/nein) |
| `per_side` | Wdh/Zeit je Seite |

**Bedingungen (`requires` an Übungen, `when` an Regeln)**

Eine Liste von `{ "metric": …, "min": …, "max": … }`; alle Einträge müssen erfüllt sein.

- `requires` an einer Übung: Nur wenn alle Bedingungen erfüllt sind, gilt die Übung wie geplant. Sonst zeigt die App einen **Hinweis** mit `alternative`.
- `when` an einer Regel: Sind alle Bedingungen erfüllt, zeigt die App den Regeltext als Hinweis.

Die App wertet beides mit den Werten des Morgen-Checks aus und entscheidet nichts. Fehlt ein Wert (Morgen-Check noch offen), zeigt sie die Bedingung als offen an.

| `metric` | Quelle |
|---|---|
| `knee_morning` | höherer Wert von Knie links/rechts morgens (0–10) |
| `shoulder_morning` | höherer Wert von Schulter links/rechts morgens |
| `elbow_morning`, `back_morning` | Ellenbogen, Rücken morgens |
| `soreness` | Muskelkater 1–7 |
| `knee_light` | Knie-Ampel, von der App berechnet: 0 = Grün, 1 = Gelb, 2 = Rot. `{ "metric": "knee_light", "max": 0 }` heißt „nur bei Grün“. |
| `shoulder_light` | Schulter-Ampel, von der App berechnet, gleiche Werte. `{ "metric": "shoulder_light", "min": 1 }` an einer Regel heißt „Hinweis bei Gelb oder Rot“. |

**Knie-Ampel (`knee_light`)**, berechnet aus Morgen-Check und Einheiten:

- **Rot**, wenn Knie morgens > 5 oder an 3 Morgen in Folge ≥ 4 (Näherung für „Schmerz länger als 48 h“).
- **Gelb**, wenn Knie morgens 4–5, oder Knieschmerz in einer Einheit am Vortag ≥ 4, oder der Morgenwert 2 Tage in Folge gestiegen ist und mindestens 3 erreicht.
- **Grün** sonst. Fehlt der heutige Morgenwert, bleibt die Ampel offen.

Knie morgens ist jeweils der höhere Wert von links und rechts.

**Schulter-Ampel (`shoulder_light`)**, berechnet aus Morgen-Check, Einheiten und Wurfvolumen:

- **Rot**, wenn Schulter morgens > 5 oder an 3 Morgen in Folge ≥ 4.
- **Gelb**, wenn Schulter morgens 3–5 (ab 3 greifen die Schulter-Regeln des Plans), oder Schulterschmerz in einer Einheit am Vortag ≥ 4, oder Wurfvolumen „viel“ am Vortag und Schulter morgens ≥ 2.
- **Grün** sonst. Fehlt der heutige Morgenwert, bleibt die Ampel offen.

Schulter morgens und in der Einheit ist jeweils der höhere Wert von links und rechts.

Unbekannte Metriken ignoriert die App; dann bleibt nur der Text.

## `training_log.csv`

Eine Zeile pro Übung und Einheit, wie bisher im Wochenblatt: ein Gewicht, Wiederholungen je Satz, RIR des letzten Satzes.

```
datum,einheit,session_id,item_id,uebung_id,uebung,rolle,kategorie,mass,soll_saetze,soll_wdh,soll_rir,soll_wert,ist_wert,wdh,rir_letzter_satz,saetze,status,notiz,e1rm_kg,quelle,erfasst_am,schema_version
2027-01-04,A,w17-a,w17-a-2,trap_bar,Trap Bar Deadlift,top,leg,kg,2,3-5,1-2,100,100,5|5,1,2,wie_geplant,,120,app,2027-01-04T18:42:00+01:00,1
2027-01-04,A,w17-a,w17-a-4,pullup,Klimmzug (Gesamtlast),,pull,kg,3,4-6,2-3,90,92.5,6|6|5,2,3,angepasst,,113.8,app,2027-01-04T18:55:00+01:00,1
2027-01-04,A,w17-a,w17-a-1,shoulder_core,Schulter-Kern,,prehab,check,1,,,,,,,1,wie_geplant,,,app,2027-01-04T18:20:00+01:00,1
2027-01-04,A,w17-a,w17-a-6,wall_sit,Wall Sit,,prehab,s,4,,,45,,,,0,entfallen,laut Plan,,app,2027-01-04T18:58:00+01:00,1
```

- UTF-8, Komma als Trenner, Dezimalpunkt, Datum `JJJJ-MM-TT`. Leer = nicht erfasst, nie 0.
- `wdh`: Wiederholungen je Satz mit `|` getrennt; bei `s`/`m` die Sekunden bzw. Meter je Satz.
- `ist_wert`: in der Einheit aus `mass`; bei `contacts` die Anzahl Kontakte, bei `reps` und `check` leer.
- `status`: `wie_geplant`, `angepasst`, `entfallen`.
- `e1rm_kg` nur bei `mass = kg` mit Wdh und RIR: `ist_wert × (1 + (Wdh letzter Satz + RIR) / 30)`, gerundet auf 0,1. Nur zur Orientierung.
- Die Soll-Spalten sind eine Kopie aus dem Plan zum Zeitpunkt des Eintrags. Die Datei bleibt damit ohne `plan.json` lesbar.
- `quelle`: `app` oder `import` (einmalig übernommene Altdaten).
- Spalten kommen nur hinten dazu; `schema_version` steigt bei Bedeutungsänderung.
- `datum` ist der Tag, an dem die Übung tatsächlich gemacht wurde. Verschobene oder auf mehrere Tage aufgeteilte Einheiten erkennt die Planung an `session_id` mit verschiedenen Daten.
- `status` setzt die App selbst: `wie_geplant`, wenn Gewicht, Satzzahl, Wiederholungen und RIR im Rahmen des Plans liegen, sonst `angepasst`. `entfallen` wählt der Nutzer.
- Die App schreibt die Datei nach jedem abgehakten Satz neu (im Hintergrund, schnelle Folgen zusammengefasst), sortiert nach Datum und Eintragszeit. Sie überschreibt die Datei **nie mit weniger Zeilen**, als darin stehen (Ausnahme: ein Eintrag, den der Nutzer gerade gelöscht hat). Beim Verknüpfen übernimmt sie Zeilen aus der Datei, die im Speicher fehlen (gleicher Tag und `item_id`), etwa nach einer Neuinstallation.

## Entscheidungen

- Die App berechnet Knie- und Schulter-Ampel selbst (siehe oben). Die Grenzwerte der Schulter-Ampel sind ein erster Entwurf und werden mit den Physio-Vorgaben abgeglichen.
- Nach dem Eintragen einer Übung zeigt die App den Vorschlag für das nächste Mal nach `progression`: Alle Sätze an der oberen Wiederholungsgrenze und RIR mindestens `rir_min` → +`step_kg`, sonst gleiches Gewicht. Die Ziele der nächsten Woche setzt weiter die Planung.
- Frei zusammengesetzte Einheiten (z. B. in Pausenwochen) bekommen die nächstliegende Einheit aus der festen Liste; die eigentliche Bezeichnung steht in `title` und im Trainingslog (`session_id`).

## Offene Punkte

- Gewicht je Satz (statt einem Gewicht pro Übung) erst bei Bedarf in einer späteren Version.
