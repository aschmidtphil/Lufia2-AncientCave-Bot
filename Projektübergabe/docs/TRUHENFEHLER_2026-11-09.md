# Truheninteraktion und Testfassung v1.7.5 – 09.11.2026

## Was der neue Bericht belegt

Die Nutzermeldung nennt `Pfad nicht gefunden` bei Spieler **(21,52)** und Treppe **(8,63)**. Die Konsolendiagnose bezeichnet die benachbarte Bodenkachel `00` als modellseitig erlaubt (`edge=true`), aber bereits gesperrt (`blocked=true`). Damit ist ein eigener Truhenfehler belegt; der frühere Treppen-Timeout erklärt diesen zweiten Lauf nicht.

Zugehörige unverändert erhaltene Quellen: `Lufia_RAM_Lab/run_20261109_194803_events.csv` und `monitor_20261109_194758_000_trace.csv`. Der Recorder endet nach 43 Ereignissen mit `stop_no_path` und `stop_error`. Mehrere als Bewegung protokollierte Down-Versuche enden wieder bei (21,52); das spricht für manuelle/animierte Gegenbewegungen, beweist deren genaue Ursache aber nicht. Beim Monitorabschluss wechselt die Öffnungsmaske 0→8. Der Etagenheader ordnet die betreffende Truhe Position (21,51) zu.

Die alte Feldprüfung erkennt die Unterbrechung nicht: Servicebank bleibt `83`, Textflags bleiben `00`, Phase bleibt `field_candidate`. Der Controller kann unveränderte Position während einer Eingabesperre als gescheiterten Weg interpretieren. Die bisherige Sperrlogik behandelt normale Bodenkanten dabei dauerhaft wie erfolglos geprüfte Wände. Das erklärt, warum die Wegsuche schließlich alle zunächst erlaubten Ausgänge ausschließt. Der Ablauf der Truhenanimation selbst wurde noch nicht framegenau aufgenommen.

## Zusätzliche RAM-Hypothese

