# Vom Treppensprinter zum lernenden Bot – 09.11.2026

> **Historischer Einstieg.** Der spätere v1.7.7-Lauf bestätigte Heilung und Truhenöffnungen; der aktuelle Entwurf für Options, SMDP, Reset, IPC und Evaluation steht in [RL_ARCHITEKTUR.md](RL_ARCHITEKTUR.md). Insbesondere der unten vorgeschlagene Einstieg über einzelne Bewegungsaktionen ist nun nur noch ein optionaler technischer Vergleich, nicht der priorisierte strategische Lernversuch.

## Das Ziel

Ein Modell soll eine Strategie aus vielen Versuchen lernen: Beobachtung aufnehmen, eine Aktion wählen, deren Folgen sehen und anhand des Rewards besser werden. Der bisherige Bot ist hierfür ein nutzbarer Ausgangspunkt, weil er bereits Controlleraktionen, RAM-Beobachtung, Kartenlogik und Aufzeichnungen besitzt. Eine vollständige Trainingsumgebung ist noch nicht vorhanden.

Wir müssen dafür nicht sämtliche taktischen Entscheidungen von Hand festlegen. Dauerhaft nötig sind eine verlässliche Spielanbindung und eine klare Aufgabenbeschreibung. Das Modell kann zunächst Entscheidungen übernehmen und später auch mehr Ausführungsdetails lernen. Ein schrittweiser Übergang hält überprüfbar, ob ein Fehler aus der Umgebung oder aus der gelernten Strategie stammt.

## Zwei mögliche Einstiegsebenen

| Einstieg | Was lernt das Modell? | Vorbereitung / Nachteil |
|---|---|---|
| Bewegungsaktionen | Hoch/rechts/runter/links, B, A oder warten | Früher mit kleinem Aktionsraum startbar; benötigt deutlich mehr Interaktionen, wenn Navigation, Kampf und Menüs gleichzeitig gelernt werden sollen. |
| Ziel-/Ressourcenentscheidungen | Zur Treppe, zu Truhe i, heilen, kämpfen/fliehen | Nutzt vorhandene Navigation; braucht verifizierte Ausführung für jede angebotene Aktion. Noch nicht implementierte Heil-/Lootaktionen dürfen nicht vorgetäuscht werden. |

**Empfohlener Ablauf:** Zuerst eine kurze echte Episode „eine Etage verlassen“ mit wenigen Bewegungsaktionen, möglichst ohne schwierige Kämpfe. Damit Reset, Beobachtung, Aktionen und Reward praktisch prüfen. Danach eine lernende Strategie über vorhandenen Fähigkeiten aufbauen und Heilung/Loot schrittweise als neue Aktionen freischalten. Der funktionierende Regelbot bleibt Vergleich und kann anfangs Trainingsbeispiele liefern. Später können Kampfentscheidungen oder die Navigation selbst durch eigene Policies ersetzt werden.

Ein kleiner Simulator kann die API prüfen, ersetzt aber keinen Nachweis, dass das Modell im echten Spiel lernt. Ein nur in einem vereinfachten Simulator trainierter Agent darf nicht als trainierter Lufia-Bot bezeichnet werden.

## Die tatsächlich notwendige Entwicklungsarbeit

### 1. Eine steuerbare Episode bauen

