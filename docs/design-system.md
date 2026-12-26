# Designsystem

Verbindlich für alle Ansichten. Umsetzung: `Cockpit/Features/Common/Theme.swift` (Tokens) und `Components.swift` (Bausteine). Views nutzen diese Namen, nie rohe Systemfarben oder eigene Zahlen.

## Farben (hell / dunkel)

| Token | Wert | Verwendung |
|---|---|---|
| `primary` | `#0A5BC4` / `#6CB0FF` | Links, Auswahl, Symbole; identisch mit `AccentColor` |
| `primaryFill` | `#0A5BC4` / `#1F6FDB` | gefüllte Knöpfe und gewählte Optionen, weiße Schrift |
| `text`, `textSecondary` | `#1C1C1E`, `#5B5B63` / `#F5F5F7`, `#A9A9B2` | Text |
| `line`, `control`, `inset`, `track` | neutral | Haarlinie, Bedienfläche, Marke/Umschalter, leerer Balken |
| `StatusTone.good` | Text `#1B7A35` / `#4FD071` | im Rahmen, erledigt |
| `StatusTone.caution` | Text `#8A5A00` / `#F2B84B` | ungünstig, Ampel Gelb |
| `StatusTone.critical` | Text `#B9271F` / `#FF8A80` | nur echte Stopps: Ampel Rot, krank, Fehler |
| `series1`–`series3` | Blau, Schiefer, Graphit | Gym, Handball, Sonstiges |

- Text mindestens 4,5 : 1 auf Karte und Hintergrund, Punkte und Balken mindestens 3 : 1 (WCAG AA). `StatusTone.mark` ist der hellere Ton für Punkte und Balken.
- Farbe ist nie der einzige Hinweis, das Wort steht immer dabei („Leicht darunter“).
- Mengen (Wurfvolumen, Schlafphasen) sind Abstufungen von Blau, nie Statusfarben.
- Keine Verläufe, keine Schatten.

## Schrift

`metric` 28 fett · `cardTitle` 17 halbfett · `bodyText` 15 · `detail` 13. Alle wachsen mit der iOS-Textgröße und haben feste Ziffernbreite. Ausnahmen: Seiten- und Abschnittstitel des Systems, der Schriftzug in der App-Leiste. Zeilen in Listen haben die Systemgröße 17.

## Abstände und Formen

`xs` 4 · `s` 8 · `m` 12 · `l` 16 · `xl` 24 · `xxl` 32. Radien: Karte 16, Bedienelement 12, Marke 8. Karten haben eine Haarlinie.

## Bedienung

- Eine Hauptaktion pro Screen, als `ActionBar` fest am unteren Rand (`.primaryAction`). Alles andere ist `.secondaryAction`, Zeile oder Menü.
- Tippflächen mindestens 44 × 44 pt (`Theme.touch`), Zeilen 52 pt.
- Drei Tabs: Heute, Training, Verlauf. Einstellungen hinter dem Zahnrad auf „Heute“.
- Formulare speichern unten, schließen mit X und fragen vor dem Verwerfen. Löschen fragt immer nach.
- Fehlgeschlagenes Speichern wird gemeldet, das Formular bleibt offen. Erfolg gibt haptisches Feedback.
- Skalen (`ScaleSlider`): antippen oder waagerecht ziehen. Ohne Antwort gibt es keinen Griff und „Offen“ steht daneben.
- Listen und Formulare bekommen `.listDesign()`, Hinweise darunter `SectionNote`.
- Mit großer iOS-Schrift stapeln sich Knöpfe untereinander, nichts wird abgeschnitten. Bei „Bewegung reduzieren“ blendet der Tageswechsel über.
- Leere Ansichten sagen, was fehlt und was zu tun ist (`EmptyStateCard`). Erklärungen stehen hinter dem Info-Symbol.
- `SegmentBar`: voll heißt gut oder fertig. Tagesform: Bereit 4, Normal 3, Eher locker 2, Schonen 1.

## Icon

Die Anzeige aus der App-Leiste, flach: Weiß auf `primaryFill`, dunkel auf `#1C1C1E`. Erzeugt mit `swift scripts/make-icon.swift`.

## Texte

Erst die Sache, dann die Handlung, möglichst ein Satz. „RIR +1, Optionales weglassen.“