In der lokal gesicherten [US-Dekompilierung, Fundmeldungsroutine](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/field/field_item_regions.c#L265) setzt die Routine Bit `01` an WRAM `0622` vor ihrer Wartephase und löscht es danach. Deshalb prüft v1.7.5 dieses Bit zusätzlich. Der Monitor nennt diesen Zustand bewusst `interaction_candidate`.

**Noch keine experimentelle Bestätigung für diesen deutschen Truhendialog:** Im bisherigen Trace wurde Adresse `0622` nicht mitgeschrieben. Normale vorhandene deutsche Vollsnapshots enthalten dort `20`, was zur neuen Prüfung passt, aber keinen positiven Dialognachweis liefert. Der neue Trace ergänzt `actor_flags` (`0622`), `text_control` (`125D`, 16 Bit) und `notice_flags` (`099C`). Die beiden letzten Werte werden nur diagnostiziert; sie sind keine zusätzlichen Freigabebedingungen. Alte Textwerte können außerhalb einer Meldung stehen bleiben.

## Änderung und Grenzen

Neue Startdatei: `Lua Skripte/lufia_treppen_sprinter_v1_7_5_monitor.lua`. Die vorherigen Botdateien bleiben erhalten. Ein zusammengehöriger Stand von v1.7.4 und den vorherigen beiden Monitormodulen liegt zusätzlich privat unter `Projektübergabe/local_audit/reference_before_chest_fix_20261109/`.

- Bewegungen werden bei erkanntem Interaktionsflag, geänderter Truhenmaske oder manueller Übernahme abgebrochen. Das gilt auch für eine Unterbrechung in der neutralen Wartezeit zwischen Bewegungspulsen.
- Ein gescheiterter Schritt auf gewöhnlichen Boden sperrt die Kante nur **120 Emulatorframes**. Wand-/Türprüfungen behalten ihre bisherige begrenzte Bestätigung; bestätigte strukturelle Sperren bleiben bestehen.
- Nach einer Interaktion werden nur vorübergehende Sperren verworfen. Wenn gerade diese Sperren einen Pfad verhindern, gibt es höchstens zwei zusätzliche Warte-/Planungsversuche. Der Controller bleibt dabei frei. Der Bot öffnet oder bestätigt keine Truhe automatisch mit A.
- „Bot Pause / Weiter“ hält die Bot-Eingaben an, während Emulator und Telemetrie weiterlaufen. Beim Fortsetzen einer Feldbewegung wird die vor der Übernahme geplante Eingabe verworfen und die Position neu geprüft. Auch eine unterbrochene Grasaktion darf keinen veralteten Bewegungspuls fortsetzen. Die Pause dient hier der manuellen Übernahme im Feld; die feste Kampfsequenz erhält dadurch noch keine Zustandssynchronisation.
- Die Treppenkorrektur aus v1.7.4 bleibt enthalten. Ein echter unpassierbarer Weg führt weiterhin zu einem kontrollierten Stopp.

Die Schichten bleiben klein: Lua liest RAM und führt begrenzte Aktionen aus; der Monitor zeigt Beobachtungen und Diagnosewerte; die Wegsuche behandelt eine vorübergehende Eingabesperre getrennt von dauerhaft bestätigter Kartenstruktur. Diese Trennung ist später auch für RL wichtig: Ein technischer Navigationsfehler darf nicht als strategisch schlechte Modellentscheidung belohnt oder bestraft werden.

## Gezielter Emulator-Test

1. Nur `lufia_treppen_sprinter_v1_7_5_monitor.lua` laden. Die drei Module `lufia_stair_retry.lua`, `lufia_live_monitor.lua` und `lufia_monitor_core.lua` müssen im selben Ordner bleiben.
2. Im Feld „Bot Pause / Weiter“ betätigen. Der Hinweis „BOT PAUSIERT“ soll im Diagnosefenster stehen; währenddessen darf der Bot keine Richtungen drücken.
3. Manuell zur Truhe gehen, öffnen und die Fundmeldung vollständig schließen. Bei Gelegenheit mit dem vorhandenen Markierungsknopf einen Snapshot während der sichtbaren Meldung sichern; damit lässt sich die RAM-Hypothese direkt prüfen.
4. „Bot Pause / Weiter“ erneut betätigen. Erwartung: Planung von der aktuellen Position, aktualisierte Truhenmaske und kein wegen der manuellen Übernahme erzeugter `stop_no_path`.
5. Den Treppenspawn separat erneut testen. Links hat nur Vorrang, wenn die Karte diesen Nachbarn tatsächlich freigibt.

Die automatische Erkennung der Fundmeldung zusätzlich mit dem manuellen Monitor prüfen. Sie darf sowohl den Beginn als auch das Ende der Meldung erfassen. Ein unbekannter oder nicht beendeter Feldzustand führt weiterhin nach begrenztem Warten zu einem erklärten Stopp. Ein bestandener Offline-Test ersetzt diese Emulatorabnahme nicht.

Offline-Prüfung: **76 Tests bestanden**, ausgeführt mit `python -B -m unittest discover -s tests -q`. Die Tests simulieren Eingabesperren, Beginn während neutraler Warteframes, Änderungen der Öffnungsmaske, manuelle Positionsänderung, Grasunterbrechung und das Ablaufdatum temporärer Sperren. Eine eingefrorene Figur auf einer echten gespeicherten Karte erzeugt keine dauerhafte Bodensperre. Normale Bewegung bleibt gegenüber v1.7.3 hinsichtlich Eingaben, Position und Framezahl gleich; der aufgezeichnete Treppenspawn wird auch mit v1.7.5 geprüft. Die RAM-Bedeutung während eines echten deutschen Dialogs bleibt davon unabhängig zu bestätigen. Die Hashwerte der Referenzen v1.7 und v1.7.3 sowie die Übereinstimmung von v1.7.4 mit ihrer Sicherung wurden abschließend geprüft.
