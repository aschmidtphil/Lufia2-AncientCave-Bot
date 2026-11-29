# Kampfergebnis und Live-Diagnose – Recherche und Umsetzung, 08.11.2026

## Ergebnis

Eine Live-Anzeige der entscheidungsrelevanten Daten ist möglich. Eine erste beobachtende Implementierung liegt vor. KP, Inventar und Truhentabelle bauen auf den vorhandenen deutschen Messungen auf. Neue Decoder für Partyzuordnung, MP, Level, Zauber, Ausrüstung und Kampfphasen stammen aus einer gezielten Quellcode-Recherche; ihre Grenzen sind unten aufgeführt.

Der wichtigste Recherchefund: **Kampf aktiv, alle Gegner kampfunfähig, Sieg und Ergebnisfenster sind verschiedene Zustände.** Der vorhandene Kampfmarker allein reicht nicht. Für das EP-/Level-up-Fenster gibt es im US-Decomp ein eigenes Anzeigebit und konkrete Fensterparameter. Die neue Fassung zeigt diese Kombination zunächst als Kandidaten an. Sie benutzt diese Kandidaten noch nicht, um die Kampfsteuerung automatisch umzuschalten.

## Start in BizHawk

Alle neuen Lua-Dateien liegen nebeneinander in `Lua Skripte/`. Die bisherigen Bot-Fassungen bleiben unverändert.

**Bot mit Diagnosefenster:** In der Lua Console ausschließlich `lufia_treppen_sprinter_v1_7_3_monitor.lua` als steuerndes Skript laden. Es lädt die beiden Monitormodule selbst. Keine zusätzlichen Messlabor-/Frame-Loops daneben starten. Aus einer geladenen Höhlenetage beginnen; zuerst einen vorhandenen privaten Testzustand verwenden.

**Manuell spielen und Zustände messen:** Stattdessen ausschließlich `lufia_live_monitor_manuell.lua` laden. Dieses Skript sendet keine Tasten; es besitzt für den manuellen Betrieb einen eigenen Frame-Loop. Im manuellen Modus gibt es keine Bot-Route und folglich keine berechneten Truhenumwege. Der Wegvergleich wird bewusst nur im integrierten Botmodus mit dessen tatsächlichen Kollisionsregeln angeboten.

`lufia_live_monitor.lua` und `lufia_monitor_core.lua` sind Module und werden nicht einzeln als Skripte gestartet. Sie besitzen keinen Frame-Loop und senden keine Controllerbefehle.

