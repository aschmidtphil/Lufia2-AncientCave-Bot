# Monitor-Dashboard und Analyse der Kampftode

Stand: **14.11.2026**. Geändert: `lufia_live_monitor.lua` (Dashboard), Startdatei (Ereignisliste,
Laufzähler, deutsche Itemnamen), `lufia_item_data.lua` (`parse_names`),
`Python Skripte/analyze_survival_run.py` (verträgt `;ip=` im Protokoll).
Vorher-Bundle: `local_audit/reference_before_dashboard_20261114/`. **238 Offline-Tests.**

## Dashboard

- Zeichenfläche statt Textfeldern, im Feld alle 30 Frames aktualisiert, im Kampf alle 20
  (vorher alle 15 Frames).
- **Aufbau:**
  - Kopfzeile: absolute Etage groß, Status (FELD/KAMPF/MENÜ/PAUSE) als Wort und Farbe.
  - Laufzeile: Laufzeit, Kämpfe, geöffnete Truhen im Lauf, Level-Schnitt.
  - Vier Partykarten: KP-Balken mit Wort (gut/mittel/kritisch/K.O.), MP-Balken,
    Zorn-Anzeige (`+0xBC`, VOLL bei 255), Waffe.
  - „Diese Etage“: Ziel, Heilfeld, Gegnergruppen, Truhen mit Wert. Das Ziel ist mit `>`
    markiert, offene Truhen sind ausgegraut.
  - „Vorräte“: KP-Heilung, Wiederbelebung, MP, Stat-Items, Flucht, Heilzauber. Fehlen
    KP- oder Wiederbelebungsitems, erscheint ein gelber Warnhinweis.
  - „Letzte Ereignisse“: sechs Ereignisse in Klartext; Fehler und Stopps rot und fett.
- **Barrierearm:** hoher Kontrast, Schrift mindestens 9–10 pt Segoe UI. Farbe trägt nie
  allein Bedeutung; Umlaute werden als ae/oe/ue gezeichnet.
- **Namen:** Deutsche Itemnamen kommen aus der ROM (`0xF5ED5`, Gegenprobe Kraftwasser/Heiltrank).
- **Rückfall:** Fehlt die Zeichen-API oder tritt ein Zeichenfehler auf, gilt die klassische
  Textansicht bzw. die Anzeige wird abgeschaltet; der Bot läuft weiter. `classic_ui=true`
  erzwingt die alte Ansicht.
- Unverändert bleibt der Trace.
- **Nachbesserung nach Nutzer-Screenshot (14.11.):**
  - Text wird mit transparentem Hintergrund gezeichnet (`forms.createcolor(0,0,0,0)` plus
    `setDefaultTextBackground`). Vorher malte BizHawk graue Kästen hinter jeden Text, das sah
    aus wie markiert.
  - Nur noch zwei Knöpfe: **„Bot Pause / Weiter“** und **„Kampf-Snapshot“** (WRAM-Abbild plus
    Notiz im Protokoll, keine Spieleingabe). Die sechs alten Markierungsknöpfe sind entfernt.
  - Das Fenster ist jetzt 1080×800 groß.
  - Alle 238 Offline-Tests bestehen. Im deutschen Emulator muss die Darstellung noch per
    Screenshot bestätigt werden.

## Benötigte Kampf-Snapshots [offen, Nutzer]

Für einen geprüften Kampfcontroller (keine geratenen Cursor) braucht es je einen Kampf-Snapshot
mit Tastennotiz zu folgenden Zuständen:

- Befehlsmenü (jede Position)
- Zauberliste und Zielwahl (Verbündeter, alle)
- Zorn-Liste bei voller Anzeige
- Itemliste und Zielwahl
- Fluchtbefehl
- Wechsel zur nächsten Figur

## Kampftode [DE]

| Lauf | Etage | Lv | KP vor dem letzten Kampf | Heilitems | Gegner |
|---|---:|---:|---|---|---|
| 174642 | 30 | 15 | 21/135, 67/247, 75/215, 78/147 | 0 | 3× Gigatruhe (365 KP) |
| 093507 | 21 | 11 | 72/108, 117/195, 125/166, 95/128 | 0 | 4× Nervendolch (108 KP) |
| 220200 | 21 | – | – | – | Erdviper + 2× Wirbler |

Muster: Die Party geht ohne Heilitems und mit niedrigen KP in Kämpfe, liegt im Level
zurück, setzt keine Zorn-Attacken ein (Anzeige oft voll) und verbraucht keine MP
(Maxim 20, Artea 28 in jedem Lauf). Daraus folgen vier Hebel, nach Wirkung geordnet:

1. **Kampfcontroller:** IP bei voller Anzeige, Heilung und Zauber im Kampf, Fluchtentscheidung.
2. **Kampf vermeiden bei schlechtem Zustand:** gefährliche Wege meiden, wenn KP niedrig und
   keine Heilitems vorhanden sind; sonst früher heilen.
3. **Mehr Erfahrung früh:** schwache Gegner auf frühen Etagen bekämpfen, statt sie zu umgehen.
4. **Mehr Heilitems sammeln:** Wert von Heilitems steigt, wenn der Vorrat leer ist.
