# Heilzauber und erste Wartezeitkorrektur

Stand: 11.11.2026, Nachtrag nach der Strategie-99-Fassung. Die Startdatei bleibt
`Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua`. Nur diese Datei in BizHawk starten.
Neu kommt `lufia_field_spells.lua` als **neuntes automatisch geladenes Hilfsmodul** hinzu.
Die Konsole kennzeichnet diese Fassung zusätzlich mit `Heilzauber-Test 11.11.`.

## Daten und Evidenz

| Zauber [EN] | Art-ID hex | MP laut US-ROM | Verwendungsregel im neuen Feldcontroller |
|---|---:|---:|---|
| Strong | 19 | 3 | erste Wahl zum normalen Heilen |
| Stronger | 1A | 8 | Rückfall, wenn Strong nicht nutzbar ist |
| Champion | 1B | 16 | zusätzlicher Rückfall vor Valor |
| Rally | 1D | 10 | ausschließlich für ausgefallene Figuren |
| Valor | 1E | 30 | Wiederbelebung nach Rally; Heilung nach günstigeren Zaubern |

Die Kosten stammen aus der [dekodierten US-Tabelle](https://frameadvance.net/claims/lufia-ii-tables/).
Die Einordnung von Rally/Valor und die bevorzugte MP-Effizienz von Strong beruhen
zusätzlich auf der Spielerfahrung des Nutzers. **Kein neuer deutscher Zaubereinsatz
ist hier bereits experimentell belegt.** Insbesondere wird keine feste KP-Ausbeute
behauptet. Der Controller verlangt vor dem Cast dieselben Kosten im tatsächlich
geladenen Zauberdatensatz und bestätigt danach MP-Abzug und KP-Anstieg.

Der Menüentwurf verwendet die angeheftete
[US-Decomp-Revision](https://github.com/Cellenseres/Lufia2Decomp/tree/6fc15bb88d473c23de106d3d96047186c278af05):
[Zauberwahl und Zielsteuerung](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/menu/menu_list_actions.c),
[Anwendung und MP-Abzug](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/item/menu_application.c),
[Bindung des Zaubernden](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/menu/menu_list_sort.c).
[Die MP-Zuordnung](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/item/menu_action_actor.c)
verwendet die Charaktermaske `0A03`; deren einziges gesetztes Bit muss zum gewählten
Partyplatz passen. Eine korrekte Listenadresse allein genügt nicht.
Das ist eine quellengestützte Implementierungshypothese, kein Ersatz für den deutschen
Menütest. Die bisherigen deutschen Kraftwasser-/Optimal-Befunde bleiben getrennte Belege.

## Truhenwahl

Strong, Stronger, Rally und Valor erhalten, solange noch unbekannt, zusätzlich **220
Prioritätspunkte** und bleiben auch nach Etage 40 Sammelziele. Dafür sind höchstens
160 zusätzliche Wegschritte erlaubt. Die normalen Gegner- und Nahfeldgrenzen bleiben
aktiv; später werden zum Beispiel weiterhin keine direkten Gegnerkontakte eingeplant.
Bereits bekannte gewöhnliche Zauber werden weiterhin ausgelassen. Die vier Zauber
bilden keine vollständige Ausrüstungs-/Boss-Checkliste und lösen allein keinen Wechsel
zum schnellen Abstieg aus.

Eine nahe, noch unbekannte Heil-/Wiederbelebungsrolle kann jetzt auch Notversorgung
sein: Strong/Stronger bei niedrigen KP, Rally bei ausgefallenem Mitglied, Valor bei
beidem. Dafür muss ein lebender, statusfreier möglicher Magier mit genügend MP
vorhanden sein. Der Lernmaskenansatz stammt aus der US-Tabelle: alle normalen Figuren
außer Guy/Dekar. Es gelten die engen Notversorgungsgrenzen von höchstens 40 zusätzlichen
Schritten, null direkt belegten Gegnerfeldern, vier Nahfeldern und einem nahen Gegner.
Der Empfang der Rolle muss weiterhin über das bekannte Zauberinventar bestätigt werden.

## Feldanwendung

Bei `AUTO_HEAL = true` und `AUTO_FIELD_SPELLS = true` wird zuerst Zauberversorgung
versucht; anschließend bleiben Regain und die HP-Items als Rückfälle verfügbar.
Wiederbelebung wird innerhalb der Zauberversorgung zuerst versucht. Ein gefallener,
von unbekannten Statuswirkungen betroffener oder MP-armer Magier wird nicht ausgewählt.
Beim normalen Heilen bleiben 10 MP für ein bekanntes Rally reserviert; bei einem
lebenden Mitglied unter 35 % KP darf diese Reserve aufgebraucht werden.

Heilbedarf besteht unter 60 % Gesamt-KP oder unter 35 % bei einem lebenden Mitglied.
Ziele werden unter 75 % KP, beginnend bei der niedrigsten Quote, ausgewählt. Nach jedem
Cast wird neu entschieden; sobald kein Heilbedarf oder kein bezahlbarer Zauber mehr
besteht, wird geschlossen. Anders als die bisherige Itemschleife erzwingt diese
MP-sparende Zauberregel nicht anschließend 75 % für jedes Mitglied.

Der Controller prüft Hauptmenü, Magierauswahl, dessen tatsächlichen Listenzeiger,
NUTZ-Modus, markierten Zauberslot, geladenen Datensatz, Feldnutzbarkeitsflag, MP-Kosten,
Zielcursor und leere Mehrfachzielmarkierungen. Er betätigt ausschließlich ein Einzelziel.
Die itemtypische Zielauswahl `14BF=02` wird nicht für Zauber übernommen; erwartet wird
hier der US-Zaubermodus `18`. Nach Anwendung dürfen nur die MP des Magiers und die KP
bzw. der Todesstatus des gewählten Ziels verändert sein. Inventar, Ausrüstung und
andere Figuren werden verglichen. Falscher Verbrauch oder fehlende Wirkung führt zum
kontrollierten Stopp mit `spell_fault` und Monitor-Markierung. Maximal 40 Anwendungen
und ein zusätzlicher Frame-Grenzwert begrenzen einen Versorgungsdurchgang.

**Noch offen:** Heil-/Wiederbelebungszauber während Kämpfen, Mehrfachziele, Miracle,
MP-Items, verlässliche Schätzung der KP-Ausbeute und ein differenzierter Kampfcontroller.
Zum isolierten Vergleich kann `AUTO_FIELD_SPELLS = false` gesetzt werden; die bisherige
Itemversorgung bleibt über `AUTO_HEAL` eingeschaltet.

## Geschwindigkeit

Die Pausen am Kampfbeginn und zwischen A-Eingabezyklen sowie die Fluchtwartezeit
prüfen jetzt jeden Frame den vorhandenen Kampfmarker. Sobald er endet, entfällt der
Rest dieser Pause. Solange er aktiv ist, bleiben die bisherigen Höchstwerte erhalten.
Der Simulationstest verkürzt beispielsweise eine 180-Frame-Pause auf sieben Frames,
wenn der Marker im siebten Frame endet. Das ist **kein FPS-Benchmark** des Emulators.

Die 900-Frame-Grenzen für Karten-/Feldbereitschaft waren bereits bedingte Obergrenzen.
Die Menüpuffer, Heilanimationen und Optimal-Pause wurden nicht pauschal verkürzt,
weil dafür noch kein verifiziertes Signal für wieder angenommene Eingaben vorliegt.
Decoder, Routenberechnung, Monitor und Dateiausgaben müssen für weitere reale
Beschleunigung separat gemessen werden.

## Abnahme

Offline geprüft werden Regelwahl, MP-Reserve, Wiederbelebung, Selbstheilung,
Magierwechsel, zweite Listenspalte/Scrollen, verzögerte Wirkung, falsche MP-Kosten,
Mehrfachzielmarkierungen, Inventaränderung, Kampf-/Bedienunterbrechung sowie der
vollständige Einstieg über die aktuelle Startdatei. Ein neuer deutscher Emulatorlauf
mit gefundenem Strong/Rally/Valor und bestätigtem Einsatz steht noch aus.
**189 Offline-Tests** bestehen einschließlich des vollständigen Bot-Einstiegs in der
Simulation. Dies ist kein deutscher Emulatornachweis.
Die vollständige Fassung vor diesem Nachtrag ist privat einschließlich SHA-256 gesichert.