Korrektur nach dem ersten BizHawk-Test: Die Lua Console lädt Einstiegsdateien als Textblock namens `main`. `debug.getinfo()` liefert dort keinen Dateipfad. Die Launcher verwenden in diesem Fall `./`, weil BizHawk das Arbeitsverzeichnis auf den Skriptordner setzt. Der zuvor ausgegebene Fehler „Bitte Lua-Datei mit vollstaendigem Pfad laden“ war eine falsche Voraussetzung unserer Pfaderkennung. Beide Einstiege sind korrigiert und der `main`-Start wird jetzt ausdrücklich offline nachgestellt. Quellen: [Laden als main](https://github.com/TASEmulators/BizHawk/blob/2.11.1/src/BizHawk.Client.Common/lua/LuaLibraries.cs), [Arbeitsverzeichnis der Lua-Sandbox](https://github.com/TASEmulators/BizHawk/blob/2.11.1/src/BizHawk.Client.Common/lua/LuaSandbox.cs).

Ausgaben landen relativ zum Skript unter `Lufia_RAM_Lab/`. In der neuen Botfassung wurde auch der bisherige Recorderpfad dorthin umgestellt. Der vorhandene Ordner muss existieren. Pfade mit deutschen Umlauten werden zunächst unverändert und bei Bedarf mit einem Dateinamen-Fallback für deutsches Windows/CP1252 versucht; beliebige Unicode-Dateinamen und andere Windows-Codepages sind damit nicht allgemein zugesichert.

## Was das Fenster zeigt

| Bereich | Implementiert | Aussagegrenze |
|---|---|---|
| Party | KP mit Balken, MP, Level, Statusrohwert, sechs Ausrüstungsslots | KP für das Referenzteam nachgemessen; weitere Felder noch Kandidaten. |
| Versorgung | Kraftwasser und bekannte HP-/MP-/Wiederbelebungs-/Statusitems mit Mengen, gelesene Heilzauber pro Charakter | ID-Zuordnungen außer den bisherigen Messobjekten überwiegend US-Quelle. MP-Kosten und verfügbare Zauberanwendungen noch nicht berechnet. |
| Entscheidung | Tatsächlich gewählte Botrichtung, Pfadlänge, Score, Risikostufe und unbekannte Türwerte | Das ist die echte bisherige Routenwahl. Heilung und Loot sind weiterhin Diagnoseangebote. |
| Kampf | Aktiver Kampf, kampffähige Gegnerdatensätze, Ergebnis-/EP-Kandidat, Rohflags und EP-Rohwert | Für deutsche Kämpfe noch zu bestätigen. Keine eigenständige Unterscheidung des exakten Level-up-Textes. |
| Truhen | Name/ID, Blau-/Zauberkennzeichen, Position und Öffnungsstatus | Öffnungsmaske wird verwendet, nicht allein die Kachel. |
| Truhenwege | Weg zum benachbarten Interaktionsfeld, zusätzlicher Weg inklusive Fortsetzung zur Treppe, Gegner-/Nachbarschaftsfelder | Modellwerte nach gerichteter Bot-Kollision; kein Öffnungstiming, keine Schadens- oder Erfolgswahrscheinlichkeit. |
| Etage | RAM-Rohwert und vorläufige Ableitung der aktuellen Etage | Der US-Zähler enthält nach Generierung bereits die Folgeetage; siehe unten. Die Bot-Zielzählung wurde nicht darauf umgestellt. |
| Stärke | Konkreter Versorgungshinweis und Einzelwerte | Noch keine kalibrierte Aussage „stark/schwach für diese Etage“. |
| Heilfeld | Unbekannt bzw. ausdrücklich vom Nutzer markierte Position | Keine automatische Erkennung des versteckten Heilfelds. |

Beispiele für Namen sind Blitzschild und Ohrschmuck aus den bisherigen Messungen sowie Valor, Thunder und Frypan aus dem recherchierten ID-Katalog. Nicht belegte deutsche Übersetzungen werden nicht als gesicherte Namen ausgegeben. Die angezeigte Bratpfannen-Zuordnung trägt deshalb ein Sternchen; die belegte externe Bezeichnung lautet Frypan. Unbekannte Namen behalten ihre Item-/Zauber-ID.

Der Monitor kann zusätzlich die lokal recherchierte Datei `Projektübergabe/local_audit/research/Items.py` als **Text** einlesen und daraus ID-/Namenspaare gewinnen. Der Python-Code wird dabei nicht ausgeführt. Ohne diese optionale Datei funktioniert der kleine eingebaute Katalog weiter. Vorhandene deutsche Zuordnungen werden nicht überschrieben. Der große Fremdkatalog wurde nicht in die eigene Software kopiert oder für Git freigegeben. Quelle der Fakten: [Archipelago-Itemtabelle](https://github.com/ArchipelagoMW/Archipelago/blob/main/worlds/lufia2ac/Items.py); lokaler Dateihash wird im Recherchemanifest festgehalten.

## Kampfabschluss: konkrete Recherchebefunde

Untersuchte Decomp-Revision: `6fc15bb88d473c23de106d3d96047186c278af05`. Das Projekt rekonstruiert die **US-Fassung**. Die folgenden Adressen sind neue Quellenbefunde, keine bereits bestätigte deutsche Kampfmessung. Bank 7F wird in BizHawks WRAM-Domain als Offset `0x10000 + Adresse` gelesen.

| Merkmal | Adresse / Struktur | Interpretation im Quellenkontext |
|---|---|---|
| Kampfkontext | `7E:0A13 == FF` | Bereits praktisch verwendeter Marker; alleine kein Ergebnisnachweis. |
| Gegnerdatensatz-Zeiger | `7E:0A6E + 2*i`, sechs u16-Zeiger | Eigenständige Kampfeinheiten, nicht die beweglichen Feld-Actor-Slots. |
| Kampfunfähig | Gegnerdatensatz `+0x0F`, Bit `0x04` | Wird von der spielinternen Ergebnisprüfung verwendet; nicht einfach „HP = 0“. |
| Kampfschleife beendet | `7E:11E7`, Bit `0x80` | Getrennt von aktiver Kampf-/Ergebnisdarstellung. |
| Kampfergebnis | `7F:F8A2` | Im Quellenkontext 0=Sieg, 1=Niederlage, 2=erfolgreiche Flucht. Außerhalb eines aktuellen Kampfs können alte Werte stehen. |
| Ergebnisanzeige | `7E:0562`, Bit `0x80` | Wird beim Beginn der Belohnungsroutine gesetzt und an deren Ende gelöscht. |
| Ergebnisfenster | `7E:15F3..15F6` | x=3, y=2, Breite=26, Höhe=6 bei Einrichtung dieses Fensters. |
| EP-Belohnung | `7E:1605..1607`, u24le | Belohnungswert im Kampf; allein kein sichtbarer EP-Screen-Nachweis. |
| Gegnerzähler | `7E:15FE` | Zusätzlicher Rohwert. Die Erkennung verlässt sich nicht isoliert darauf. |

Die Ergebnisprüfung läuft über die sechs Nichtnull-Gegnerzeiger und deren Statusbit. Eine leere/ungültige Tabelle wird von unserem Decoder ausdrücklich nicht als Sieg gewertet. [Quellroutine zur Ergebnisprüfung](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/battle/battle_outcome.c).

Die Belohnungsroutine behandelt EP, Levelanstiege, einzelne Statusgewinne und weitere Ergebniszeilen. Das Bit `0562 & 0x80` deckt diese Ergebnisphase ab; es unterscheidet nicht den EP-Text vom gerade sichtbaren Level-up-Text. Der Monitor kombiniert es deshalb mit Kampfkontext, Fenstergeometrie und Ergebniswert. Ein gemessener Levelanstieg wird separat als `level_change_candidate` protokolliert. [Belohnungsroutine](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/battle/battle_results.c), [Fenster und Bestätigung](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/battle/battle_result_window.c).

Die Fluchtroutine schreibt Ergebniswert 2. Ein nach dem Kampf weiter vorhandener Feldgegner ist somit kein Ersatz für die Kampfergebnisprüfung. [Fluchtroutine](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/battle/battle_collective_actions.c).

**Folgerung:** Eine robuste Erkennung ist mit hoher Wahrscheinlichkeit erreichbar. Vor automatischen Eingaben müssen mindestens Sieg ohne Level-up, Sieg mit Level-up, Flucht und Niederlage in der deutschen Fassung aufgezeichnet werden. Auch Start-/Übergangsframes und veraltete Werte sind zu prüfen. Die Labels heißen bis dahin absichtlich „Kandidat“.

## Party und Ressourcen: bisherige Daten erweitert

Im vorhandenen deutschen Snapshot passen die Menüzeiger ab `7E:0A80` exakt zu den bestätigten Charakterdatensätzen. Die sichtbare Reihenfolge ist `[Maxim, Dekar, Selan, Artea]`, IDs `[0,5,1,3]`; die Datenblöcke liegen bei `0BAD`, `0F63`, `0C6B`, `0DE7`. Diese Zuordnung wird nun auf Plausibilität geprüft, statt die vier Charaktere aus einem ungeprüften festen Zeilenraster abzuleiten.

Quellenseitig gelten pro Datensatz: KP `+11`, Max-KP `+25`, MP `+13`, Max-MP `+27`; die 36 Byte große Zauberliste liegt bei `+96` und verwendet `FF` als leer. [Partyzeiger und Ressourcenfelder](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/party/party_records.c). Level liegt bei `+0E`, Ausrüstung umfasst sechs Wörter ab `+66`. [Levelaufstieg](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/party/level_up.c), [Ausrüstungsslots](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/party/party_equipment.c).

Die fünf vorhandenen deutschen Dumps ergeben konsistent MP 20/40, 0/0, 23/47 und 28/68 in sichtbarer Partyreihenfolge; Level 5; leere Ausrüstungsslots und leere Zauberlisten. Das ist eine **Plausibilitäts-/Konsistenzprüfung**, noch kein kontrollierter MP-Verbrauchs-, Ausrüstungswechsel- oder Zauberlernnachweis. Die KP-Heilung und die Inventaränderungen bleiben die bereits bestätigten Messungen.

Für belastbare Stärkeabschätzungen fehlen vor allem kalibrierte Gegner-/Schadensdaten, Ausrüstungseffekte, Magieeinsatz und tatsächliche Kampfergebnisse je Etage. Ein Levelvergleich allein übersieht gerade starke blaue Ausrüstung und Heilressourcen. Der Monitor gibt deshalb zunächst nachvollziehbare Versorgungshinweise und zeigt die Rohgrundlage.

## Etagenzähler: mögliche Fehlerquelle vermieden

`7F:E696` wird im US-Generator nach Erzeugung der Etage erhöht. Unsere fünf vollständigen deutschen Dumps enthalten dort 6; das passt zur jüngeren Aufnahme mit fünf beobachteten Etagen. Ob diese Ableitung für alle Start-, Sonder- und Übergangsfälle der deutschen Fassung gilt, muss noch geprüft werden. Die Anzeige nennt daher sowohl den Rohwert als auch `raw-1` als vorläufige aktuelle Etage. Der bestehende Bot zählt seine Etagen weiterhin ab Skriptstart. [Generator einschließlich abschließender Erhöhung](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/cave/ancient_cave.c).

## Heilfeld unter Gras

Die Quellen enthalten getrennte HP-/MP-Erholungsabläufe und Feldanforderungsbits (`7E:05B7`, Masken `0x02` bzw. `0x04`). Das beschreibt einen laufenden Effekt, liefert noch keine sichere Karte des verborgenen Heilfeldes. Teile des dafür verwendeten Arbeitsspeichers werden im Menü/Kampf wiederverwendet; der Monitor leitet daraus keine Fundstelle ab. [Felderholung](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/field/field_recovery.c).

Noch erforderlich: kontrollierte Messungen auf einer Etage mit tatsächlich vorhandenem Heilfeld, vor Grasschnitt, nach Freilegen und nach Betreten, möglichst bei fehlenden KP/MP. Ein zuverlässiges Positionsmerkmal muss erst daraus hervorgehen. Bis dahin kann „Heilfeld hier (Nutzer)“ die aktuelle Feldposition markieren; die Anzeige bezeichnet diese Herkunft ausdrücklich. Markierungen gelten im Speicher für die beobachtete Etagensignatur und werden nach beobachtetem Savestate-Rücksprung verworfen.

## Aufzeichnung und nächster Test

Das Fenster bietet Markierungen für Kampf, EP-Screen, Level-up, Feld, Flucht und ein manuell bestätigtes Heilfeld. Jeder Klick beobachtet den aktuellen Zustand frisch, schreibt ein `user_mark`-Ereignis und versucht einen eigenen vollständigen WRAM-Snapshot zu sichern. Es wird keine Taste ans Spiel geschickt und keine Pause/Bestätigung automatisch ausgelöst. Falls das Spiel während des Klicks weiterläuft, ist die Markierung entsprechend nur eine Momentaufnahme.

Dateien: `monitor_<Zeit>_<Nummer>_trace.csv` und `..._mark_<Sequenz>_WRAM.bin`. Der Monitor prüft vorhandene Namen und ersetzt sie nicht. Im Kampf wird bei jedem Monitorframe aufgezeichnet, sonst langsamer; nach 120.000 periodischen Zeilen endet die periodische Aufzeichnung, Markierungen bleiben möglich. Framezahlen sind Emulatorframes. Fehlgeschlagene Aufzeichnung wird im Fenster angezeigt.

Der Trace enthält unter anderem Marker, Text-/Kontrollflags, Ergebniswert, Fensterparameter, Gegnerzeiger/-status/-KP, Party-KP/MP/Level/EP, Position und Etagenrohwert. Diese Forschungsdaten bleiben privat und sind von der bestehenden Git-Freigabeliste ausgeschlossen.

Empfohlener nächster manueller Durchlauf:

1. Vor einem bekannten Kampf starten; Partywerte mit dem Spielmenü vergleichen.
2. Während des Kampfes „Kampf“ markieren.
3. Beim sichtbaren Erfahrungspunktescreen „EP-Screen“, bei sichtbarem Level-up „Level-up“ markieren.
4. Nach vollständiger Rückkehr ins Feld „Feld“ markieren.
5. Einen gesonderten Fluchtversuch und später einen privaten Niederlagetestsatz genauso erfassen.

Die Markierungen dürfen zu diesem Zeitpunkt noch keine automatischen Kampfaktionen freischalten. Nach Auswertung mehrerer Kontrollen lassen sich die bestätigten Merkmale in einen eigenen Ergebnisabschluss übernehmen.

Das neue Python-Werkzeug fasst Phasen und Markierungen zusammen:

```powershell
python "Python Skripte/lufia_monitor_auswertung.py" "Lufia_RAM_Lab/monitor_DATUM_NUMMER_trace.csv"
```

Optional `--json-out "Lufia_RAM_Lab/monitor_auswertung.json"` erzeugt eine neue Berichtsdatei; bestehende Dateien werden nicht ersetzt. Das Werkzeug vergleicht Einzelmarkierungen mit Kandidaten und behauptet daraus keine vollständige Erkennungsgenauigkeit.

## Änderungen und Prüfung

Neue Dateien: Monitorkern, Fenster-/Trace-Modul, manueller Launcher, integrierte Botvariante, Python-Auswertung und Offline-Tests. Die neue Botvariante behebt den bekannten anfänglichen `attack_repeat`-Fehler, nutzt relative Ausgabepfade und gibt beim kontrollierten Fehlerabschluss den Controller frei. Navigation und Kampfsequenzen sind von v1.7.3 übernommen; die neuen Kampfphasen steuern sie noch nicht.

Die Fenster-API wurde gegen die [BizHawk-2.11.1-Implementierung](https://github.com/TASEmulators/BizHawk/blob/2.11.1/src/BizHawk.Client.EmuHawk/tools/Lua/Libraries/FormsLuaLibrary.cs) geprüft. Laufzeitprüfungen erfolgen mit Lua 5.4 über eine ausschließlich im ignorierten Analyseordner installierte Lupa-Testlaufzeit. 39 Tests umfassen Decoder, falsche Siegindikatoren, gerichtete Umwege, Treppentrigger, Aufzeichnung, Dateischutz, Umlautpfade, simulierte Fensteraufrufe, Erstetagenkampf und integrierten Botstart/-abschluss sowie den Start als `main` im Skriptordner. Eine simulierte Bewegung ergibt dieselbe Eingabe, Position und Framezahl wie die unveränderte Referenz. Alle fünf privaten Referenzdumps werden zusätzlich geprüft, wenn sie vorhanden sind. Das ersetzt keinen BizHawk-/ROM-Test des Fensters oder eines echten Kampfes.

```powershell
python -B -m unittest discover -s tests -v
```

Ohne Lua-Testlaufzeit werden die Lua-Tests übersprungen. Die Python-Auswertung benötigt nur die Standardbibliothek. Die eigentlichen Monitorskripte benötigen Lupa nicht; sie laufen in BizHawk.
