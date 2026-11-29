# Ziel Etage 99: Versorgung, Core-Erkennung und Itemwerte

**Aktueller Nachtrag:** Die neue Testfassung ergänzt Feldzauber, dauerhafte
Heilzauber-Truhenprioritäten und früher endende Kampfpausen. Die folgenden Aussagen
über fehlende Zauber beschreiben den vorherigen Stand.
[Aktueller Zaubercontroller und Abnahmegrenzen](HEILZAUBER_TEMPO_2026-11-11.md).

Stand: **11.11.2026**. Ziel ist zunächst das Erreichen der Boss-Etage 99.
Ein automatisierter Boss-Sieg ist eine eigene spätere Aufgabe. Geschwindigkeit wird
nach der funktionalen Verbesserung gemessen und optimiert. Startdatei bleibt
`Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua`; sie lädt inzwischen alle neun Hilfsmodule selbst.

## Was der abgeschlossene neue Lauf belegt

Aufnahme `run_20261111_094237`: **16 beobachtete Etagen, 27 begonnene Kämpfe,
26 Empfangsbestätigungen für Truhen, 13 Kraftwasser-Anwendungen und 13 abgeschlossene
Ausrüstungsdurchgänge**. Der Lauf wurde bei der Pendelschleife manuell unterstützt;
er ist kein durchgehend autonomer Etage-16-Nachweis.

Der letzte Kampf begann bei `(24,33)` beim Schritt nach `(24,34)` gegen **zwei
Skelettor, Art-ID 113**, auf der 16. beobachteten Etage. Unmittelbar vorher:

| Figur | Level | KP |
|---|---:|---:|
| Maxim | 11 | 0 / 106 |
| Dekar | 14 | 0 / 234 |
| Selan | 14 | 4 / 83 |
| Artea | 14 | 3 / 143 |

Kraftwasser war bereits leer. Maxim wurde schon nach dem 22. Kampf als ausgefallen
beobachtet, Dekar vor dem letzten Kampf. Ein bloßer Ausbau der A-Angriffe löst dieses
Versorgungsproblem nicht. Die private [Karte der Todesstelle](../local_audit/research/strategy99_20261111/todesstelle_etage16.png)
zeigt den letzten Weg und die Begegnungskante. Das reproduzierbare Werkzeug
`Python Skripte/analyze_survival_run.py` schreibt Karte und Audit ausschließlich lokal.