Ein Python-Programm muss den Emulator in einen bekannten privaten Startzustand setzen, eine Aktion ausführen lassen und genau eine passende Folgebeobachtung erhalten. Die [Gymnasium-API](https://gymnasium.farama.org/api/env/) trennt dazu `reset()` und `step()`. Letzteres liefert Beobachtung, Reward, echtes Episodenende, Zeitbegrenzung und Zusatzinformationen.

Noch zu bauen sind:

- Eine bidirektionale Lua-/Python-Anbindung. Lokaler Dateiaustausch ist ein möglicher Prototyp; Transport und Latenz müssen gemessen werden. Es gibt derzeit keine fertige Trainingsverbindung.
- Eindeutige Episoden-/Aktions-IDs, Fristen und Schutz vor alten Antworten.
- Ein synchroner Reset von Emulator, Lua-Navigationszustand, Beobachter, Rewardzählern und Zufallszuständen. Ein Savestate allein setzt die Lua-Tabellen nicht zurück.
- Ein festgelegter Aktionsabschluss: bei Bewegungen eine verifizierte Kachelbewegung oder eine begrenzte Zahl Emulatorframes; bei Makros ein bestätigter Erfolg/Fehler.
- Verlässliche Erkennung von Ziel, Tod und technischen Unterbrechungen. Ein Treppen-Timeout ist kein Spieltod.

Während Python nachdenkt, darf das Spiel nicht unkontrolliert weiterlaufen. Sonst beeinflussen Rechnergeschwindigkeit und Dateilatenz das Ergebnis. Lockstep-Ausführung und maximale Wartezeiten müssen daher im echten BizHawk getestet werden.

### 2. Beobachtungen definieren

Ein erster RAM-basierter Zustand kann enthalten: Spieler und Treppenziel, lokale bzw. globale Karte, Gegnerpositionen, Party-KP/MP/Status/Level, relevante Vorräte sowie Phase und letzte Aktion. Später kommen Ausrüstung, Zauber und Truhenoptionen hinzu. Unbekannte Werte erhalten eine Gültigkeitsmaske.

Für einen kleinen ersten Agenten reichen normalisierte Zahlen und einige Kartenkanäle. Bildschirmbilder sind ein mögliches späteres Forschungsziel. Wer zunächst auf Bilder setzt, muss zusätzlich das Wiedererkennen bereits bekannter Spielinformationen lernen lassen.

Der heutige Bot kennt Karte, Treppe und ungeöffnete Truheninhalte aus RAM. Das ist privilegierte Information. Modell und Vergleichsbot sollen denselben Zugang haben; eine spätere Version mit nur entdeckten Informationen ist eine andere Trainingsaufgabe.

### 3. Aktionen anbieten, deren Folgen wir messen können

Anfangs keine hundert Menüaktionen gleichzeitig: beispielsweise vier Richtungen, Grasschnitt und warten auf einer kontrollierten Etage. A kann hinzukommen, sobald sein Kontext klar ist. Später können bereits getestete Fähigkeiten zu Makroaktionen werden.

Bei einer Strategiepolicy erhält jede Truhe einen festen Zielslot und eine Gültigkeitsmaske. „Bereits offen“ und „nicht erreichbar“ sind nicht auswählbar. Für solche diskreten Räume ist [MaskablePPO](https://sb3-contrib.readthedocs.io/en/master/modules/ppo_mask.html) ein konkreter Kandidat; die maskierte Evaluation muss dabei ebenfalls verwendet werden. Das ist eine Startoption, keine bereits getroffene Modell-/Leistungsgarantie.

Die Ausführung „Kraftwasser an Charakter i anwenden“ muss korrekt sein. **Ob und wann** sie sich lohnt, soll dagegen das Modell lernen. Für den späteren Kampf gilt dieselbe Trennung: zuverlässig auswählbare Befehle sind Infrastruktur; deren taktische Wahl ist die Lernaufgabe.

### 4. Rewards und Metriken festlegen

Eine erste, bewusst einfache Konfiguration liegt bereits in `training/rewards.py`:

| Ereignis | Startwert, experimentell |
|---|---:|
| Erstmals abgeschlossener Etagenwechsel seit Reset | +1 |
| Episodenziel erreicht | zusätzlich +10 |
| Tatsächlicher vollständiger Partyausfall | −10 |
| Verstrichener Emulatorframe | −0,0001 |
| Heilitemverbrauch | zunächst 0; optional später Kosten nach verifiziertem Verbrauch |
| Technischer Fehler | ungültiger Übergang, aus Training ausschließen und zurücksetzen |

Standardziel ist zunächst **ein** bestätigter Etagenwechsel. Für eine spätere Mehr-Etagen-Aufgabe kann das Ziel geändert werden. Das ist noch keine automatisch mit BizHawk verbundene Rewardquelle. Die Eingaben müssen aus verifizierten Ereignissen stammen; der alte relative `success`-Text allein genügt nicht für „echte Etage 10“.

Die Funktion vergütet Fortschritt nur einmal und behandelt Zeitlimit und Spieltod getrennt. Sie belohnt weder bloßes A-Drücken noch wiederholtes Heilmenüöffnen, erneutes Betreten derselben Etage oder KP-Zuwachs nach selbst verursachtem Schaden. Loot/XP kommen erst hinzu, wenn sie zuverlässig gemessen werden und das Überlebensziel nicht verdrängen. Ein Nettoverlust im Inventar ist kein ausreichender Verbrauchsnachweis: auch Ausrüsten oder andere Vorgänge können Items verschieben.

Die Gewichte werden anhand von Verhalten geprüft und angepasst. Wichtig sind zusätzlich unabhängige Metriken: Zielquote, erreichte Etage, Todes-/Technikfehler, Ressourcenverbrauch und Laufzeit. Ein Agent kann einen hohen Reward erzielen und trotzdem das eigentlich gewünschte Verhalten verfehlen.

Makroaktionen dauern unterschiedlich lang. Die Reward-Funktion protokolliert `delta_frames`; eine zeitbezogene Diskontierung muss der spätere Lerncode ausdrücklich umsetzen. Ein gewöhnliches PPO über Makroschritte diskontiert sonst pro Entscheidung, nicht automatisch pro Emulatorframe.

### 5. Training und faire Evaluation

Zunächst Reset/Step mit einer Zufallspolicy und dem Regelbot prüfen. Erst danach einen kleinen Agenten trainieren. Separate Trainings- und Testzustände sowie mehrere Lerninitialisierungen verhindern, dass nur ein einzelner Savestate auswendig gelernt wird. Derselbe Zustand mit demselben RNG erzeugt keine neue unabhängige Höhle.

RL kann viele Interaktionen benötigen und zwischen Trainingsläufen stark schwanken. Die offiziellen [SB3-Hinweise](https://stable-baselines3.readthedocs.io/en/master/guide/rl_tips.html) empfehlen deshalb wiederholte Versuche und getrennte Evaluation. Der nächste sinnvolle Leistungswert ist zunächst die gemessene Zahl verifizierter Schritte pro Sekunde einschließlich Resets.

Beispielrechnung, keine Schätzung unserer Maschine: Zwei Millionen Schritte dauern bei 20 Schritten/s rund 27,8 Stunden, bei 200 Schritten/s rund 2,8 Stunden. Lange Kampfanimationen und Dateiaustausch können den realen Durchsatz deutlich beeinflussen. Trainingsbudget und Hardwarebedarf werden erst nach diesem Benchmark festgelegt.

## Welche Arbeit beim Nutzer liegt

| Deine Aufgabe | Konkretes Ergebnis |
|---|---|
| Lernziel festlegen | Zunächst eine Etage, danach tatsächliche Etage 10; später Tiefe, Loot oder weitere Ziele. |
| Einige private Startzustände bereitstellen | Ein kleines, getrenntes Trainings-/Testszenario-Paket: normales Feld, Treppenspawn, Kampf, Ergebnisphase, Heilung, Truhe und später Tod/Flucht. Unterschiedliche Generator-/RNG-Zustände dokumentieren. |
| Gezielte Spieltests machen | Anzeigen mit dem Spiel vergleichen, problematische Phasen markieren, neue Aktionssequenzen einmal kontrolliert abnehmen. Keine tausenden Spielzüge von Hand etikettieren. |
| Trainingsläufe lokal ausführen | Emulator und Python-Verbindung starten; nach stabilen Kurztests längere Runs laufen lassen. |
| Ergebnisse beurteilen | Replays und Erfolgsquoten prüfen, unerwünschtes Reward-Ausnutzen erkennen und Zielgewichte gemeinsam korrigieren. |

Die Programmierarbeit umfasst vor allem die Anbindung, Reset-/Step-Logik, Beobachtungsdecoder, Rewardzuordnung, Trainingsskript und Evaluation. Dabei kann ich die Implementierung und Auswertung übernehmen. Deine wichtigsten Beiträge sind die echten Emulator-Tests, privaten Startzustände und die Entscheidung, was als Erfolg gelten soll. Große manuell beschriftete Datensätze sind für diesen RL-Einstieg nicht erforderlich.

## Was heute vorhanden ist und was noch fehlt

Vorhanden sind regelbasierte Navigation, beobachtende RAM-Decoder, Recorder, erste bestätigte Ergebnisphasen, ein lokalisiertes Heilfeld, die neue Treppenfehlerkorrektur und eine getestete unabhängige Reward-Berechnung. **Noch nicht vorhanden:** Emulator-Trainingsbrücke, synchroner Reset, Gymnasium-Umgebung, laufendes Training oder ein trainiertes Modell.

Die nächste RL-Etappe ist deshalb eine minimale echte Ein-Etagen-Umgebung samt Zufallspolicy und reproduzierbarem Reset. Gleichzeitig werden benötigte Aktionsausführungen stabilisiert. So beginnt das Lernen früh, ohne vorher jede langfristige Strategie als Regelwerk auszuformulieren.
