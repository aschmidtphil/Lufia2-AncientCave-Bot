# v1.7.9: Truhenroute stabilisieren und Bewegungsschleifen auflösen

Stand: **11.11.2026**. Startdatei bleibt
`Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua`.
Das neue Hilfsmodul `lufia_navigation_guard.lua` wird automatisch geladen.
Nur die Startdatei in BizHawk starten; Änderungen werden beim Skriptneustart geladen.

## Beobachteter Lauf und Ursache

Die laufende Aufnahme `run_20261111_094237` mit Monitortrace zeigt auf der vierten
beobachteten Etage ein wiederholtes Pendeln zwischen `(27,28)`, `(28,28)` und `(29,28)`.
Das eigentliche Ziel bleibt **Truhe 2 bei `(19,44)`**, Inhalt Power potion [EN].
Ein Feldgegner bewegt sich zyklisch um `(31,33)` bis `(32,34)`. Dadurch wechselt die
risikogewichtete Truhenroute bei jeder Neuberechnung zwischen einem linken und einem
rechten Weg. Das Ziel selbst bleibt gleich. Es liegt kein nachgewiesener Wandfehler vor.

Die Konsole nannte dabei immer die Treppe `(14,51)` als Ziel, obwohl tatsächlich die
Truhenroute ausgeführt wurde. Die `Routenwahl`-Meldungen betreffen die vorher berechnete
Treppenroute; der Monitortrace zeigt anschließend die übersteuernde Truhenplanung.
Die Bewegungsanzeige nennt jetzt ausdrücklich **Truhe #i(x,y)** oder **Treppe(x,y)**.

## Begrenzte Erholung

Der neue Beobachter merkt sich bestätigte Positionswechsel. Wiederholt sich eine
Bewegungsfolge der Länge 2 bis 6 dreimal, hält er einen Abschnitt der gewählten Route
für höchstens **acht Bewegungen** fest. Damit wird nicht nach jedem einzelnen Schritt
wieder zwischen konkurrierenden Wegen gewechselt.

Jeder gespeicherte Schritt wird vor der Ausführung erneut geprüft: aktueller Feldzustand,
gerichtete Kollision, bekannte Wegsperren und aktuelle Gegnerpositionen. Ein besetztes
Gegnerfeld wird durch die Erholung nicht erzwungen. Für eine Truhe müssen außerdem die
frischen normalen Loot-Grenzen weiter erfüllt sein. Bei Gefahr oder einem ungültigen
Ziel wird der gespeicherte Abschnitt verworfen und normal neu geplant.

Etagen-/Öffnungsbitwechsel, ein Kampf oder eine manuelle Übernahme verwerfen den alten
Kontext. Auch ein unerwarteter Positionssprung verwirft gespeicherte Bewegungen.
Pro Kontext gibt es höchstens drei Erholungsversuche ohne weiteren räumlichen Fortschritt;
danach folgt ein kontrollierter Stopp. Wiederholtes Pendeln wird nicht als Fortschritt
gezählt. Es werden keine begehbaren Felder allein wegen einer Schleife zu Wänden erklärt.

## Offline-Prüfung

**157 Tests bestehen.** Die sieben neuen Navigationstests prüfen periodische Bewegungen,
unauffällige Wege, Stillstand, aktuelle Gefahren, ungültige Ziele, Kontextwechsel,
manuelle Verschiebung und ein begrenztes Ende bei erfolgloser Erholung.

Die tatsächliche Karte der vierten Etage und ihre protokollierten Gegnerpositionen
reproduzieren die Links-/Rechts-Wechsel mit der vorhandenen Loot-Policy. In der erweiterten
Wiedergabe verlässt der Schleifenschutz den Korridor und erreicht ein Interaktionsfeld
an der richtigen Truhe. Für diese Wiedergabe wird die aufgezeichnete vierteilige
Gegnerbewegung weiter wiederholt; sie ist keine vollständige Emulation der Gegner-KI.
Die tatsächliche Erholung in einem neuen BizHawk-Lauf bleibt zu prüfen.

## Neuer praktischer Befund zu Loot und Ausrüstung

Der bereits abgeschlossene Teil derselben Aufnahme belegt:

| Beobachtete Etage | Anfangs sichtbare Truhen | Empfangsbestätigte Öffnungen |
|---|---:|---:|
| 1 | 5 | 5 |
| 2 | 1 | 1 |
| 3 | 4 | 4 |

Damit sind auf diesen drei Etagen **zehn von zehn** sichtbar gewesenen Truhen bestätigt
gesammelt. Dies ist ein einzelner Laufabschnitt, keine allgemeine Abdeckungsquote.
Vier Ausrüstungsdurchgänge endeten mit bestätigter Rückkehr: einmal ohne Slotänderung,
dreimal mit jeweils einem Slotwechsel. Die Optimal-Korrekturen sind damit praktisch
ausgeführt worden; daraus folgt keine Garantie für alle Menüzustände oder Ausrüstungstypen.
Der weitere Lauf wurde während der beobachteten Schleife manuell unterstützt und ist
deshalb nicht als durchgehend autonomer Gesamtlauf zu werten.

Ein vollständiges Bundle unmittelbar vor diesem Navigationsfix und ein eingefrorener
Ereignispräfix bis vor Beginn der fünften beobachteten Etage sind privat gehasht gesichert.
ROM, Savestates und Rohaufnahmen bleiben lokal.