**Lavaklotz ist jetzt im deutschen Trace gemessen:** In Kampf 21, 22 und 25 steht
Art-ID **167**, Name **Lavaklotz**, Max-KP **10**. In Kampf 21 steigt Maxims EXP von
2416 auf 4638, also um **2222**. Die unabhängig ausgelesene
[US-Gegnertabelle](https://frameadvance.net/claims/lufia-ii-tables/) führt ID 167 als
**Red Core**, ebenfalls mit 10 KP und 2222 EXP. Die zuvor offene Zuordnung ist damit
durch mehrere passende Merkmale gestützt. Deutsche Namen der weiteren Core-IDs
168–170 sind hier noch nicht gemessen.

## Sofort umgesetzte Änderungen und Grenzen

- **Ziel 99:** `TARGET_FLOOR = 99`, `TARGET_FLOOR_IS_ABSOLUTE = true`,
  `LOOT_TARGET_FLOOR = false`. Bei bekannter Startetage wird die relative Stoppgrenze
  daraus berechnet; Start auf Etage 16 bedeutet zum Beispiel 84 beobachtete Etagen
  bis einschließlich Etage 99. Die Header-Deutung ist Rohwert minus eins, weiterhin
  mit Herkunftshinweis; `START_DUNGEON_FLOOR` kann eine bekannte Startetage vorgeben.
  Ohne plausible absolute Etage wird ausdrücklich auf relative Zählung zurückgefallen.
  Das besondere Karten-/Menüverhalten der Boss-Etage selbst ist noch nicht abgenommen.
- **Versorgung vor Navigation:** erst Regain (`0x008`) für ausgefallene Figuren,
  dann Kraftwasser (`0x002`), anschließend Hi-/Ex-Potion (`0x003` / `0x004`) nach
  derselben Heilbedarfsregel. Einmaliger Verbrauch, KP-Anstieg und bei Wiederbelebung
  auch das Ende des Todesstatus werden geprüft. Andere Figuren und Items dürfen nicht
  unbeabsichtigt verändert werden. Die neuen Itempfade sind offline geprüft und
  brauchen den praktischen deutschen Menütest; Kraftwasser bleibt die belegte Basis.
- **Notversorgung aus Truhen:** Ein ausgefallenes Mitglied sperrt eine nahe Regain-Truhe
  nicht mehr pauschal. Bei niedrigem KP-Stand sind nahe HP-Itemtruhen weiterhin möglich.
  Dafür höchstens 40 zusätzliche Schritte, kein direktes Gegnerfeld, höchstens vier
  Nahfelder und ein benachbarter Gegner. Normale Loot-Umwege werden dadurch nicht
  pauschal für eine angeschlagene Party freigegeben. Im letzten Lauf wurde auf Etage 13
  ein Regain bei `(24,53)` mit vier Kacheln Mindestabstand passiert, ohne bestätigte Öffnung.
- **Feldgegner-Vorschau:** Das aus US-Quellen abgeleitete Format wird beobachtend gelesen.
  Art-IDs und Core-Kandidaten können im Feld erscheinen. **Die Zuordnung ist ausdrücklich
  ungeprüft und löst keine automatische Jagd aus.** Etagen-Recorder und Trace sichern
  jetzt die nötigen Kandidatendaten für den Abgleich mit echten Kämpfen.

Miracle, MP-Items, Wiederbelebungs-/Heilzauber und ein neuer Kampfcontroller sind **noch
nicht automatisch bedienbar**. Insbesondere kann ein bereits gefundenes Valor den Bot
ohne Zaubercontroller noch nicht retten. Die gewöhnliche Kampfsteuerung bleibt vorerst
bei den vorhandenen A-Zyklen. Die Zieländerung allein ist kein Etage-99-Erfolgsnachweis.

## Klare Item-Grundwerte

Die Werte in `lufia_loot_values.lua` sind **Prioritätspunkte**, keine Schadenswerte,
keine gemessenen Überlebenswahrscheinlichkeiten und keine RL-Rewards.
Zustand, Nutzbarkeit, Weg und Gegnerbelastung müssen getrennt betrachtet werden.
Englische Namen/ID-Kategorien stammen überwiegend aus dem vorhandenen US-/Archipelago-
Katalog; deutsche Wirkungen und Bedienpfade werden je Ressource praktisch geprüft.

| Fund | ID / Kategorie | Grundwert | Aktuelle automatische Anwendung |
|---|---|---:|---|
| Kraftwasser | `002` | 30 | ja, im deutschen Lauf bestätigt |
| Hi-Potion / Ex-Potion [EN] | `003` / `004` | 45 / 65 | neuer, noch praktisch zu prüfender Itempfad |
| Magic jar / Hi-Magic / Ex-Magic [EN] | `005` / `006` / `007` | 25 / 35 / 55 | noch nicht |
| Regain [EN] | `008` | 120 | neue Wiederbelebung, praktisch zu prüfen |
| Miracle [EN] | `009` | 140 | Wirkung/Bedienung noch nicht abgenommen |
| Strong / Stronger / Champion [EN] | Zauber `19` / `1A` / `1B` | 90 / 110 / 125 | noch kein Zaubercontroller |
| Rally / Valor [EN] | Zauber `1D` / `1E` | 160 / 140 | noch kein Zaubercontroller |
| Waffen | `037`–`0A3` | 30 | Optimal nach Fund |
| Rüstung | `0A4`–`0E2` | 35 | Optimal nach Fund |
| Schilde | `0E3`–`10E` | 30 | Optimal nach Fund |
| Kopfbedeckung | `10F`–`142` | 25 | Optimal nach Fund |
| Accessoires | `143`–`168` | 25 | Optimal nach Fund |
| Life / Spell / Power / Speed / Mind potion [EN] | `011`–`015` | 70 / 60 / 75 / 65 / 70 | noch nicht |
| Power gourd / Mind gourd / Magic guard [EN] | `00E`–`010` | 40 / 30 / 40 | noch nicht |
| Smoke ball [EN] | `01F` | 70 | noch nicht |
| Bratpfanne / Frypan [EN] | `037`, explizite Ausnahme | 2 | gewöhnlich ausgelassen |
| Unbekanntes Item / unbekannter Zauber | ohne Katalogwert | 8 / 15 | je nach Controller |
| Blaue Truhe | Flag `4000` | **+120** | priorisiert, Sicherheitsgrenzen bleiben |

Zusätzliche Zustandsboni: HP-Items `002`–`004` erhalten **+60**, wenn ein lebendes
Mitglied unter 60 % KP liegt; Regain/Miracle erhalten **+100** bei ausgefallenem Mitglied.
Kraftwasser erhält weiterhin +20 bei höchstens drei Stück Vorrat. Das macht den
akuten Versorgungsbedarf sichtbar, ohne für jede beliebige Kiste denselben Wert anzunehmen.
Bereits bekannte gewöhnliche Zauber werden bislang ausgelassen; mehrere nutzbare
Heiler als Ausfallreserve sind ein späteres, differenzierteres Ziel.

Die Kategorie-Grundwerte erkennen noch kein tatsächliches Stat-/IP-Upgrade, keine
Charakterverträglichkeit und keine schlechten Duplikate. Dafür braucht die nächste
Stufe Itemwerte, Nutzbarkeit und Ausrüstungszustand je Figur. Eine vollständige
Boss-Checkliste wird nicht aus bloßem Besitz von Rally/Valor abgeleitet.

## Blaue Truhe: Fund noch nicht eindeutig zugeordnet

In den **52 Truheneinträgen der 16 Start-Snapshots** dieses Laufs steht kein gesetztes
`4000`-Blauflag. Der Nutzer erinnert einen spät im Lauf nahe passierten blauen Fund;
die nachgereichten Ausschnitte zeigen Ausrüstungsdurchgänge auf Etage 12 und 6,
aber keinen Truheneintrag oder Itemnamen. Der Fund bleibt offen und wird nicht als
widerlegte Beobachtung behandelt. Die vollständige Konsole bzw. ein markierter
Fundvergleich kann Erkennung, alternative Darstellung und Auswahl unterscheiden.
Normale nahe Truhen wurden nach Maxims Ausfall durch die damalige pauschale
KP-/Todesstatussperre tatsächlich ausgelassen; Regain-Notversorgung ist jetzt ausgenommen.

## Feldgegner und nächste Kampfstrategie

Der [US-Feldgenerator](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/battle/battle_encounter_generation.c)
legt Zehn-Byte-Begegnungsdatensätze ab; der
[Lader](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/battle/battle_encounter_loader.c)
liest sechs Gegner-IDs daraus. Die Vorschau verwendet `7F:F756 + 10*index` und
als Kandidatenindex die Feld-Actor-ID minus `50`. Die Actor-ID selbst ist **keine**
Gegnerart. Höhlen-Selektoren bei `7F:F966` und Kontaktparameter werden zusätzlich
erfasst. Vor aktiver Core-Jagd muss diese Vorhersage wiederholt mit dem tatsächlichen
Kampf und dem deutschen Namen übereinstimmen.

Priorität für die nächsten Schritte:

1. Neue HP-Items und Regain im deutschen Emulator abnehmen; anschließend Miracle,
   Heilzauber, Rally/Valor und MP-Versorgung als geprüfte Controller ergänzen.
2. Feldvorhersage mit Kampfbeginn vergleichen und Core-Gruppen erst danach gezielt
   ansteuern. XP-Nutzen gegen aktuellen Partyzustand und verbleibende Ressourcen abwägen.
3. Kampfmenü und Befehls-/Zielzustände messen. Dann Fokusangriffe, Heilung und
   Wiederbelebung im Kampf, Status-/Resistenzwissen, geeignete Core-Aktionen und
   begründete Flucht. A-Eingabezyklen sind keine gemessenen Runden.
4. Mehrere Runs aus getrennten Startzuständen vergleichen; danach RL auf den geprüften
   strategischen Optionen. Später Laufzeitprofil von Wegsuche, RAM-Lesen, Monitor und
   Dateiausgaben; Caching darf dynamische Gegner und Kartenwechsel nicht übergehen.

Die funktionale Offline-Abnahme umfasst **166 Tests**, darunter Item-ID-Verbrauch,
Wiederbelebung mit Statusprüfung, sichere Versorgungstruhen, absolute Zielkalibrierung,
Kandidatenkennzeichnung und die vorherigen Navigations-/Ausrüstungsregressionen.
