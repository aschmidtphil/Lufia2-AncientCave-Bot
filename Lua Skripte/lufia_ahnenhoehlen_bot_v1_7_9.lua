-- LUFIA II (DE) - Ahnenhoehlen-Bot v1.7.9: Loot, Heilung, Optimal und Live-Monitor.
-- Korrigiert die Auswahlpruefung anhand deutscher Menueaufnahmen vom 11.11.
-- Beobachtet WRAM, SCHREIBT NICHT in den Spielspeicher. Joypad-Steuerung aktiv.
-- Exakt EIN steuerndes Lua-Skript gleichzeitig starten!
-- Getestete Speicher-Formel: Tile(x,y)=WRAM[0x4000+y*96+x].
-- Grenzwerte/Passierbarkeit sind Heuristiken. Unbekannte Kacheln werden gesperrt.
-- WARNUNG: Flee kann misslingen; nach Fehlschlaegen wird angehalten.

local script_source=debug.getinfo(1,'S').source:gsub('^@','')
-- BizHawk loads the entry script as chunk "main", with its folder as CWD.
-- loadfile/dofile callers can still provide an explicit source path.
local SCRIPT_DIR=script_source:match('^(.*[/\\])') or './'
local function legacy_path(p)
    return (p:gsub('\195([\128-\191])',function(c) return string.char(c:byte()+64) end)
             :gsub('\194([\160-\191])',function(c) return c end))
end
local native_io=io
local io={open=function(p,mode)
    local f,err=native_io.open(p,mode)
    if not f and package.config:sub(1,1)=='\\' then f,err=native_io.open(legacy_path(p),mode) end
    return f,err
end}
local monitor=nil
local monitor_failed=false
local CFG = {
    TARGET_FLOOR = 99,              -- Dungeon-Ziel bei TARGET_FLOOR_IS_ABSOLUTE=true
    TARGET_FLOOR_IS_ABSOLUTE = true, -- Header/START_DUNGEON_FLOOR fuer echtes Dungeon-Ziel nutzen
    LOOT_TARGET_FLOOR = false,      -- Etage 99 erreichen; Bosskampf noch nicht automatisiert
    START_DUNGEON_FLOOR = nil,      -- optional echte Startetage; sonst Header-Rohwert minus 1
    MAX_ACTIONS = 20000,            -- pro Skriptstart, mehr Weg fuer Truhen
    MOVE_HOLD_MAX = 25,
    DOOR_EXTRA_TRIES = 4,             -- Tueren brauchen teils mehr als einen Bewegungsimpuls
    INIT_WAIT_FRAMES = 900,          -- Treppenheader 0,0 beim Start noch nicht bereit             -- Frames fuer 1 Kachel maximal
    RELEASE_FRAMES = 8,
    DOOR_WAIT_FRAMES = 12,
    GRASS_TURN_FRAMES = 2,
    GRASS_B_FRAMES = 3,
    GRASS_WAIT_FRAMES = 14,
    FLIGHT_START_DELAY = 90,
    FLIGHT_DOWN_FRAMES = 90,
    FLIGHT_CONFIRM_FRAMES = 3,
    FLIGHT_WAIT_FRAMES = 210,
    FLIGHT_MAX_TRIES = 3,
    TRANSITION_WAIT_FRAMES = 900,
    STAIR_INITIAL_WAIT_FRAMES = 90,
    STAIR_MAX_RETRIES = 2,
    FIELD_RESUME_WAIT_FRAMES = 900,
    SOFT_BLOCK_FRAMES = 120,
    NO_PATH_RECOVERY_LIMIT = 2,
    -- 15.11. Kein Pfad (Laeufe 151011, 175056: direkt nach Etagenwechsel; 115901: Kante
    -- dreimal belegt). Erst Karte/Header nachladen, dann Ausweichschritte: Gegner ziehen
    -- [DE beobachtet, Lauf 115901] nur, wenn Maxim geht - reines Warten bewegt sie nicht.
    NO_PATH_SETTLE_FRAMES = 240,
    NO_PATH_SETTLE_LIMIT = 3,   -- je Etage
    NO_PATH_SIDESTEP_LIMIT = 8, -- Ausweich-Hin-und-Zurueck je Etage
    MAP_CHECK_EVERY = 8,       -- mindestens 8 Frames zwischen Plausibilitaetschecks
    MAP_STABLE_CHECKS = 4,    -- vier konsekutive gleiche Checks
    MAP_MIN_STRUCTURE = 12,  -- verhindert vermeintlich fertige leere 00-Karten
    MAP_MIN_KNOWN_RATIO = 0.985, -- Laden: untypische Bytes werden abgewiesen
    MAX_NO_PROGRESS = 16,
    LOG_EVERY_ACTION = true,
    DISPLAY_OVERLAY = true,
    MAP_BORDER_MARGIN = 4, -- Sicherheitsrand um relevante Strukturkacheln
    IGNORE_STATIC_LEFT_STRIP = 6, -- wiederkehrender Sonderbereich x<6
    STOP_ON_EXIT_COORD = true, -- Ausgangs-Teleporter nach Tod (3,7), empirisch
    ENEMY_AVOIDANCE = true, -- nur nachweislich aktive Actor-Slots 8..39
    -- 29.11. Messmodus Zielwahl [Nutzer]: jeder 3. Standardangriff gegen >=2 Gegner mit einmal Rechts.
    -- 01.12.: Messung abgeschlossen (Zielcursor = Gegnerplatz, DE-Laeufe 30.11./01.12.) -> aus, Zielwahl an.
    MEASURE_TARGETS = false,
    -- 01.12. [Nutzer + AC Reference]: Kampfmodell. SMART_TARGETS: Todeswaffen je ein anderer voller Gegner,
    -- die uebrigen gemeinsam ein freier. KILL_SPELLS: billigster Zauber, der alle toetet. COMBAT_MODEL: Gegner-
    -- aktionen/-werte und Formeln auch fuer die Gefahr (Ausweichen/Flucht).
    COMBAT_MODEL = true,
    SMART_TARGETS = true,
    KILL_SPELLS = true,
    -- Modell schaetzt gegenueber dem gelernten Gedaechtnis etwa 3-5x hoeher (Plausibilitaetsvergleich 01.12. mit
    -- angenommenen Gruppenwerten) -> bis zur Kalibrierung mit echten party_stats nur extreme Trupps (z. B. drei
    -- Hydras, Golddrache, Erzunhold) als toedlich; Sofort-Tod-Gegner ueber DANGER_MODEL_DEATH.
    DANGER_MODEL_DEADLY = 1.20,  -- berechneter Kampfverlust (Anteil Max-KP) ab dem ein Trupp als toedlich gilt
    DANGER_MODEL_DEATH = 0.50,   -- ... oder Wahrscheinlichkeit eines Sofort-Tods im Kampf
    MEASURE_TARGET_EVERY = 3,
    AUTO_FORMATION = true, -- 29.11. [Nutzer]: Dekar/Guy vorne, Maxim/Artea hinten (Menue Gruppe)
    PREDICT_RELATIVE_ENEMIES = true, -- 29.11.: Muster 0x1E/0x0D - naechstes Feld aus dem eigenen Schritt
    -- 02.12. [Nutzer]: Ueberraschungen vermeiden - Gegner, die mit unserer naechsten Aktion ziehen, bekommen fuer den
    -- ersten Schritt ein Feld mehr Abstand (Stufen 2/1; Stufe 0 unveraendert = Rueckfall). Muster, die in Naehe auf
    -- uns zulaufen [AC encounters: 0x13/0x17 <=3, 0x1C <=4, 0x28/0x29 <=2, 0x2C <=3, 0x0F 24,6 %, 0x16, 0x0C
    -- Ninja/Meuchler], gelten innerhalb AMBUSH_TOWARD_RANGE immer als Zieher (Zeitgeber dort unbelegt).
    AMBUSH_GUARD = true,
    AMBUSH_TOWARD_PATTERNS = {[0x13]=true,[0x17]=true,[0x1C]=true,[0x28]=true,[0x29]=true,[0x2C]=true,[0x0F]=true,
        [0x16]=true,[0x0C]=true,[0x10]=true},
    AMBUSH_TOWARD_RANGE = 4,
    -- 29.11. [Nutzer + ref.ancientcave.net]: Art -> gewuenschtes Drop-Item. Aquahydra (151, Etage 53-55) und
    -- Powerhydra (152, Etage 58-60) lassen Hydrastein 0x174 (+20 BEW) mit 7,5 % fallen.
    -- 30.11. [Video-Tafeln 31-40/71-80]: Garbost 84 -> Krebsstein 0x16E (Etage 35-37), Gorgone 177 ->
    -- Gorgonstein 0x17F (72-84), wie Hydras -> Hydrastein.
    -- 01.12. [AC Reference Drops]: auch Cancer 83 (Etage 26-30, 5 %) laesst den Krebsstein fallen.
    HUNT_DROP_TARGETS = {[151]=0x174,[152]=0x174,[84]=0x16E,[83]=0x16E,[177]=0x17F},
    -- 02.12. [Nutzer]: Hydras nur jagen mit Eiszauber, 2 angelegten Todeswaffen und allen Figuren mit vollen KP
    -- vor dem Kampf (und Hydrastein fehlt); dann im Kampf keine Flucht. Sonst nicht jagen, Flucht wie ueblich.
    FARM_STRICT_SPECIES = {[151]=true,[152]=true},
    FARM_MIN_DEADLY_WEAPONS = 2,
    FARM_ICE_MIN_MP = 8,
    REMEMBER_BATTLE_EDGES = true, -- fuehrt nach einer Flucht nicht wieder in dieselbe Begegnung
    MAX_REPEAT_ENCOUNTERS = 1, -- danach Kante fuer restliche Etage sperren
    -- EXPERIMENT: Bei Erstkontakt A statt Flucht. In BizHawk testen!
    COMBAT_MODE = 'attack', -- 'attack' oder 'flee'
    ATTACK_START_DELAY = 105, -- bei Ueberraschungsangriff zunaechst Gegneraktionen abwarten
    ATTACK_A_PRESS_FRAMES = 3,
    ATTACK_A_RELEASE_FRAMES = 13, -- einzelne A-Tastendruecke, kein Dauerdruck im Menue
    ATTACK_FIRST_ROUND_A = 5, -- vier aktive Charaktere + Kampfmenue
    ATTACK_NEXT_ROUND_A = 4,
    ATTACK_WHEEL_WAIT = 40, -- 22.11.: hoechstens so viele Frames auf Befehlsrad/Zielwahl warten
    ATTACK_ROUND_WAIT = 180, -- laengere Kampfanimationen mit grosser Gruppe
    ATTACK_MAX_CYCLES = 100, -- lange Kaempfe/Ergebnisdialoge, nicht bestaetigte Runden
    ATTACK_RESULTS_HOLD_A = 90, -- Ergebnistexte / Level-up fortschalten
    -- 29.11. [Nutzer]: nach dem Sieg A durchgehend halten (EP-/Level-up-Texte), loslassen, sobald die
    -- Karte wieder Eingaben annimmt (vor dem naechsten Frame geprueft -> kein A auf der Karte).
    -- Ersetzt fuer diesen Fall die fruehere Regel "kein langer A-Dauerdruck". Obergrenze in Frames.
    RESULTS_HOLD_UNTIL_FIELD = true,
    RESULTS_HOLD_BUTTON = 'L', -- 29.11. [Nutzer]: L schaltet die Siegtexte wie A weiter, loest auf der Karte nichts aus
    RESULTS_HOLD_MAX = 900,
    RESULTS_FIELD_STABLE = 20,   -- so viele Frames am Stueck Karte bereit, erst dann gilt der Kampf als beendet
    -- 29.11.: Heilmenue nicht bereit (Text noch offen) -> warten und erneut versuchen statt Stopp.
    RECOVERY_NOT_READY_RETRIES = 3,
    ATTACK_MAX_SAME_EDGE = 4, -- falls Gegner trotz Angriff nicht verschwindet
    -- Experimentelle Hypothese: einige 10-Reihen am oberen Raumrand sind betretbar.
    -- Jede Bewegung wird weiterhin im Emulator verifiziert und bei Blockade gesperrt.
    TRY_TOP_EDGE_10 = true, -- nur horizontal und von Raumseite; nicht durch obere Wand hinaus
    TOP_EDGE_LOCAL_EXTENSIONS = true, -- 18-Gras bzw. Truhe unter dem Oberrand, nur neben regulaerem Oberrand
    RISK_NEAR_PENALTY = 7, -- kurze Wege durch Gegner-Nachbarschaft gegen lange Umwege
    RISK_ON_PENALTY = 17, -- Pfad direkt auf Gegnerfeld
    FALLBACK_20_PENALTY = 10, -- unbekannte 20-Durchgaenge bevorzugt vermeiden
    REVERSE_STEP_PENALTY = 28, -- Replanning: direktes Zuruecklaufen entmutigen
    KEEP_RESULT_WINDOW = true,
    AUTO_CURSE_LIFT = true, -- 26.11. [Nutzer]: Fluchheiler benutzen, sobald eine Figur ein verfluchtes Teil traegt
    AUTO_CURE_POISON = true, -- 17.11.: Gegengift im Menue bei Gift (Statusbit 0, LEdit-Hypothese) -- 17.11.: Ergebnisbanner nach Laufende offen lassen
    RUN_RECORD = true, -- schreibt CSV-Ereignisse und Binaer-Snapshots
    AUTO_HEAL = true,
    AUTO_FIELD_SPELLS = true, -- gepruefter experimenteller Feldmenuepfad; MP/KP werden verifiziert
    AUTO_LOOT = true, -- wertvolle, modellseitig erreichbare Truhen; Gewichte in lufia_loot_values.lua
    AUTO_EQUIP = true,
    -- 23.11. [Nutzer]: Kapselmonster nur mit dem gewuenschten Item fuettern, wenn wir es haben.
    AUTO_CAPSULE_FEED = true,
    -- 27.11. [Nutzer]: zu Beginn jedes Laufs ein Kapselmonster auslosen (id 0..6 = Avor, Basuk, Craos,
    -- Dulan, Erik, Fran, Gordo; Nutzer: Fran und Basuk am besten fuer die Ahnenhoehle). false = aus.
    -- 28.11. [Nutzer]: Fran deutlich mehr, Basuk wie die anderen (Basuk heilt, macht kaum Schaden).
    CAPSULE_RANDOM_PICK = {[0]=10,[1]=10,[2]=10,[3]=10,[4]=10,[5]=40,[6]=10},
    -- 28.11. [Nutzer + DE-Messung aus 160 Laeufen]: Feldgegner-Tempo je Art = Felder je Bewegung,
    -- gemessen je eigenem Schritt (gegner_tempo.txt, lernt weiter). Ninja 1,81 / Meuchler 1,84, alle
    -- anderen <= ~1,3. Toedlicher Trupp mit Tempo >= FAST_ENEMY_TILES (mind. FAST_ENEMY_MIN Bewegungen):
    -- holt uns ohnehin ein -> nicht fliehen, sofort mit allem kaempfen (allout in lufia_battle_control).
    FAST_ENEMY_TILES = 1.5,
    -- 28.11. [Nutzer]: Speicherstaende in der Tiefe. Erstes Erreichen von Etage 40, 50, 60, ...:
    -- am Etagenanfang speichern, wenn alle leben und die Gruppe >= CHECKPOINT_MIN_HP der KP hat.
    -- Eigene Dateien im BizHawk-State-Ordner (Slots 0-9 sind belegt), vorheriger Stand als .prev.
    -- Der Episodenbetrieb laedt jeden zweiten Lauf den tiefsten Stand (lufia_rl_episoden.lua).
    -- 29.11. Testmodus (Speicherstand_testen.bat, LUFIA_SPEICHER_TEST=1): ab Etage 2 jede Etage,
    -- eigene Testdateien "...TestEtage<N>.State" - die echten Etage-Staende bleiben unberuehrt.
    CHECKPOINT_ONLY_FROM_FLOOR1 = true, -- 30.11. [Nutzer]: nur Laeufe ab Etage 1 speichern Etagenstaende
    CHECKPOINT_FROM = (os and os.getenv and os.getenv('LUFIA_SPEICHER_TEST')=='1') and 2 or 40,
    CHECKPOINT_EVERY = (os and os.getenv and os.getenv('LUFIA_SPEICHER_TEST')=='1') and 1 or 10,
    CHECKPOINT_MIN_HP = 0.60,
    CHECKPOINT_PREFIX = ((os and os.getenv and os.getenv('USERPROFILE')) or '.')
        ..'\\Desktop\\BizHawk\\SNES\\State\\Lufia (Germany).'..((os and os.getenv and os.getenv('LUFIA_SPEICHER_TEST')=='1') and 'TestEtage' or 'Etage'),
    FAST_ENEMY_MIN = 20,
    -- 05.12. Speicherstaende fuer den Endkampf (BizHawk-State-Ordner, nicht im Repo). 07.12. korrigiert: Spiel-Etage =
    -- IPF.floor() (RAM-1, Bossraum 99). Speichern auf BOSS_SAVE_FROM..98 und bei Ankunft im Bossraum (99); dort
    -- kaempft der Bot mit BOSS_LOGIC direkt, ohne BOSS_LOGIC endet der Lauf.
    BOSS_SAVE = true,
    BOSS_SAVE_FLOOR = 99,
    BOSS_SAVE_FROM = 97,       -- 06.12. [Nutzer]: auch auf 97 speichern (selbst IP farmen und Boss ueben)
    -- 06.12. [Nutzer]: Endkampf-Uebung ab dem Speicherstand Etage 99: Fluchheiler, Boss-Ausruestung, Reste ans
    -- Kapselmonster, BOSS_WALK_STEPS Felder hoch, Dialog mit A, Kampf mit Schadenszaehler; danach Laufende.
    BOSS_LOGIC = true,
    BOSS_WALK_STEPS = 27,
    -- Dialog vor dem Kampf [Nutzer]: 3 s warten, A, 1 s, A, 2 s, A, 2 s, A, 1 s, A; danach bis zu 3x (1 s, A).
    BOSS_DIALOG = {180,60,120,120,60},
    BOSS_DIALOG_EXTRA = 3,
    -- 06.12. [Nutzer]: Dekar gibt ab dieser Etage (RAM/Spielzaehlung) keine Zornpunkte mehr aus (Dekarschwert beim Boss).
    IP_SAVE_DEKAR_FROM = 80,
    -- 06.12. [Nutzer]: IP-Farmen vor dem Endgegner. Auf Etage IPFARM_FROM..IPFARM_TO (Spielzaehlung) einen gut
    -- erreichbaren, isolierten Trupp aus genau IPFARM_GROUP Rostdrachen (Art IPFARM_SPECIES, Nutzer: "Kupferdrachen")
    -- angreifen (nicht im Schatzraum, kein zweiter Trupp daneben - wie die Jagd). Im Kampf: einen Drachen besiegen,
    -- dann blocken alle; Gruppenheilung, wenn jemand unter IPFARM_HEAL (Anteil) faellt - Dekar erst unter
    -- IPFARM_DEKAR_HP KP, solange seine Anzeige nicht voll ist (je weniger KP, desto mehr Zorn). Sind alle Anzeigen
    -- voll (oder keine Heil-MP mehr, oder jemand gefallen): Drachen besiegen, ohne Zorn. Danach spart die ganze
    -- Gruppe ihren Zorn fuer den Endgegner.
    IPFARM = true,
    IPFARM_FROM = 96,
    IPFARM_TO = 98,
    IPFARM_SPECIES = 161,
    IPFARM_GROUP = 2,               -- hoechstens so viele Drachen; 1 geht auch [Nutzer]
    IPFARM_GROUP_MIN = 1,
    -- [Nutzer]: ab dieser Etage bei 2 lebenden Drachen nur mit EINER Todeswaffe angreifen (beide toeten = kein Farmen);
    -- darunter ab Runde 2 mit beiden, wenn alle gesund sind (zwei Flaechenangriffe waeren zu gefaehrlich).
    IPFARM_CAREFUL_FROM = 98,
    IPFARM_MAX_FIGHTS = 3,
    IPFARM_READY_HP = 0.70,
    IPFARM_HEAL = 0.55,
    IPFARM_DEKAR_HP = 300,
    BOSS_SAVE_PREFIX = ((os and os.getenv and os.getenv('USERPROFILE')) or '.')
        ..'\\Desktop\\BizHawk\\SNES\\State\\Lufia (Germany).Boss_Etage',
    EQUIP_INTERVAL_FLOORS = 3,
    -- 12.11.: Ringe/Steine nach Optimal (Optimal selbst laesst Slot 5/6 aus). Itemdaten aus
    -- CARTROM (nur lesen), im Spiel gegen getragene Ausruestung validiert. Menuepfad aus der
    -- US-Decomp, vor jedem A per WRAM geprueft; deutsche Emulatorabnahme steht noch aus.
    AUTO_ACCESSORIES = true,
    -- 12.11.: Magic jar/Hi-Magic/Ex-Magic nur fuer Zaubernde ohne bezahlbaren Heilzauber;
    -- Miracle erst, wenn kein Regain mehr da ist. Wirkungen werden im Spiel gemessen.
    AUTO_MP_ITEMS = true,
    -- 12.11.: verstecktes Heilfeld. Position aus dem Hoehlen-Header 0x1E6AD/AE (FF = keines).
    -- DE: 10 von 171 Etagen-Dumps mit Eintrag, alle auf Gras 08/18; beide beobachteten
    -- Heilungen (KP voll, MP gleich, keine Wiederbelebung) genau an dieser Position.
    AUTO_HEAL_TILE = true,
    -- 13.11.: permanente Stat-Items (Life/Spell/Power/Speed/Mind potion, Brave) sofort
    -- benutzen; Koerper -> Dekar, Geist/MP -> Artea (Ziele in lufia_healing.lua, STAT_TARGETS).
    AUTO_STAT_ITEMS = true,
    HEAL_TILE_PARTY = 0.75,    -- Lebende unter 75 % Gesamt-KP ...
    HEAL_TILE_MEMBER = 0.50,   -- ... oder ein Lebender unter 50 %
    HEAL_TILE_MAX_STEPS = 90,  -- hoechstens so viele Schritte bis zum Feld
    -- 05.12. [Nutzer, Serie 5 Lauf 6 Etage 67/68: 2 Kaempfe fuer ein Heilfeld]: ab Etage HEAL_TILE_SAFE_FROM (Spielzaehlung)
    -- nur noch ohne Gegner nahe am Weg (HEAL_TILE_ENEMY_GAP Felder) und nur, wenn kein Heilzauber bezahlbar ist.
    -- Davor (Etage 1-30) wie bisher, auch mit Kampfrisiko.
    HEAL_TILE_SAFE_FROM = 31,
    HEAL_TILE_ENEMY_GAP = 2,
    -- 14.11. Gegnerjagd in der Fruehphase [Strategie, Nutzerwunsch]: bei guter Gesundheit
    -- nahe Gegner gezielt angreifen, um frueh Erfahrung zu sammeln. Begrenzte Zuege je
    -- Ziel/Etage; bei einem Schleifensignal ruht die Jagd fuer den Rest der Etage.
    AUTO_HUNT = true,
    -- 15.11. Lernrekorder: in der Pause jede Tastenkombination des Nutzers mit WRAM-Abbild
    -- speichern (battle_learn_*.bin/.csv im Lab-Ordner). Gibt nie selbst Tasten ein.
    BATTLE_LEARN = true,
    -- 15.11. Kampfcontroller (lufia_battle_control.lua): Heilzauber auf alle (L/R),
    -- Zorn-Attacke bei ausreichender Anzeige, Sog bei knappen MP. Jeder Schritt wird vor dem
    -- Bestaetigen im WRAM geprueft; bei Abweichung B zurueck und normaler Angriff.
    AUTO_BATTLE_CONTROL = true,
    -- 22.11. [Nutzer]: laenger jagen (Erfahrung; Laeufe vom 22.11. mit Level 16-18 auf Etage 29),
    -- aber nur auf dem Heilziel: Gruppe >= 90 %, jedes Mitglied >= 70 %.
    -- 29.11. [Nutzer]: "wir jagen nur noch Kloetze" - keine fruehe Jagd auf gewoehnliche Gegner (vorher 10).
    HUNT_UNTIL_FLOOR = 0,      -- echte Dungeon-Etage (29.11. Versuch: vorher 25; danach nur unter Stufenziel)
    HUNT_PARTY = 0.90,         -- Gesamt-KP mindestens 90 % ...
    HUNT_MEMBER = 0.70,        -- ... jedes Mitglied mindestens 70 %, niemand K.O.
    HUNT_MAX_STEPS = 30,       -- Gegner hoechstens so viele Schritte entfernt
    HUNT_MAX_STEPS_WITH_LOOT = 8, -- vor einer Truhe nur ganz nahe Gegner
    HUNT_MAX_MOVES_TARGET = 25,
    HUNT_MAX_MOVES_FLOOR = 120,
    -- Von hinten anlaufen [Hypothese]: Blickrichtung 0x0692+Slot (0 unten, 2 links,
    -- 4 oben, 6 rechts) ist DE gemessen (39 Stichproben, 74 % passend); dass ein Kontakt
    -- von hinten den Erstschlag bringt, ist Nutzerbeobachtung, deutsch noch ungemessen.
    -- 15.11. Klotz-/Core-Jagd auf JEDER Etage (Nutzerwunsch: viel EXP). Zuordnung
    -- Feldgegner -> Kampfarten ueber 7E:F756 [DE gemessen: 477 von 478 Nahkontakten passend].
    -- 167 Lavaklotz, 168 Azurklotz, 169 Motzklotz [DE: Namen aus Kampfdatensaetzen, Lernaufnahme
    -- 20261115_163609]; 170 = weiterer Core [US-Tabelle, Hypothese].
    HUNT_CORES = true,
    HUNT_CORE_IDS = {167,168,169,170},
    HUNT_CORE_IDS_SET = {[167]=true,[168]=true,[169]=true,[170]=true},
    HUNT_CORE_MAX_STEPS = 90,      -- auch weiter entfernte Klotzgegner anlaufen
    HUNT_CORE_MAX_MOVES_TARGET = 70,
    HUNT_CORE_MAX_MOVES_FLOOR = 250,
    HUNT_CORE_NEVER_GIVE_UP = 4,   -- 02.12.: Kloetze so nahe (Manhattan) nie wegen Zugzahl aufgeben
    HUNT_CORE_PARTY = 0.50,        -- niemand K.O., Gruppe mindestens 50 % ...
    HUNT_CORE_MEMBER = 0.30,       -- ... jedes Mitglied mindestens 30 %
    -- 15.11. Raeummodus (Nutzerwunsch, Strategie): bis zu dieser echten Dungeon-Etage jede
    -- erreichbare Truhe oeffnen und jeden erreichbaren Gegner bekaempfen, danach normaler Abstieg.
    -- 0 oder false = aus (Verhalten wie zuvor: Truhen-Fruehphase bis 15, Jagd bis HUNT_UNTIL_FLOOR).
    -- Gesundheitsgrenzen HUNT_PARTY/HUNT_MEMBER und die Truhen-Gesundheitsgrenzen gelten weiter.
    -- 29.11. Versuch "weniger kaempfen" [Nutzer + Speedrun-Tafeln]: Raeummodus nur bis Etage 10 (vorher 20,
    -- ~100 Kaempfe bis Etage 20). Danach Jagd auf gewoehnliche Gegner nur, wenn die Gruppe unter dem
    -- Stufenziel liegt (LEVEL_TARGETS); Kerne und Farmziele wie bisher.
    -- 29.11. [Nutzer]: Raeummodus aus; Truhen ab Etage 5 normal sammeln, sonst weiter (vorher 10).
    CLEAR_UNTIL_FLOOR = false,
    -- Stufenziele [Speedrun-Tafeln]: >=10 bis Etage 20, >=18 auf 40, >=22 auf 43; Endgegner mit 29.
    -- Linear zwischen den Punkten; Vergleich mit der niedrigsten Stufe der lebenden Gruppe.
    -- 29.11. [Nutzer]: aus (false) - Stufe kommt aus Kloetzen. Alte Werte:
    -- {{floor=1,level=1},{floor=20,level=10},{floor=40,level=18},{floor=43,level=22},{floor=99,level=29}}
    LEVEL_TARGETS = false,
    -- 29.11. [Nutzer + Community-Video]: Etage 1..n nur "Kram" - keine gewoehnlichen Truhen; blaue Truhen,
    -- fehlende Prioritaetszauber/-items (Todeswaffen, Gotteshand) und Notfall-Nachschub weiter. false = aus.
    CHEST_SKIP_UNTIL_FLOOR = 4,
    CLEAR_HUNT_MAX_STEPS = 400,
    CLEAR_HUNT_MAX_MOVES_TARGET = 70,
    CLEAR_HUNT_MAX_MOVES_FLOOR = 900,
    HUNT_FROM_BEHIND = true,
    -- 29.11. [DE Testraum 203632]: Die Kontaktklasse nutzt Maxims Blick VOR dem letzten Schritt
    -- (Abbiegen auf den Gegner = seitlich = hoechstens 3F). Gerader Anlauf: die letzten zwei Schritte in
    -- dieselbe Richtung. Bis zum Testraum-Beleg aus (false); der Testraum schaltet es je Strategie.
    HUNT_STRAIGHT = false,
    -- 29.11. [Nutzer, DE-Aufnahme 220224: 6/6 Erstschlaege gegen Hydras]: "Lauern" fuer Muster 0B
    -- (Sequenz 0-0-1: zwei unserer Aktionen steht der Gegner, bei der dritten geht er; R-Drehen zaehlt nicht).
    -- Abstand >=2 halten, auf der Stelle schlagen; erst wenn er gerade gezogen hat und wir ihm mit hoechstens
    -- 3 Aktionen (Schritte + Hineinlaufen) gerade in den Ruecken laufen koennen: los. Bis Testraum-Beleg aus.
    HUNT_STALK = false,
    -- 29.11. [Nutzer]: "wenn der Bot es oefter als 10 mal versucht hat oder laenger als zwei Minuten":
    -- dann normal angreifen (gerader Anlauf, notfalls von der Seite). Versuch = ein beobachteter Zug des Ziels.
    HUNT_STALK_MAX_TRIES = 30, -- [DE Testraum 231122]: 10 Zuege (~9 s) war zu knapp
    HUNT_STALK_MAX_FRAMES = 7200, -- 2 Minuten bei 60 Bildern/s
    HUNT_STRAIGHT_EXTRA = 6,   -- Umweg fuer den geraden Anlauf hoechstens so viele Schritte
    HUNT_BEHIND_EXTRA = 6,     -- Umweg zum Feld hinter dem Gegner hoechstens so viele Schritte
    -- 28.11. [Nutzer + Messung Lauf 113656: Jagd = 46 % der Schritte, 135 Zielwechsel/117 Kaempfe]:
    -- Solange ein Truhenziel besteht, normale Gegner nur "am Weg": Weg zum Gegner + Gegner->Truhe
    -- hoechstens HUNT_ON_WAY_EXTRA Schritte laenger als der direkte Truhenweg. Ohne Truhenziel wie
    -- bisher (Raeummodus: naechster zuerst). Kloetze (Cores) unveraendert. nil = aus.
    HUNT_ON_WAY_EXTRA = 8,
    HUNT_STICKY = 3,           -- bisheriges Jagdziel gilt beim Vergleich so viele Schritte naeher
    HEAL_PARTY_THRESHOLD = 0.60,
    HEAL_CRITICAL_THRESHOLD = 0.35,
    HEAL_TARGET_FRACTION = 0.75,
    -- 22.11. [Nutzer]: Zauber-Ziel 90 %, mit Heilzauber alle voll (FULL_HEAL_FROM_FLOOR=1).
    -- Die Schwellen oben (60 % / 35 % -> 75 %) gelten nur noch fuer KP-Traenke.
    SPELL_TARGET_FRACTION = 0.90,
    POTION_NO_SPELL_THRESHOLD = 0.90, -- 24.11.: ohne Heilzauber in der Gruppe; nil = aus
    MIRACLE_MP_BELOW = 0.20,          -- 05.12. [Nutzer]: Heilsirup fuellt MP eines Heilkundigen unter 20 % auf ...
    MIRACLE_MP_MIN_STOCK = 4,         -- ... wenn mindestens so viele im Beutel sind (Rest bleibt zum Beleben)
    MIRACLE_HEAL_BELOW = 0.25,        -- 24.11.: Heilsirup auf Lebende unter 25 %, wenn nichts anderes heilt
    KRAFTWASSER_MIN_MISSING = 30,     -- 25.11.: Kraftwasser nur bei >= 30 fehlenden KP (oder kritisch)
    -- 15.11. [Strategie, Nutzerwunsch]: ab dieser echten Hoehlenetage nach jedem Kampf alle
    -- per Heilzauber voll heilen (Strong/Staerker/Champion, kein Valor; Rally-Reserve bleibt).
    -- Ein MP-Item dafuer nur, wenn kein Heiler mehr MP fuer den billigsten Heilzauber hat.
    -- nil schaltet ab. Braucht eine bekannte Startetage (Header oder START_DUNGEON_FLOOR).
    FULL_HEAL_FROM_FLOOR = 1,
    -- 25.11. [Nutzer + Kampfdaten 20.-25.11., 3.479 Kaempfe]: Heilzauber fuellen erst auf, wenn eine Figur
    -- unter diese Schwelle faellt. Ableitung: 1,5 x groesster Einzeltreffer (99-%-Wert, Anteil an den
    -- Max-KP der Figur) + 10 % Reserve, mindestens 50 %, hoechstens 95 %. 99-%-Werte: Etage 1-10: 20-26 %,
    -- 11-15: 24 % (aber 2 % Kaempfe mit Gefallenen -> 60 %), 16-20: 39 %, 21-25: 55 %, ab 26: 58-100 %.
    -- Notfaelle (kritisch / Gruppe unter 60 %) heilen unabhaengig davon sofort.
    SPELL_TOPOFF_BELOW = {{upto=10,below=0.50},{upto=15,below=0.60},{upto=20,below=0.70},
        {upto=25,below=0.90},{upto=999,below=0.95}},
    RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',
    -- 19.11. Zeitmessung je Etage (Ereignis perf_floor): nur Messung, kein anderes Verhalten.
    PERF_LOG = true,
    -- 19.11. KANTENWAENDE [DE gemessen, Nutzerhinweis]: 10/20/30 sind BEGEHBARE Felder mit Wand an
    -- einer Kante: Bit 10 = Wand an der Oberkante, Bit 20 = Wand an der linken Kante (30 = beide).
    -- Rechte/untere Raumwand = linke/obere Kante des Nachbarfeldes. Beleg: 80 Aufnahmen,
    -- Maxim 61.664 Raumschritte / 0 Widersprueche, Gegner 44.701 / 1; offline auf 789
    -- Etagenabbildern Treppe 788/789 und Truhen 3047/3048 erreichbar, kein Auslaufen ins Leere.
    -- Tueren (erkannte Spuren/Portale): senkrecht trotz Oberkante passierbar (wie bisher).
    -- false = altes Modell (10/20/30 als Wand mit Sonderregeln).
    EDGE_WALLS = true,
    -- 19.11. Kampf-Recorder + Gefahrengedaechtnis (lufia_battle_log.lua): je Kampf Gegnerarten,
    -- Gruppenschaden, Flaechenangriffe, groesster Treffer -> Ereignis battle_summary und Datei
    -- gegner_gefahr.txt (ueber Laeufe hinweg). [Strategie] Ab DANGER_MIN_BATTLES Kaempfen je Art:
    -- gefaehrliche Feldgegner weiter umgehen und nicht jagen (Kloetze ausgenommen).
    BATTLE_LOG = true,
    DANGER_AVOID = true,
    DANGER_MIN_BATTLES = 3,
    DANGER_AVOID_LOSS = 0.20,   -- erwarteter Gruppenschaden des Trupps >= 20 % der Max-KP ...
    DANGER_HP_SHARE = 0.50,     -- ... oder >= 50 % der aktuell vorhandenen Gruppen-KP
    -- 22.11. [Nutzer]: tödliche Trupps nie selbst anlaufen. Toedlich = erwarteter Gruppenschaden
    -- >= DANGER_DEADLY_LOSS oder eine Art mit Niederlagenquote >= DANGER_DEADLY_WIPES (je mind.
    -- DANGER_MIN_BATTLES Kaempfe). Anlass: 3 von 7 Laeufen am 22.11. starben an 4x Gigatruhe
    -- (Gedaechtnis: 5 Kaempfe, 4 Niederlagen). Vor dem Schritt neben so einen Trupp: Kante kurz
    -- sperren, einmal schwingen, neu planen; hoechstens DEADLY_GUARD_LIMIT Mal je Etage.
    DEADLY_GUARD = true,
    DANGER_DEADLY_LOSS = 0.45,
    -- 29.11. [Speedrun-Tafeln, DE-Arten ueber ROM-Werte zugeordnet]: "Avoid" -> wie toedlich (meiden/fliehen):
    -- Todesrufer 187 (Dark Sum'ner), Glanzdrachen 162, Golddrachen 163.
    AVOID_SPECIES = {[187]=true,[162]=true,[163]=true},
    -- "be careful / take care" -> wie gefaehrlich (ein Feld mehr Abstand, nicht jagen): Wispy 35, Klatscher 26,
    -- Chaosbiene 78, Gruselfliege 79, Powerstachel 80, Panzerbiene 81, Ammonia 93, Piranos 94, Meuchler 179,
    -- Ninja 178, Glotzer 185, Goldgolem 149, Eisdrachen 156, Orky 154, Erzunhold 23.
    CAREFUL_SPECIES = {[35]=true,[26]=true,[78]=true,[79]=true,[80]=true,[81]=true,[93]=true,[94]=true,
        [179]=true,[178]=true,[185]=true,[149]=true,[156]=true,[154]=true,[23]=true,
        -- 30.11. [Video-Tafel 71-80]: "Always back-attack Genies" -> Genies 14-17 nicht frontal (wie gefaehrlich).
        [14]=true,[15]=true,[16]=true,[17]=true,
        -- 01.12. [AC Reference enemies.htm, Aktionen]: Fiend 22 (Perish 14 %, 51-53), Seirein 32 (Verwirrung/Schlaf,
        -- 52-54), Thunderbeast 36 (Thunderstorm 450), Venus Fly 105 / Moray Vine 106 (Verwirrung/Koma), Black
        -- Dragon 160 (Destroy 24 %, 60-73), Ice Roge 173 (Destroy 18 %, 74-86).
        [22]=true,[32]=true,[36]=true,[105]=true,[106]=true,[160]=true,[173]=true,
        -- 02.12. [DE-Lauf 085120, Etage 7: 4x Mimic von der Seite, Gruppe tot]: Mimic 171 (Etage 7-9).
        [171]=true},
    DANGER_DEADLY_WIPES = 0.30,
    DEADLY_GUARD_LIMIT = 40,
    -- 26.11. [Nutzer, Lauf 134433 Etage 31]: Ein toedlicher Trupp stand im einzigen Gang; 14x Ausweichen,
    -- dann Schleifenschutz-Abbruch. Aufgeben ist falsch: nach so vielen Ausweich-Versuchen am selben
    -- Trupp (je Etage) wird er nicht mehr gemieden - der Bot geht weiter und kaempft notfalls.
    DEADLY_GUARD_PER_GROUP = 5,
    -- 26.11. [Nutzer]: Vor toedlichen Trupps (z. B. Gigatruhe) im Kampf fliehen. Runde 1: Startmenue,
    -- Unten halten + A. Ab Runde 2 steht das Befehlsrad der ersten Figur offen: B zurueck ins
    -- Startmenue, dann Unten halten + A [Nutzer, DE]. Hoechstens FLEE_MAX_TRIES je Kampf und
    -- FLEE_MAX_PER_FLOOR erfolgreiche Fluchten je Etage, danach wird gekaempft.
    FLEE_DEADLY = true,
    FLEE_MAX_TRIES = 3,
    -- 05.12. [Nutzer]: ab FLEE_LONELY_FROM leben nur noch Guy und/oder Dekar -> fliehen (B am Rad der ersten Eingabe,
    -- Unten halten + A), danach beleben/heilen und neu versuchen; allein oder zu zweit haben sie kaum eine Chance.
    -- Unabhaengig von FLEE_DEADLY.
    FLEE_LONELY = true,
    FLEE_LONELY_FROM = 60,
    -- 05.12. [Nutzer]: ab Etage FLEE_IMMUNE_FROM (Spielzaehlung = RAM 7F:E696) vor Trupps mit Sofort-Tod-immunen Arten
    -- (Hoellenbote, Nosferato, Hades, Geisterkahn; Kloetze ausgenommen) fliehen und sie danach umgehen - nur mit
    -- mindestens 2 angelegten Todeswaffen (darauf beruhen die Regeln fuer die tiefen Etagen). Aussichtslos (Flucht
    -- misslungen, derselbe Trupp an derselben Stelle, kein Wegkommen, Fluchtgrenze) -> alles raushauen (allout).
    FLEE_IMMUNE = true,
    FLEE_IMMUNE_FROM = 68,
    FLEE_IMMUNE_MAX_PER_FLOOR = 4,
    FLEE_IMMUNE_BAN = 200,     -- danach diesen Trupp so viele Aktionen nicht mehr anlaufen
    -- 06.12. [Nutzer]: spaetestens beim dritten Kampf gegen denselben Trupp (Feld-Slot) auf der Etage
    -- alles raushauen und nicht mehr fliehen (Toedlich-/Immun-Flucht; die Rettungsflucht Guy/Dekar bleibt).
    ALLOUT_AFTER_FIGHTS = 2,
    FLEE_MAX_PER_FLOOR = 3,
    FLEE_B_SETTLE = 30,
    -- 26.11. [DE, Lauf 173118 Etage 39, 3x Hysterior]: Die Flucht gelang jedes Mal, dauerte aber ~1000
    -- Frames (schnellere Gegner greifen vorher an). Auf Kampfende oder neues Befehlsrad warten.
    FLEE_RESOLVE_MAX = 2400,
    -- [Nutzer]: nach der Flucht erst ein paar Schritte weg vom Trupp, dann heilen - sonst sofort
    -- wieder Kontakt (Schleife). Fluchtkontakte zaehlen nicht fuer ATTACK_MAX_SAME_EDGE.
    FLEE_RETREAT_STEPS = 5,
    -- 02.12. [Nutzer]: nach gelungener Flucht ist die erste Bewegung frei (der Trupp zieht dabei nicht).
    -- Mindestens FLEE_RETREAT_MIN Schritte weg (nie neben einen Gegner, kein Gras, keine Treppe), weiter bis
    -- kein Gegner naeher als FLEE_RETREAT_SAFE steht (hoechstens FLEE_RETREAT_STEPS), dann Menue/Heilen.
    FLEE_RETREAT_MIN = 3,
    FLEE_RETREAT_SAFE = 3,
    DEADLY_ROUTE_PENALTY = 60,
    -- 02.12. [Nutzer: "wie die Speedrunner kaum kaempfen" + Raeume mit vielen Truhen meiden]: Schatzraeume
    -- (lufia_loot.treasure_rooms, Einstellungen in lufia_loot_values.treasure_room) - Truhen dort nur fuer
    -- Unverzichtbares, keine Jagd dort, Wege hindurch kosten TREASURE_ROOM_ROUTE_PENALTY Schritte extra
    -- (gilt nicht, wenn das Ziel selbst im Raum liegt, z. B. die Treppe).
    TREASURE_ROOM_AVOID = true,
    TREASURE_ROOM_ROUTE_PENALTY = 40,
    -- 02.12. [Nutzer: "vermeiden, dass zwei Gegner ihn beruehren"; DE-Laeufe 30.11.-02.12.: Kaempfe hoechstens 2
    -- Schritte nach dem vorigen = 15 % aller Kaempfe, aber 9 von 18 Niederlagen]. Fuehrt der naechste Schritt
    -- neben/in einen Trupp und steht ein zweiter hoechstens MULTI_GUARD_RANGE Felder von diesem Feld entfernt:
    -- nicht gehen (Kante kurz sperren, ggf. einmal schwingen, neu planen). Kein Jagdziel mit einem zweiten Trupp
    -- in dieser Naehe. Je Trupp MULTI_GUARD_PER_GROUP, je Etage MULTI_GUARD_LIMIT Mal - danach wie bisher.
    MULTI_GUARD = true,
    MULTI_GUARD_RANGE = 3,
    MULTI_GUARD_PER_GROUP = 5,
    MULTI_GUARD_LIMIT = 40,
    -- 02.12. [Nutzer: "Bewegungsmuster kennen und grob vorhersagen; einzelnen Gegnern sicher ausweichen oder relativ gut
    -- einen Kampf von hinten beginnen"]. lufia_enemy_motion.lua sagt je Muster die naechsten Zuege voraus (DE 199.866
    -- Schritte: vorhergesagte Kontaktrate je Muster ~ gemessene). Steht ein Gegner hoechstens DODGE_TRIGGER (Chebyshev)
    -- entfernt, werden alle Aktionsfolgen der Laenge DODGE_H (4 Schritte + Schlag/Warten) bewertet: Kampfkosten
    -- DODGE_COST je Kontakt + DODGE_BAD_W x Ueberraschungsgrad (Blicktabelle 7F..80), minus DODGE_PROGRESS_W je Schritt
    -- naeher am Ziel. Jagdziel: Kontakt erwuenscht (DODGE_WANT_COST), am liebsten von hinten. Weicht nur ab, wenn der
    -- geplante Schritt mindestens DODGE_MIN_RISK Kontaktgefahr hat und die Alternative um DODGE_MARGIN besser ist.
    -- 05.12. [Nutzerplan Schritt 2] Gemeinsame Gegner-Skript-VM (lufia_enemy_vm.lua) NUR BEOBACHTEND: Steht ein
    -- Gegner hoechstens EVM_RANGE entfernt, rechnet die VM die naechste Aktion vorher und prueft sie danach
    -- (Rueckblick bis EVM_K Aktionen). Ergebnis als Ereignisse evm_floor / evm_miss / evm_unknown, Zeit im
    -- Leistungsprotokoll (evm). Entscheidungen des Bots bleiben unveraendert.
    EVM_LOG = true,
    EVM_RANGE = 7,
    EVM_K = 6,
    EVM_MISS_PER_FLOOR = 8,
    -- 05.12. [Nutzer: "Ausweichen viel praeziser machen"] Ausweichen mit der exakten VM statt des Wahrscheinlichkeits-
    -- modells (Rueckfall auf lufia_enemy_motion.lua, wenn die VM fehlt). Steht ein wacher Gegner (oder das
    -- Erscheinungsziel eines verschwundenen) hoechstens DODGE_VM_TRIGGER entfernt, werden alle Folgen aus 4 Schritten
    -- und Schlag/Warten ueber DODGE_VM_H Aktionen exakt durchgerechnet (Gemessen offline: H=4 ~70 ms bei 12 wachen
    -- Gegnern, H=5 ~0,5 s). Abweichen nur, wenn die Alternative um DODGE_VM_MARGIN besser ist (1 Schritt Fortschritt =
    -- DODGE_PROGRESS_W). Sagt die VM fuer den gewaehlten Schritt keinen Kampf voraus, sperren ihn Toedlich-/Zwei-Trupp-
    -- Wache nicht mehr (die rechnen mit Standbild-Lagen).
    DODGE_VM = true,
    DODGE_VM_H = 4,
    DODGE_VM_HUNT_H = 5,
    DODGE_VM_TRIGGER = 6,
    DODGE_VM_MARGIN = 0.2,
    DODGE_VM_MAX_NODES = 1500,
    DODGE_VM_UNSURE = 0.5,
    DODGE_VM_NEAR2 = 0.3,      -- je wachem Gegner <= 2 Felder am Ende der Folge (Abstand halten)
    DODGE_VM_NEAR3 = 0.1,      -- ... <= 3 Felder
    DODGE_VM_LIMIT = 400,      -- Ausweichschritte je Etage
    DODGE_VM_NO_PROGRESS = 6,  -- Ausweichschritte ohne neuen Bestabstand zum Ziel, dann: Gegner im Weg
    -- 05.12. [Nutzer, Serie F1 Lauf 3 Etage 91: Erstschlag-Anlauf von der Toedlich-Wache 10x gesperrt -> ueberrascht ->
    -- Tod. "Drei Methoden: a) ausweichen, b) von hinten angreifen, c) reinlaufen und kaempfen, moeglichst nicht
    -- ueberrascht"]. Stufen nach Aktionen ohne Fortschritt (N = DODGE_VM_NO_PROGRESS):
    --   a) bis N: ausweichen ohne Kampf; bis N+DODGE_VM_DETOUR: Kante zum Gegner sperren -> Weg aussen herum;
    --   b) bis 2N Erstschlag von hinten (7F), bis 3N auch halb von hinten (3F); ein begonnener Anlauf wird
    --      durchgezogen, solange die VM ihn noch fuer moeglich haelt;
    --   c) danach: kaempfen, dabei die guenstigste Kontaktklasse waehlen (hoechstens N Schritte Umweg/Warten).
    -- Unvermeidbar (jede Folge fuehrt in einen Kampf) oder Gegner steht still (DODGE_VM_STILL Entscheidungen): sofort b.
    DODGE_VM_DETOUR = 3,
    DODGE_VM_STILL = 4,
    DODGE_VM_COMMIT_MAX = 12,  -- hoechstens so viele Schritte je begonnenem Anlauf
    DODGE_VM_COMMIT_SLACK = 3, -- Anlauf verloren, wenn er so viele Schritte laenger dauert als geplant
    DODGE_VM_ENGAGE_BAN = 40,  -- nach abgebrochenem Anlauf diesen Gegner so viele Aktionen nicht mehr anlaufen
    DODGE_VM_FORCE_C = 15,     -- nach Schleifenschutz so viele Aktionen direkt Stufe c (kein Ausweichen/Anlauf)
    -- 05.12. [Nutzer, Regeln nach Serie 3]: allen Gegnern ausweichen (ausser Jagdzielen); Stufe b sofort nur, wenn ein
    -- Gegner den einzigen Weg versperrt oder Maxim eingekesselt ist, sonst erst nach PATIENCE*N Entscheidungen ohne Fortschritt.
    DODGE_VM_PATIENCE = 4,
    -- 05.12. Serie 4: 40 von 65 Stufe-c-Kaempfen folgten auf den Schleifenschutz (Pendeln beim Ausweichen erzwang
    -- nach 6 Feldwechseln Stufe c, bevor Stufe b einen Erstschlag versuchen konnte). Waehrend die VM ausweicht (letzte
    -- Ausweich-Entscheidung hoechstens DODGE_VM_GUARD_GAP Aktionen her) und ihre Stufen noch nicht ausgeschoepft
    -- sind, greift der Schleifenschutz nicht ein - die Stufenzaehler beenden das Hin und Her sicher.
    DODGE_VM_GUARD_GAP = 4,
    DODGE_VM_GUARD_SKIPS_MAX = 150, -- je Etage hoechstens so oft (Absicherung bei staendig wechselnden Zielen)
    -- Greift er doch: hoechstens so oft sicher warten (Warten ist fuer ihn kein Feldwechsel), dann hineinlaufen.
    DODGE_VM_FORCED_WAITS = 8,
    -- Toedlich-/Zwei-Trupp-Wache (Standbild-Regeln von vor der Vorhersage) bei aktiver VM aus [Nutzer 05.12.:
    -- "das toedlicher-Trupp-Zeug sind Altlasten"]. Ohne VM (Rueckfall) gelten sie weiter.
    VM_REPLACES_GUARDS = true,
    HUNT_PAUSE_AFTER_LOOP = 30, -- Schleifenschutz pausiert die Jagd nur so viele Aktionen (statt fuer die Etage)
    HUNT_PAUSES_MAX = 3,        -- danach Jagd fuer die Etage aus
    -- 05.12. [Nutzer: "Kaempfe moeglichst von hinten beginnen", optional] Jagdziele (Kloetze, Hydras, Krebse) werden
    -- nur im geraden Anlauf in den Ruecken angegriffen (Klasse 7F = sicherer Erstschlag [US-Decomp 7F:F8A1; DE
    -- 220224: 6/6 Erstschlaege]), nach FIRST_STRIKE_PATIENCE Jagdzuegen auch halb von der Seite (3F, 50 %).
    -- Unvermeidbare Kaempfe: Kontaktklasse wird staerker gewichtet. Steht ein Gegner wirklich im Weg (Ausweichen
    -- bringt keinen Fortschritt mehr), greift Maxim ihn entschlossen an - moeglichst von hinten.
    FIRST_STRIKE = true,
    FIRST_STRIKE_PATIENCE = 20,
    FIRST_STRIKE_BAD_W = 4.0,
    -- 05.12. [Nutzer: Hydrasteine/Krebssteine farmen] Farmziele (HUNT_DROP_TARGETS) auch im Tiefenmodus jagen
    -- (Hydras weiter nur unter FARM_STRICT-Bedingungen: Eiszauber, 2 Todeswaffen, volle KP).
    FARM_IN_DEEP = true,
    DODGE = true,
    DODGE_TRIGGER = 4,
    DODGE_RANGE = 7,
    DODGE_H = 3,
    DODGE_COST = 1.0,
    DODGE_BAD_W = 2.0,
    DODGE_WANT_COST = -1.5,
    DODGE_PROGRESS_W = 0.15,
    DODGE_WAIT_COST = 0.05,
    DODGE_MIN_RISK = 0.10,
    DODGE_MARGIN = 0.15,
    DODGE_LIMIT = 80,     -- je Etage
    DODGE_PER_TILE = 2,   -- je Feld und Etage (Pendelschutz; 4 loeste den Schleifenschutz aus)
    -- 02.12. [DE Session 180637 E3, Wandlaeufer 31 im Gang]: Ausweichschritte ohne neuen Bestabstand zum Ziel
    -- hoechstens so oft, danach durchgehen; meldet der Schleifenschutz Pendeln, ruht das Ausweichen so viele Aktionen.
    DODGE_NO_PROGRESS = 3,
    DODGE_PAUSE_AFTER_LOOP = 30,
    -- 02.12. [Nutzer]: Tiefenmodus ab Etage 70 - "jeder Kampf koennte unser Ende bedeuten". Jeder Trupp gilt
    -- als toedlich (Umweg, Kantensperre, Flucht im Kampf), keine Jagd, Truhen nur ohne Gegner am Weg
    -- (lufia_loot_values deep), schaerferes Ausweichen (DEEP_DODGE_*). false = aus.
    -- 02.12. [Nutzer]: "Tiefenmodus sollte immer gelten, sobald wir die noetige Ausruestung gefunden haben.
    -- Level des Kapselmonsters ist dabei egal." -> 'ausruestung' = Checkliste (lufia_loot_values) ohne Kapsel
    -- (DEEP_NEEDS); eine Zahl = ab dieser Etage.
    DEEP_FROM = 'ausruestung',
    DEEP_NEEDS = {'dekarschwert','todeswaffe','finisher'}, -- 03.12.: Go-Modus-Blatt (+ Todeswaffe fuer den Weg)
    DEEP_FLEE_MAX_PER_FLOOR = 10,
    FLEE_REPEAT_FIGHT = true,  -- 02.12.: zweiter Kontakt mit demselben Trupp an derselben Stelle -> kaempfen
    FLEE_ONLY_KILLERS = true, KILLER_WIPES = 0.25, KILLER_MIN_BATTLES = 8, -- 03.12. [Nutzer]: sonst angreifen
    FLEE_REPEAT_MAX_WIPES = 0.15, -- 03.12.: ... aber nur, wenn keine Art des Trupps so oft gewonnen hat (Gedaechtnis)
    STUCK_WATCH = true, STUCK_WATCH_LOOSEN = 250, STUCK_WATCH_STOP = 600, -- 03.12.: Fortschritts-Waechter
    HUNT_CORE_ROOM_CHECK_FROM = 58, -- 02.12. [Nutzer]: Kloetze im Schatzraum erst ab hier abwaegen
    DEEP_DODGE = {TRIGGER=5,MIN_RISK=0.05,MARGIN=0.05,COST=3.0,PROGRESS_W=0.10,LIMIT=200},
    STAIR_RANDOM_PAUSE = 10,   -- 26.11.: 1..n Frames Zufallspause vor dem Treppenschritt; false = aus -- 26.11.: Umweg um toedliche Trupps bis zu so vielen Schritten bevorzugen
    -- 19.11. [Strategie, Nutzer zugestimmt]: kein Heiltrank (IDs 2-4) und kein bezahlbarer
    -- Heilzauber bei einem Lebenden UND Gruppe angeschlagen -> keine Truhen/Jagd, direkt zur Treppe.
    -- Anlass: Episode 3 vom 19.11. (Etage 20, Traenke leer, mit 1 und 10 KP weiter zur Truhe).
    -- 24.11. [Nutzer]: Notmodus aus. Er sperrte Truhen (einzige Nachschubquelle) und Jagd, waehrend
    -- Heilmittel im Beutel lagen (Lauf 210046, Etage 8-11). Spaeter evtl. eigener Boss-Sprint ab Etage ~90.
    LOW_RESOURCE_RUSH = false,
    -- 19.11. [Nutzer]: nur im echten Ausnahmefall - ganz ohne Risiko kommt man aus der Lage nicht heraus.
    LOW_RESOURCE_PARTY = 0.35,  -- Gesamt-KP der Lebenden unter 35 % ...
    LOW_RESOURCE_MEMBER = 0.15, -- ... oder ein Lebender unter 15 % ...
    LOW_RESOURCE_DOWN_PARTY = 0.50, -- ... oder jemand K.O. (ohne Belebung) und Gesamt-KP unter 50 %
    -- 19.11. Schwingen ins Leere (B) [Nutzer: Speedrun-Beobachtung; 22.11. Nutzer: gesichert]: Gegner ziehen,
    -- Maxim bleibt stehen. Bei belegter Kante zuerst schwingen statt Ausweichschritt. Wirkung wird
    -- je Schwung an den Gegnerpositionen gemessen; bewegt sich nach SWING_PROBE Schwuengen mit
    -- sichtbaren Gegnern nie etwas, schaltet sich nur das Schwingen ab (swing_disabled).
    SWING_WAIT = true,
    SWING_TRIES = 3,        -- Schwuenge je Blockade, bevor der Ausweichschritt kommt
    SWING_LIMIT = 24,       -- je Etage
    SWING_PROBE = 8,


    -- Startet direkt aus der AKTUELLEN voll geladenen Etage.
    -- KEIN savestate.loadslot und KEIN automatischer Neustart.
}

-- 18.11. Episodenbetrieb (lufia_rl_episoden.lua setzt LUFIA_EPISODE vor dem Laden). Ohne diese
-- Tabelle verhaelt sich der Bot wie bisher. Kein Ergebnisfenster-Halt, Ereignisse an den Starter.
local EPISODE=rawget(_G,'LUFIA_EPISODE')
if type(EPISODE)~='table' then EPISODE=nil end
if EPISODE then CFG.KEEP_RESULT_WINDOW=false end
-- 02.12. [Nutzer]: Einstellungsfenster (Einstellungen.pyw) schreibt einstellungen.txt (SCHLUESSEL=wert je Zeile).
-- Gilt nur im Episodenbetrieb und nur fuer die Schalter in SETTINGS_KEYS; Testraum-Vorgaben gehen danach vor.
local SETTINGS_KEYS={DODGE=true,DODGE_VM=true,FIRST_STRIKE=true,FARM_IN_DEEP=true,
    AUTO_HUNT=true,HUNT_CORES=true,TREASURE_ROOM_AVOID=true,MULTI_GUARD=true,
    DEEP_FROM=true,FLEE_DEADLY=true,DEADLY_GUARD=true,AUTO_CAPSULE_FEED=true,AUTO_LOOT=true}
local USER_SETTINGS={label='Standard',applied={}}
if EPISODE then
    local path=SCRIPT_DIR..'einstellungen.txt'
    local f=io.open(path,'r') or io.open(legacy_path(path),'r')
    if f then
        for line in f:lines() do
            local k,v=line:match('^%s*([%w_]+)%s*=%s*(.-)%s*$')
            if k=='LABEL' then USER_SETTINGS.label=v
            elseif k and SETTINGS_KEYS[k] then
                local val
                if v=='true' then val=true elseif v=='false' then val=false
                elseif k=='DEEP_FROM' and v=='ausruestung' then val=v else val=tonumber(v) end
                if val~=nil then CFG[k]=val;USER_SETTINGS.applied[#USER_SETTINGS.applied+1]=k..'='..tostring(val) end
            end
        end
        f:close()
    end
end
-- 29.11. Erstschlag-Testraum (lufia_erstschlag_testraum.lua setzt LUFIA_TESTRAUM vor dem Laden) [Nutzer]:
-- jeden Gegner anlaufen, bei Kampfbeginn Eroeffnung messen und den Speicherstand neu laden (kein Kampf,
-- keine Truhen, keine Treppe, keine Speicherstaende). Ohne die Tabelle: keinerlei Wirkung.
local TESTRAUM=rawget(_G,'LUFIA_TESTRAUM')
if type(TESTRAUM)~='table' then TESTRAUM=nil end
if TESTRAUM then
    CFG.KEEP_RESULT_WINDOW=false;CFG.AUTO_HEAL=false;CFG.AUTO_EQUIP=false;CFG.AUTO_FORMATION=false
    -- 29.11. [Nutzer]: keine Menueaktionen im Testraum (der Bot fuetterte zuerst die Kapselmonster).
    CFG.AUTO_CAPSULE_FEED=false;CFG.AUTO_CURSE_LIFT=false;CFG.AUTO_CURE_POISON=false;CFG.AUTO_STAT_ITEMS=false
    CFG.AUTO_HEAL_TILE=false;CFG.AUTO_ACCESSORIES=false;CFG.AUTO_MP_ITEMS=false;CFG.AUTO_FIELD_SPELLS=false
    CFG.CHECKPOINT_FROM=false;CFG.RUN_RECORD=false;CFG.AUTO_HUNT=true
    CFG.CLEAR_UNTIL_FLOOR=999;CFG.HUNT_UNTIL_FLOOR=999
    CFG.CLEAR_HUNT_MAX_MOVES_FLOOR=1e9;CFG.HUNT_MAX_MOVES_FLOOR=1e9;CFG.HUNT_CORE_MAX_MOVES_FLOOR=1e9
    CFG.CLEAR_HUNT_MAX_MOVES_TARGET=200;CFG.HUNT_BEHIND_EXTRA=12
    local st=TESTRAUM.strategy or 'direkt'
    CFG.HUNT_FROM_BEHIND=(st=='hinten' or st=='hinten_schlagen' or st=='gerade_hinten')
    CFG.HUNT_STRAIGHT=(st=='gerade' or st=='gerade_hinten')
    CFG.HUNT_STALK=(st=='lauern')
    if st=='lauern' then CFG.HUNT_FROM_BEHIND=true;CFG.HUNT_STRAIGHT=true end
end

local W, H = 96, 84
local DIRS = {
    {name='Up',dx=0,dy=-1}, {name='Right',dx=1,dy=0},
    {name='Down',dx=0,dy=1}, {name='Left',dx=-1,dy=0},
}
local function r(a) return memory.read_u8(a, 'WRAM') end
local function pos() return r(0x06BA),r(0x06E2) end
local function stairs() return r(0x1E6AB),r(0x1E6AC) end
local function spawn() return r(0x1E6A9),r(0x1E6AA) end
local function battle() return r(0x0A13)==0xFF end
local function field_input_blocked()
    -- US item-message routine sets actor flag 01 for its input wait, then clears it.
    -- Text flags/service bank alone can still look like the normal field here.
    return not battle() and (r(0x006A)~=0x83 or r(0x0562)~=0 or r(0x0622)%2==1)
end
local function valid(x,y) return x>=0 and x<W and y>=0 and y<H end
local function tile(x,y)
    if not valid(x,y) then return nil end
    return r(0x4000 + y*W + x)
end
local function key(x,y) return y*W+x end
local function log(s)
    if console and console.log then console.log('[AHNENBOT] '..s) else print('[AHNENBOT] '..s) end
end
-- 19.11. Zeitmessung. timed() misst EXKLUSIV: Emulation, Monitor, Overlay und verschachtelte
-- Messbereiche zaehlen jeweils nur in ihrem eigenen Topf.
local prof={clock=os and os.clock or function() return 0 end,t={},n={},excl=0}
local function prof_add(name,dt) prof.t[name]=(prof.t[name] or 0)+dt;prof.n[name]=(prof.n[name] or 0)+1 end
local function timed(name,f,...)
    local t0,e0=prof.clock(),prof.excl
    local res=table.pack(f(...))
    local inner=prof.excl-e0
    local dt=prof.clock()-t0-inner
    prof_add(name,dt)
    prof.excl=e0+inner+dt
    return table.unpack(res,1,res.n)
end
local state={floor=1,actions=0,battles=0,blocked={},edgefails={},failures=0,last='Start',goalx=-1,goaly=-1, doors={},doorlanes={},doorportals={},doorcount=0, lastsig='', bounds=nil, framecount=0, danger_edges={},safety_mode=2, last_move_attempt=nil, last_battle_origin=nil,last_move_from=nil,attack_repeat={},heal_tiles_used={}}
-- 05.12. [Nutzer]: Serienstand fuer den Monitor ("Serie: Lauf 7/10").
if EPISODE then state.series={ep=EPISODE.id,total=EPISODE.total} end
-- 02.12. Echte Dungeon-Etage (state.floor zaehlt ab Skriptstart) und Tiefenmodus (CFG.DEEP_FROM).
local function dungeon_floor_now() return (state.start_dungeon_floor or 1)+state.floor-1 end
local function deep_mode()
    local d=CFG.DEEP_FROM
    if d=='ausruestung' then return state.deep_ready==true end
    return type(d)=='number' and dungeon_floor_now()>=d or false
end
state.soft_blocked={}
state.no_path_recoveries=0
state.no_path_settles=0
state.no_path_sidesteps=0
state.manual_pause=false
state.run_started=os.time()
state.input_epoch=0
local function overlay()
    if not CFG.DISPLAY_OVERLAY then return end
    local x,y=pos();local gx,gy=stairs()
    local current=state.start_dungeon_floor and state.start_dungeon_floor+state.floor-1 or state.floor
    gui.text(4,10,string.format('AHNENHOEHLEN-BOT v1.7.9 | %s %d/%d',
        state.start_dungeon_floor and 'Dungeon' or 'beobachtet',current,state.target_dungeon_floor or CFG.TARGET_FLOOR))
    gui.text(4,24,string.format('Maxim (%d,%d) => Treppe (%d,%d)',x,y,gx,gy))
    gui.text(4,38,string.format('Aktionen %d | Kaempfe %d | Tueren %d',state.actions,state.battles,state.doorcount))
    gui.text(4,52,state.last)
end
local function raw_frame(buttons)
    state.framecount=state.framecount+1
    joypad.set(buttons or {},1)
    local t0=prof.clock()
    overlay()
    local t1=prof.clock()
    if monitor and not monitor_failed then
        local ok,err=pcall(monitor.tick)
        if not ok then
            monitor_failed=true
            log('MONITOR deaktiviert: '..tostring(err))
            pcall(monitor.finish,'Diagnosefehler: '..tostring(err))
        end
    end
    if state.blog and state.blog.active then
        local ok=pcall(state.blog.tick)
        if not ok then state.blog.active=false end
    end
    -- 06.12. Endkampf: Schadenszaehler je Bild (nur lesen).
    if state.boss_meter_tick then
        local ok,err=pcall(state.boss_meter_tick)
        if not ok then state.boss_meter_tick=nil;log('Schadenszaehler aus: '..tostring(err)) end
    end
    local t2=prof.clock()
    emu.frameadvance()
    local t3=prof.clock()
    prof_add('overlay',t1-t0);prof_add('monitor',t2-t1);prof_add('emulator',t3-t2)
    prof.excl=prof.excl+(t3-t0)
end
local function frame(buttons)
    local paused=false
    while state.manual_pause do
        paused=true
        -- 15.11. Lernrekorder: nur beobachten, waehrend der Nutzer selbst spielt.
        if state.learn then
            local ok,err=pcall(state.learn.tick)
            if not ok then state.learn=nil;log('Lernrekorder abgeschaltet: '..tostring(err)) end
        end
        raw_frame({})
    end
    if paused then
        state.input_epoch=state.input_epoch+1
        -- Discard the command planned before a manual takeover.
        raw_frame({})
        return
    end
    raw_frame(buttons)
end
local function idle(n)
    for _=1,n do frame({}) end
end
-- Maximum animation waits remain unchanged while the battle marker is active.
-- Once it clears, further neutral battle frames have no purpose.
local function wait_battle(n)
    for _=1,n do
        if not battle() then return end
        frame({})
    end
end
local function hold(buttons,n)
    local epoch=state.input_epoch
    for _=1,n do
        frame(buttons)
        if state.input_epoch~=epoch then return false end
    end
    return true
end
local function md(x,y,a,b) return math.abs(x-a)+math.abs(y-b) end

-- Zwei Muster im Spiel verifiziert: Durchgang ist die LINKE der zwei Spalten.
-- A: links 20 20 20 20 / rechts 30 20 20 20.
-- B: links 20 20 30 20 / rechts 30 20 20 20.
-- Nur reale Kachelwerte mit dem bekannten Actor-Belegungsbit normalisieren;
-- KEIN allgemeines & 0xFE, weil etwa 03 (Truhe) keine Boden-Kachel ist.
local function basetile(v)
    if v==0x01 then return 0x00 end
    if v==0x11 then return 0x10 end
    if v==0x21 then return 0x20 end
    return v
end
-- 19.11. Kantenwand-Modell (siehe CFG.EDGE_WALLS).
local WALL_BASE={[0x01]=0x00,[0x09]=0x08,[0x11]=0x10,[0x19]=0x18,[0x21]=0x20,[0x29]=0x28,[0x31]=0x30,[0x39]=0x38}
local WALK_BASE={[0x00]=true,[0x08]=true,[0x10]=true,[0x18]=true,[0x20]=true,[0x28]=true,[0x30]=true,[0x38]=true}
local function wallbase(v) if v==nil then return nil end return WALL_BASE[v] or v end
local function wall_top(v) local b=wallbase(v) return b~=nil and WALK_BASE[b]==true and b%0x20>=0x10 end
local function wall_left(v) local b=wallbase(v) return b~=nil and WALK_BASE[b]==true and b>=0x20 end
local function walk_tile(v) local b=wallbase(v) return b~=nil and WALK_BASE[b]==true end
local function grass_tile(v) local b=wallbase(v) return b==0x08 or b==0x18 or b==0x28 or b==0x38 end
local function door_base(v)
    local b=basetile(v)
    if CFG.EDGE_WALLS then
        b=wallbase(v)
        if b==0x28 or b==0x38 or b==0x18 then b=b-0x08 end
    end
    return b
end
local function scan_doors()
    state.doors={};state.doorlanes={};state.doorportals={};state.doorcount=0
    for y=0,H-4 do
        for x=0,W-2 do
            local a={};local b={}
            -- 26.11. [DE, Lauf 084955 Etage 50: kein Weg zur Treppe]: Gras (Bit 0x08) auf einer Tuerkachel
            -- (0x28/0x38 statt 0x20/0x30) liess das Muster scheitern. Fuer den Tuervergleich nur die Wandbits.
            for i=0,3 do
                a[i+1]=door_base(tile(x,y+i))
                b[i+1]=door_base(tile(x+1,y+i))
            end
            local right = b[1]==0x30 and b[2]==0x20 and b[3]==0x20 and b[4]==0x20
            local isA = a[1]==0x20 and a[2]==0x20 and a[3]==0x20 and a[4]==0x20
            local isB = a[1]==0x20 and a[2]==0x20 and a[3]==0x30 and a[4]==0x20
            if right and (isA or isB) then
                local typeid=isA and 'A' or 'B'
                local d={x=x,y=y,kind=typeid}
                state.doors[#state.doors+1]=d
                -- Untere und obere Eintrittszellen werden NICHT als Tuer angenommen.
                -- Sondern nur die 4 beobachteten Achsen-Kacheln.
                for i=0,3 do state.doorlanes[key(x,y+i)] = true end
                -- Die erste Kachel vor/nach der vierteiligen Tuer kann 10/11
                -- enthalten (geschlossene Tuer). Sie ist dann trotzdem
                -- laengs passierbar. NUR lokal an erkannten Tueren freigeben.
                if y>0 then state.doorportals[key(x,y-1)] = true end
                if y+4<H then state.doorportals[key(x,y+4)] = true end
                state.doorcount=state.doorcount+1
            end
        end
    end
    log('Tuermuster A/B: '..state.doorcount..' Treffer (einschl. ungepruefter Randkandidaten).')
    for _,d in ipairs(state.doors) do
        log(string.format('  Tuer %s: linke Spur x=%d y=%d..%d',d.kind,d.x,d.y,d.y+3))
    end
end
-- KONSERVATIVE KARTENGRENZE: Das Feld-Grid enthaelt enorme 00-Flaechen,
-- die nicht automatisch Hoehlenboden sind. Wir legen um die tatsaechlichen
-- Wand-/Tuer-Strukturen einer Etage eine begrenzte Navigationsregion.
-- Der wiederkehrende Sonderbereich links (x<6) ist kein erkannter Raum.
-- Das ist bewusst noch KEIN vollstaendiger Raum-/Kollisionsdecoder.
local function scan_bounds()
    local xlo,xhi,ylo,yhi = W,-1,H,-1
    local count=0
    for y=0,H-1 do
        for x=CFG.IGNORE_STATIC_LEFT_STRIP,W-1 do
            local b=basetile(tile(x,y))
            if b==0x10 or b==0x20 or b==0x30 or b==0x18 or b==0x28 then
                count=count+1
                if x<xlo then xlo=x end
                if x>xhi then xhi=x end
                if y<ylo then ylo=y end
                if y>yhi then yhi=y end
            end
        end
    end
    local px,py=pos(); local gx,gy=stairs(); local sx,sy=spawn()
    -- Nicht vorzeitig einengen, wenn der Etagen-Header weiter reicht als
    -- die aktuell dargestellten Wandattribute.
    if count<CFG.MAP_MIN_STRUCTURE or xhi<0 then
        state.bounds=nil
        log('WARNUNG: keine belastbare Strukturbegrenzung; sichere Suche nur mit sonstigen Regeln')
        return
    end
    for _,v in ipairs({{px,py},{gx,gy},{sx,sy}}) do
        if valid(v[1],v[2]) then
            xlo=math.min(xlo,v[1]); xhi=math.max(xhi,v[1])
            ylo=math.min(ylo,v[2]); yhi=math.max(yhi,v[2])
        end
    end
    local margin=CFG.MAP_BORDER_MARGIN
    state.bounds={xmin=math.max(CFG.IGNORE_STATIC_LEFT_STRIP,xlo-margin),
        xmax=math.min(W-1,xhi+margin),ymin=math.max(0,ylo-margin),
        ymax=math.min(H-1,yhi+margin),struct=count}
    local b=state.bounds
    log(string.format('Kartenregion: x=%d..%d, y=%d..%d (%d Strukturkacheln, Rand %d); Sonderstreifen x<%d ausgeschlossen',
        b.xmin,b.xmax,b.ymin,b.ymax,b.struct,margin,CFG.IGNORE_STATIC_LEFT_STRIP))
end
local function in_map_region(x,y)
    if not valid(x,y) then return false end
    if state.bounds==nil then return x>=CFG.IGNORE_STATIC_LEFT_STRIP end
    local b=state.bounds
    return x>=b.xmin and x<=b.xmax and y>=b.ymin and y<=b.ymax
end
local function is_exit_after_death()
    if not CFG.STOP_ON_EXIT_COORD then return false end
    local x,y=pos()
    -- Beobachteter Ausgangsort. Ein Treffer nach einem Kampf ist ein
    -- Abbruchsignal, kein gueltiger Knoten der Hoehlenkarte.
    return x==3 and y==7
end
local function ensure_not_dead(where)
    if is_exit_after_death() then
        log('VERSUCH BEENDET: Maxim auf Ausgangsteleporter (3,7) nach '..where..'. Vermutlich in der Ahnenhoehle gestorben.')
        -- record_event is defined later; deaths also visible in battle_end + (3,7)

        error('Ausgang der Ahnenhoehle erreicht; Navigation gestoppt.')
    end
end

local function is_door_lane(x,y) return state.doorlanes[key(x,y)] == true end
local function is_door_portal(x,y) return state.doorportals[key(x,y)] == true end
local function is_door_connector(x,y) return is_door_lane(x,y) or is_door_portal(x,y) end

-- Experimenteller Oberrand: durchgehende horizontale 10-Reihe, unmittelbar
-- darunter ein Bodenfeld. Das ist KEINE bestaetigte Kollisionsregel.
-- Die Regel erlaubt Bewegung nur IN oder AUS dieser oberen Reihe auf der
-- Boden-Seite; niemals nach oben durch die dahinterliegende Wand.
local function top_edge_regular(x,y)
    if not CFG.TRY_TOP_EDGE_10 or not valid(x,y) or y==0 or y>=H-1 then return false end
    if is_door_connector(x,y) then return false end
    if basetile(tile(x,y))~=0x10 then return false end
    local below=basetile(tile(x,y+1))
    if below~=0x00 and below~=0x08 and below~=0x18 then return false end
    local left=(x>0 and basetile(tile(x-1,y))==0x10)
    local right=(x+1<W and basetile(tile(x+1,y))==0x10)
    return left or right
end
-- Zwei oertlich begrenzte Ergaenzungen (12.11., Etage-20-Snapshot run_20261111_174655):
-- 1) Gras 18 in der Oberrandreihe (nach B wird es 10); deutsche Laeufe zeigen
--    Schritte auf solche Felder. 2) Ein 10-Oberrandfeld direkt ueber einer
--    Truhe 03. Beides NUR neben einem regulaeren Oberrandfeld derselben Reihe,
--    also keine neue Reihe und kein allgemeines Freigeben von 10/18/00.
--    Jede Bewegung wird weiter im Emulator geprueft und bei Blockade gesperrt.
local function top_edge_10(x,y)
    if top_edge_regular(x,y) then return true end
    if not CFG.TRY_TOP_EDGE_10 or not CFG.TOP_EDGE_LOCAL_EXTENSIONS then return false end
    if not valid(x,y) or y==0 or y>=H-1 or is_door_connector(x,y) then return false end
    local v=basetile(tile(x,y))
    local below=basetile(tile(x,y+1))
    local floor_below=(below==0x00 or below==0x08 or below==0x18)
    local grass_on_edge=(v==0x18 and floor_below)
    local over_chest=(v==0x10 and below==0x03)
    if not grass_on_edge and not over_chest then return false end
    return top_edge_regular(x-1,y) or top_edge_regular(x+1,y)
end
-- 13.11.: Unteres Tuerportal (10 ueber einer Truhe) liegt in der Oberrand-Reihe.
-- DE-Laeufe: 94 seitliche Schritte auf ein solches Portal, 3 wieder herunter, alle im
-- Spiel ausgefuehrt. Anlass: Truhe (38,34) unter Portal (38,33) sperrte sonst den
-- einzigen Treppenzugang (Laeufe 184831/190517/190742).
local function bottom_portal_on_edge(x,y)
    if not CFG.TRY_TOP_EDGE_10 or not CFG.TOP_EDGE_LOCAL_EXTENSIONS then return false end
    if not valid(x,y) or y==0 or y>=H-1 or not is_door_portal(x,y) then return false end
    if basetile(tile(x,y))~=0x10 then return false end
    -- Bewusst eng: nur wenn eine Truhe den senkrechten Durchgang unter dem Portal belegt.
    -- (Allgemein freigegeben aenderte es 84 von 231 Etagenrouten; dafuer fehlt Abnahme.)
    return basetile(tile(x,y+1))==0x03
end
local function top_edge_step(x,y,nx,ny,dir)
    if dir.dx~=0 then
        if y~=ny then return false end
        return top_edge_10(x,y) and top_edge_10(nx,ny)
            or bottom_portal_on_edge(x,y) and top_edge_10(nx,ny)
            or top_edge_10(x,y) and bottom_portal_on_edge(nx,ny)
    end
    -- Vertikal ausschliesslich Zugang von der Rauminnenseite (unterhalb).
    return dir.dx==0 and x==nx and
        ((ny==y-1 and top_edge_10(nx,ny) and basetile(tile(x,y))==0x00)
         or (ny==y+1 and top_edge_10(x,y) and basetile(tile(nx,ny))==0x00))
end

local function cost(v,x,y,gx,gy)
    if x==gx and y==gy then return 1 end
    if v==nil then return nil end
    local b=basetile(v)
    if is_door_lane(x,y) then return 2 end
    if is_door_portal(x,y) and (b==0x00 or b==0x10 or b==0x20) then return 2 end
    if b==0x00 then return 1 end
    if b==0x08 or b==0x18 then return 5 end
    -- 0x10 bleibt ausserhalb des Treppenziels gesperrt; es ist Wand-/Strukturwert.
    -- Nicht erkannte 0x20-Kacheln koennen reale Durchgaenge sein.
    -- Sie bleiben ein teurer Fallback, da die Mustersuche nicht alle Tueren
    -- aller Etagen nachweislich erkennt. Die Kollisionspruefung ist entscheidend.
    if b==0x20 then return 28 end
    return nil
end
-- Kein seitliches Verlassen/Betreten der linken Durchgangsspur.
-- Auch benachbarte 0x20-Wandstreifen nicht einfach quer betreten.
local function edge_allowed(x,y,nx,ny,dir)
    if CFG.EDGE_WALLS then
        -- Tuerspuren/-portale: senkrecht laengs passierbar (bisher belegte Tuerregel).
        if dir.dx==0 and (is_door_connector(x,y) or is_door_connector(nx,ny)) then return true end
        if dir.dy==-1 then return not wall_top(tile(x,y)) end
        if dir.dy==1 then return not wall_top(tile(nx,ny)) end
        if dir.dx==-1 then return not wall_left(tile(x,y)) end
        return not wall_left(tile(nx,ny))
    end
    local lane_a=is_door_lane(x,y)
    local lane_b=is_door_lane(nx,ny)
    local portal_a=is_door_portal(x,y)
    local portal_b=is_door_portal(nx,ny)
    local va=basetile(tile(x,y))
    local vb=basetile(tile(nx,ny))
    if top_edge_step(x,y,nx,ny,dir) then return true end
    -- Oberrand 10 bildet eine betretbare vordere Reihe, keine Oeffnung
    -- nach oben in den eigentlichen Wand-/Aussenbereich.
    if top_edge_10(x,y) and dir.dy==-1 and not is_door_connector(nx,ny) then
        return false
    end
    -- Ebenso kein Eintritt aus der Wandseite von oben auf eine 10-Oberrandreihe.
    if top_edge_10(nx,ny) and dir.dy==1 and not is_door_connector(x,y) then
        return false
    end

    -- Entlang einer erkannten Tuer fahren, niemals seitlich aus der
    -- zweispaltigen Struktur durch eine Wand treten.
    if lane_a or lane_b then
        return dir.dx==0 and x==nx
    end
    -- Ein gesperrtes 10-Feld wird NUR direkt ober-/unterhalb einer
    -- nachgewiesenen Tuer freigeschaltet. Kein seitlicher Eintritt in
    -- diese zusaetzliche Kachel, solange sie eine 10-Wandkennung traegt.
    if dir.dx~=0 and ((portal_a and va==0x10)
                     or (portal_b and vb==0x10)) then
        return false
    end
    if dir.dx~=0 then
        local raw_from=tile(x,y)
        -- Bei noch nicht erkanntem Durchgang mit Maxim auf 21
        -- ausschliesslich die reale aktuelle Austrittsbewegung testen.
        local actualx,actualy=pos()
        local exit_from_current_actor=(x==actualx and y==actualy
            and raw_from==0x21 and vb==0x00)
        if (va==0x20 or vb==0x20 or va==0x30 or vb==0x30)
            and not exit_from_current_actor then return false end
    end
    return true
end
local function edgekey(x,y,dir) return tostring(key(x,y))..'/'..dir.name end
local function edge_is_blocked(x,y,dir)
    local k=edgekey(x,y,dir)
    if state.blocked[k] then return true end
    local expiry=state.soft_blocked[k]
    if expiry and expiry>state.framecount then return true end
    state.soft_blocked[k]=nil
    return false
end
local function clear_soft_blocks()
    for k in pairs(state.soft_blocked) do state.edgefails[k]=nil end
    state.soft_blocked={}
    state.failures=0
end
local function heuristic(x,y,gx,gy) return md(x,y,gx,gy) end
-- Gegnerpositionen aus den Field-Actor-Slots (nur aktive Zustandskennung 00).
-- Slot-Bedeutung und Kollisionsradien sind noch empirisch: keine Garantie,
-- dass jede Begegnung vorher erkannt wird.
local function enemy_map()
    local danger,count={},0
    if not CFG.ENEMY_AVOIDANCE then return danger,0 end
    for i=8,39 do
        local status=r(0x0622+i)
        local x,y=r(0x06BA+i),r(0x06E2+i)
        if status==0x00 and in_map_region(x,y) then
            local risky,deadly=false,false
            if state.enemy_danger then local _;_,risky,deadly=state.enemy_danger(i) end
            -- 29.11. [DE gemessen]: Bewegungsmuster 7E:070A+Platz (lufia_enemy_patterns.lua).
            local e={x=x,y=y,slot=i,dangerous=risky or false,deadly=deadly or false,pattern=r(0x070A+i)}
            -- 02.12. Ausweichen nach Bewegungsregeln: Zeitgeber 7F:E3C6+Platz [DE Testraum: Basilisk 2/1/0,
            -- Glotzer 2/1 - Zug in der Aktion, in der er auf 1 steht]; 2 Felder breit (7F:E216 Bit 1);
            -- Kloetze ausgenommen (die jagen wir).
            e.timer=r(0x1E3C6+i)
            e.wide=math.floor(r(0x1E216+i)/2)%2==1
            local actor=r(0x05FA+i)
            if actor>=0x50 and actor<0x70 then
                for j=0,5 do
                    local id=r(0x1F756+10*(actor-0x50)+j)
                    if (CFG.HUNT_CORE_IDS_SET or {})[id] then e.core=true end
                end
            end
            danger[#danger+1]=e
        end
    end
    return danger,#danger
end
-- RECORDER: Datei-IO flach im vorhandenen Lab-Ordner, ohne mkdir/OS-Shell.
-- Dateipraefix erlaubt Python, jeden Run spaeter in Unterordner zu importieren.
local recorder={prefix=nil,handle=nil,seq=0,enabled=false}
local function record_safe(s)
    s=tostring(s or '')
    return (s:gsub('[\r\n,]', ' '))
end
local function record_enemies()
    local e={}
    for i=8,39 do
        local status=r(0x0622+i)
        if status==0 then
            local x,y=r(0x06BA+i),r(0x06E2+i)
            if in_map_region(x,y) then
                e[#e+1]=string.format('%d:%d:%d',i,x,y)
            end
        end
    end
    return table.concat(e,';')
end
-- 12.11.: passive IP probe. US decomp (battle_ip.c): character record +0xBC (low byte)
-- is compared against IP costs. Not confirmed for DE; logged only, never acted upon.
-- 15.11. Kandidaten fuer die Kampfart [DE, Lernaufnahme 122548]: 0x009A war in einem Kampf
-- mit umgekehrter Eingabereihenfolge 1 statt 0 (0x002E/0x003A ebenfalls anders). Nur Protokoll.
local function battle_flags()
    -- 15.11. zweite Aufnahme: 0x009A widerlegt. 0x130A war 1 in beiden Kaempfen, in denen
    -- der Gegner Maxim zugewandt seitlich ankam (Ueberraschungsangriff laut Nutzer), sonst 0.
    -- Zusaetzlich die erste Figur der Kampf-Eingabeliste ab 0x0A64 (Datensatzzeiger).
    -- 17.11.: Gegner anfangs/uebrig 7E:154E/15FE [US-Decomp, DE ungeprueft; nur Protokoll].
    -- 29.11. [US-Decomp field_actor_contact.c / battle_setup_internal.c, DE-Tabellen bei 83:B9F8
    -- bytegleich]: Kontaktklasse 7F:F8A1 = Spieler-Tabelle + Gegner-Tabelle; 7F=sicherer
    -- Erstschlag, 3F=50 %, BF=50 % Ueberraschung, 80=sichere Ueberraschung. 7E:11E7 = Ergebnis
    -- (1 Erstschlag, 2 Ueberraschung, 3 normal). Quelle 7F:F8A3 (0 = Figurenkontakt). Nur Protokoll.
    return string.format(';enc=%d,%d,%d;surprise_candidate=%d;first=%04X;enemies=%d>%d;contact=%02X;opening=%d;src=%d',
        r(0x009A),r(0x002E),r(0x003A),
        r(0x130A),r(0x0A64)+256*r(0x0A65),r(0x154E),r(0x15FE),r(0x1F8A1),r(0x11E7),r(0x1F8A3))
end
local function ip_probe()
    local parts={}
    local count=r(0x0A7A)
    if count<1 or count>4 then return ';ip=unknown' end
    for i=0,count-1 do
        local id=r(0x0A7B+i);local p=r(0x0A80+2*i)+256*r(0x0A81+2*i)
        if id<=6 and p==0x0BAD+id*0xBE then parts[#parts+1]=id..':'..r(p+0xBC) end
    end
    return ';ip='..table.concat(parts,'|')
end
local function record_event(kind,details)
    -- 14.11.: kurze Ereignisliste fuer das Monitor-Dashboard (unabhaengig vom Recorder).
    local recent=state.recent_events or {}
    state.recent_events=recent
    recent[#recent+1]={kind=kind,details=tostring(details or ''),floor=state.floor,time=os.time()}
    if #recent>40 then table.remove(recent,1) end
    state.run_counts=state.run_counts or {}
    state.run_counts[kind]=(state.run_counts[kind] or 0)+1
    if EPISODE and EPISODE.on_event then timed('python',pcall,EPISODE.on_event,kind,tostring(details or ''),state.floor,state.framecount) end
    if not recorder.enabled or not recorder.handle then return end
    recorder.seq=recorder.seq+1
    local px,py=pos();local gx,gy=stairs()
    -- 02.12. Spalte enemy_state (nur Schritte): Maxims Blick und je Gegner Platz:Blick:Zeitgeber (7E:0692, 7F:E3C6)
    -- - Daten fuer die Bewegungsvorhersage (lufia_enemy_motion.lua).
    local es=''
    if kind=='move' or kind=='grass_cut' or kind=='dodge' then
        local parts={'p'..r(0x0692)}
        for i=8,39 do
            if r(0x0622+i)==0 and in_map_region(r(0x06BA+i),r(0x06E2+i)) then
                parts[#parts+1]=string.format('%d:%d:%d',i,r(0x0692+i),r(0x1E3C6+i))
            end
        end
        es=table.concat(parts,';')
    end
    local line=string.format('%d,%d,%d,%s,%d,%d,%d,%d,%s,%s,%s\n',
        recorder.seq,state.framecount,state.floor,record_safe(kind),px,py,gx,gy,
        record_safe(details),record_safe(record_enemies()),es)
    recorder.handle:write(line)
    recorder.handle:flush()
end
local function record_dump(name,addr,len)
    if not recorder.enabled then return end
    local filename=recorder.prefix..string.format('_floor_%02d_%s.bin',state.floor,name)
    local f,err=io.open(filename,'wb')
    if not f then log('RECORDER: Snapshot gescheitert: '..tostring(err));return end
    -- Byte-String-Blöcke vermeiden 8192 einzelne Datei-Writes.
    local chunk={}
    for i=0,len-1 do
        chunk[#chunk+1]=string.char(r(addr+i))
        if #chunk>=512 then
            f:write(table.concat(chunk));chunk={}
        end
    end
    if #chunk>0 then f:write(table.concat(chunk)) end
    f:close()
end
-- 24.11. [Nutzer]: Beim Verlassen einer Etage jede noch geschlossene Truhe mit Inhalt und letztem
-- Ablehnungsgrund protokollieren (Truhenwahl memory.why). Nur Protokoll, kein Verhalten.
local function report_left_chests()
    local loot=state.loot
    if not loot or loot.last_floor~=state.floor or not loot.last_chests then return end
    for _,c in ipairs(loot.last_chests) do
        if c.valid and not c.open then
            local why=loot.why and loot.why[c.index]
            record_event('chest_left',string.format('index=%d;%s;blue=%d;why=%s',c.index,tostring(c.name),
                c.blue and 1 or 0,why or (loot.selected==c.index and 'target' or 'not_best')))
        end
    end
    loot.last_chests=nil
end
-- 28.11. Speicherstand in der Tiefe (siehe CHECKPOINT_*). Nur Eingaben-frei: savestate.save.
local function checkpoint_maybe()
    if not CFG.CHECKPOINT_FROM or not savestate or not savestate.save then return end
    -- 30.11. [Nutzer]: Etagenstaende nur aus Laeufen, die auf Etage 1 begannen (nicht ab Stand 60 -> 70).
    if CFG.CHECKPOINT_ONLY_FROM_FLOOR1 and (state.start_dungeon_floor or 1)>1 then return end
    local df=state.start_dungeon_floor and state.start_dungeon_floor+state.floor-1
    if not df or df<CFG.CHECKPOINT_FROM or (df-CFG.CHECKPOINT_FROM)%CFG.CHECKPOINT_EVERY~=0 then return end
    state.checkpoints=state.checkpoints or {}
    if state.checkpoints[df] then return end
    state.checkpoints[df]=true
    -- 29.11. [DE-Lauf 230426]: monitor_module ist hier noch nicht definiert (lokal weiter unten) ->
    -- Fehler, still abgefangen, Etage 40/50 nie gespeichert. Jetzt ueber state.decode (spaeter gesetzt).
    if not state.decode then record_event('checkpoint_skipped','floor='..df..';reason=no_decoder');return end
    local okd,o=pcall(state.decode)
    if not okd or not o or not o.party_valid or o.battle then
        record_event('checkpoint_skipped','floor='..df..';reason=state');return
    end
    local hp,mx,down=0,0,0
    for _,c in ipairs(o.party) do
        hp=hp+c.hp;mx=mx+c.max_hp
        if c.hp==0 or math.floor(c.status/4)%2==1 then down=down+1 end
    end
    if down>0 or mx==0 or hp/mx<CFG.CHECKPOINT_MIN_HP then
        record_event('checkpoint_skipped',string.format('floor=%d;reason=health;down=%d;hp=%d/%d',df,down,hp,mx))
        log(string.format('Speicherstand Etage %d ausgelassen (Gefallene %d, KP %d/%d).',df,down,hp,mx))
        return
    end
    local path=CFG.CHECKPOINT_PREFIX..df..'.State'
    local src=io.open(path,'rb')
    if src then
        local data=src:read('*a');src:close()
        local dst=io.open(path..'.prev','wb');if dst then dst:write(data);dst:close() end
    end
    local ok=pcall(savestate.save,path)
    local check=ok and io.open(path,'rb')
    if not check then record_event('checkpoint_failed','floor='..df);log('Speicherstand Etage '..df..' NICHT gespeichert.');return end
    check:close()
    local cap=o.capsule or {}
    local f=io.open(path..'.txt','w')
    if f then
        f:write(string.format('floor=%d\nfloor_raw=%d\nsaved=%s\nhp=%d/%d\ncapsule=%s:%s\nchecklist=%s\n',df,r(0x1E696),
            os.date('%Y-%m-%d %H:%M:%S'),hp,mx,tostring(cap.id),tostring(cap.form),tostring(state.checklist_text or '')))
        f:close()
    end
    record_event('checkpoint_saved',string.format('floor=%d;hp=%d/%d;capsule=%s:%s',df,hp,mx,tostring(cap.id),tostring(cap.form)))
    log('Speicherstand Etage '..df..' gespeichert.')
end
local function record_floor(reason)
    if reason=='header_change' or reason=='stairs' then
        local ok,err=pcall(checkpoint_maybe)
        if not ok then
            record_event('checkpoint_failed','error='..tostring(err):gsub('[,\r\n]',' '))
            log('Speicherstand: Fehler '..tostring(err))
        end
    end
    if not recorder.enabled then return end
    record_dump('field_grid',0x4000,8192)
    record_dump('cave_header',0x1E6A0,256)
    record_dump('room_grid',0x1EA00,256)
    record_dump('shape_grid',0x1EB00,256)
    record_dump('actors',0x05F0,512)
    record_event('floor_start',reason)
    record_dump('field_encounters_candidate',0x1F756,320)
    record_dump('cave_encounter_selectors_candidate',0x1F966,32)
    log('RECORDER: Etage '..state.floor..' gespeichert')
end
local function record_start()
    if not CFG.RUN_RECORD then return end
    local suffix
    if os and os.date then suffix=os.date('%Y%m%d_%H%M%S') else suffix='manual' end
    local basename=CFG.RUN_ROOT..'run_'..suffix
    -- bei Neustart in derselben Sekunde eine vorhandene Datei niemals ueberschreiben
    for i=0,99 do
        local candidate=basename..(i>0 and ('_'..i) or '')
        local existing=io.open(candidate..'_events.csv','r')
        if existing then existing:close() else
            local f,err=io.open(candidate..'_events.csv','w')
            if f then
                recorder.prefix=candidate;recorder.handle=f;recorder.enabled=true
                f:write('seq,frame,floor,kind,x,y,stair_x,stair_y,details,enemies,enemy_state\n')
                f:flush()
                log('RECORDER: '..candidate..'_events.csv')
                return
            else
                log('RECORDER nicht aktiviert: '..tostring(err))
                return
            end
        end
    end
    log('RECORDER: Kein freier Dateiname')
end

-- 29.11. [DE gemessen, Ereignisprotokolle]: "Relativ-Laeufer" ziehen nach jedem Spielerschritt in eine
-- feste Richtung relativ zu diesem Schritt - Muster 0x1E (Skorpion, Waldpilz ...) im Uhrzeigersinn
-- (6718/6718 Bewegungen), 0x0D (Troll, Drachoras, Cokatoris) entgegengesetzt (997/997). Oft bewegen
-- sie sich gar nicht (blockiert/anderer Raum) - darum zaehlen fuer den ersten Schritt BEIDE Felder.
local RELATIVE_TURN={[0x1E]={Up='Right',Right='Down',Down='Left',Left='Up'},
    [0x0D]={Up='Down',Down='Up',Left='Right',Right='Left'}}
local DIR_DELTA={Up={0,-1},Right={1,0},Down={0,1},Left={-1,0}}
-- 29.11. [Community/US, ref.ancientcave.net + Tabelle "Iron Golem dash"]: 0x14 (Bueffel) stuermt 2 Felder,
-- wenn wir in seiner Spalte stehen (EnemyX = PlayerX); 0x15 (Eisengolem, Glotzer) in seiner Zeile.
local function predicted_shift(e,step,x,y)
    if CFG.PREDICT_RELATIVE_ENEMIES==false or not step then return nil end
    local t=RELATIVE_TURN[e.pattern or -1]
    local d=t and DIR_DELTA[t[step]]
    if d then return e.x+d[1],e.y+d[2] end
    if x and (e.pattern==0x14 and x==e.x or e.pattern==0x15 and y==e.y) then
        local sx=x>e.x and 1 or x<e.x and -1 or 0
        local sy=y>e.y and 1 or y<e.y and -1 or 0
        local n=math.min(2,math.max(md(x,y,e.x,e.y)-1,0))
        return e.x+sx*n,e.y+sy*n
    end
    return nil
end
-- 29.11. [Nutzer]: Drop-Farmen (Hydras) auch bei toedlichen Trupps, wenn wir das Werkzeug haben.
-- 02.12. [Nutzer, nach 3 Hydra-Toden auf Etage 55/58/60]: Hydras nur noch, wenn ALLES erfuellt ist:
-- ein lebender, handlungsfaehiger Kenner eines Eiszaubers (Sturm 0x09, Tornado 0x0A, Frostfee 0x0B;
-- US Gale/Blizzard/Ice Valk; >= FARM_ICE_MIN_MP), mindestens FARM_MIN_DEADLY_WEAPONS angelegte Todeswaffen
-- (Todesschwert/-rute, Hackebeil), ALLE Figuren mit vollen KP vor dem Kampf, Hydrastein noch nicht da
-- (prueft der Aufrufer). Sonst keine Hydra-Jagd und keine Fluchtsperre.
local FARM_WEAPONS={[0x045]=true,[0x07D]=true,[0x092]=true}
local FARM_SPELLS={[0x09]=true,[0x0A]=true,[0x0B]=true}
local function farm_ready(o)
    if not o then
        local ok,res=pcall(function() return state.decode and state.decode() end)
        o=ok and res or nil
    end
    if not o or not o.party or #o.party==0 then return false end
    local weapons,ice=0,false
    for _,c in ipairs(o.party) do
        if c.valid==false or (c.max_hp or 0)<=0 or (c.hp or 0)<c.max_hp or (c.status or 0)~=0 then return false end
        for _,e in ipairs(c.equipment or {}) do if FARM_WEAPONS[e.id] then weapons=weapons+1;break end end
        for _,s in ipairs(c.spells or {}) do
            if FARM_SPELLS[s] and (c.mp or 0)>=(CFG.FARM_ICE_MIN_MP or 8) then ice=true end
        end
    end
    return ice and weapons>=(CFG.FARM_MIN_DEADLY_WEAPONS or 2)
end
local function farm_strict(id) return (CFG.FARM_STRICT_SPECIES or {})[id]==true end
-- Kampf mit einem Hydra-Farmziel (Item fehlt noch), bei dessen Beginn farm_ready galt (volle KP vor dem
-- Kampf; im Kampf selbst sind die KP nicht mehr voll -> Stand von remember_encounter)?
local function farm_battle(ids)
    if not CFG.HUNT_DROP_TARGETS or not state.farm_contact_ready then return false end
    local ok,o=pcall(function() return state.decode and state.decode() end)
    if not ok or not o then return false end
    local function owned(id)
        if ((o.inventory or {})[id] or 0)>0 then return true end
        for _,p in ipairs(o.party or {}) do for _,q in ipairs(p.equipment or {}) do if q.id==id then return true end end end
        return false
    end
    for _,id in ipairs(ids or {}) do
        local want=CFG.HUNT_DROP_TARGETS[id]
        if want and farm_strict(id) and not owned(want) then return true end
    end
    return false
end
-- 06.12. [Nutzer] IP-Farmen an genau 2 Rostdrachen (siehe CFG.IPFARM). Eine Tabelle (Lua: max. 200 Locals).
local IPF={}
-- 07.12. Etagenzaehlung [Nutzer: erste Etage zeigt 1; 99 = Bossetage, immer gleiches Layout, keine Treppe]
-- [DE Lauf 091723: letzte normale Etage (4 Truhen, Treppe 32/75) hat RAM 7F:E696 = 99, der Bossraum (Karte 7E:05AC = F1)
-- ebenfalls 99]: auf normalen Etagen Spiel-Etage = RAM-1 (= Bot-Zaehlung), im Bossraum 99.
function IPF.boss_room() return r(0x05AC)+256*r(0x05AD)==0xF1 and r(0x1E696)>=99 end
function IPF.floor()
    if IPF.boss_room() then return 99 end
    local raw=r(0x1E696)
    return raw>1 and raw-1 or raw
end
function IPF.gauges()
    local list={}
    for i=0,math.min(r(0x0A7A),4)-1 do
        local id=r(0x0A7B+i);local p=r(0x0A80+2*i)+256*r(0x0A81+2*i)
        if id<=6 and p==0x0BAD+id*0xBE then
            list[#list+1]={id=id,ip=r(p+0xBC),hp=r(p+0x11)+256*r(p+0x12),max_hp=r(p+0x25)+256*r(p+0x26),
                mp=r(p+0x13)+256*r(p+0x14),status=r(p+0x0F),ptr=p}
        end
    end
    return list
end
function IPF.wanted()
    if not CFG.IPFARM or state.ipfarm_done or state.boss_mode then return false end
    local raw=IPF.floor()
    if raw<CFG.IPFARM_FROM or raw>CFG.IPFARM_TO then return false end
    if (state.ipfarm_fights or 0)>=CFG.IPFARM_MAX_FIGHTS then return false end
    for _,c in ipairs(IPF.gauges()) do if c.id==5 and c.ip<255 then return true end end
    return false
end
function IPF.group(ids)
    if not ids or #ids>CFG.IPFARM_GROUP or #ids<(CFG.IPFARM_GROUP_MIN or CFG.IPFARM_GROUP) then return false end
    for _,id in ipairs(ids) do if id~=CFG.IPFARM_SPECIES then return false end end
    return true
end
-- Alle leben, kein Status, jeder >= IPFARM_READY_HP, und jemand kann die Gruppe heilen (Valor/Champion/...).
IPF.HEALS={[0x1E]=30,[0x1B]=16,[0x1A]=8}
function IPF.ready()
    local healer=false
    for _,c in ipairs(IPF.gauges()) do
        if c.max_hp==0 or c.hp<c.max_hp*CFG.IPFARM_READY_HP or c.status~=0 then return false end
        for j=0,35 do
            local sp=r(c.ptr+0x96+j)
            if IPF.HEALS[sp] and c.mp>=IPF.HEALS[sp] then healer=true end
        end
    end
    return healer
end
-- 29.11. Messmodus Zielwahl: Zielmarken Gegner (7E:1BCB+4k) / Gruppe (7E:1BB3+4k), Gegnerplaetze mit
-- Art und KP (7E:0A6E+2i -> +0x50/+0x11), handelnde Figur (7E:00D5).
local function target_probe_state()
    local em,pm,en={}, {}, {}
    for k=0,5 do em[#em+1]=string.format('%02X',r(0x1BCB+4*k)) end
    for k=0,3 do pm[#pm+1]=string.format('%02X',r(0x1BB3+4*k)) end
    for i=0,5 do
        local p=r(0x0A6E+2*i)+256*r(0x0A6F+2*i)
        if p>=0x0BAD and p<=0x1C00 then
            en[#en+1]=string.format('%d:%d:%d',i,r(p+0x50),r(p+0x11)+256*r(p+0x12))
        end
    end
    return string.format('emark=%s;pmark=%s;enemies=%s;ptr=%04X',table.concat(em,'/'),table.concat(pm,'/'),
        table.concat(en,'|'),r(0xD5)+256*r(0xD6))
end
-- step: Richtung des ersten Bot-Schritts (nur dann ist die Gegnerbewegung vorhersagbar).
local function is_enemy_risk(x,y,enemies,level,avoid_deadly,step)
    if avoid_deadly then
        for _,e in ipairs(enemies) do
            if e.deadly and md(x,y,e.x,e.y)<=1 then return true end
            local px,py=predicted_shift(e,step,x,y)
            if e.deadly and px and md(x,y,px,py)<=1 then return true end
        end
    end
    if level==0 then return false end
    for _,e in ipairs(enemies) do
        local dist=md(x,y,e.x,e.y)
        -- 19.11. gefaehrliche Trupps (Gedaechtnis) mit einem Feld mehr Abstand.
        local extra=e.dangerous and 1 or 0
        if dist<=extra or (level==2 and dist<=1+extra) then return true end
        local px,py=predicted_shift(e,step,x,y)
        if px then
            local pd=md(x,y,px,py)
            if pd<=extra or (level==2 and pd<=1+extra) then return true end
        end
        -- 02.12. [Nutzer: Bewegungsregeln kennen und ausweichen, mit Rueckfall]: nur fuer den ersten Schritt
        -- (dort ist der naechste Gegnerzug vorhersagbar). Zieht der Gegner mit unserer naechsten Aktion, kann er
        -- danach neben uns stehen - dann loest unsere naechste Aktion den Kampf aus, oft mit dem Ruecken zu ihm
        -- (Ueberraschung). Darum ein Feld mehr Abstand; Glotzer/Eisengolem (0x15) in derselben Zeile und
        -- Bueffel (0x14) in derselben Spalte springen 2 Felder. Stufe 0 bleibt unveraendert (Rueckfall).
        if step and CFG.AMBUSH_GUARD and not e.core and e.timer then
            local d=dist
            if e.wide then d=math.min(d,md(x,y,e.x+1,e.y)) end
            local mover=e.timer==1 or e.timer>2
                or (CFG.AMBUSH_TOWARD_PATTERNS[e.pattern] and d<=CFG.AMBUSH_TOWARD_RANGE)
            if mover then
                local reach=2
                if (e.pattern==0x15 and y==e.y) or (e.pattern==0x14 and x==e.x) then reach=3 end
                if (level==2 and d<=reach) or (level==1 and d<=reach-1) then return true end
            end
        end
    end
    return false
end


-- 02.12. Schatzraeume der Etage aus den Truhen im Hoehlen-Header (7F:E734 Anzahl, E736/E73E x/y; wie der
-- Monitor). Erkennung in lufia_loot.treasure_rooms (state.treasure_rooms_fn, gesetzt nach dem Laden).
local function treasure_boxes()
    if not CFG.TREASURE_ROOM_AVOID or not state.treasure_rooms_fn then return {} end
    local n=r(0x1E734)
    if n==0 or n>8 then return {} end
    local chests={}
    for i=0,n-1 do chests[#chests+1]={index=i,x=r(0x1E736+i),y=r(0x1E73E+i)} end
    local ok,rooms=pcall(state.treasure_rooms_fn,chests)
    return ok and type(rooms)=='table' and rooms or {}
end
local function in_boxes(rooms,x,y)
    for _,b in ipairs(rooms) do
        if x>=b.x1 and x<=b.x2 and y>=b.y1 and y<=b.y2 then return true end
    end
    return false
end
-- 02.12. Zweiter aktiver Trupp (ausser except) hoechstens range Felder von (x,y)? Breite Gegner: beide Felder.
local function group_dist(i,x,y)
    local ex,ey=r(0x06BA+i),r(0x06E2+i)
    local d=md(x,y,ex,ey)
    if math.floor(r(0x1E216+i)/2)%2==1 then d=math.min(d,md(x,y,ex+1,ey)) end
    return d,ex,ey
end
local function other_group_near(except,x,y,range)
    for i=8,39 do
        if i~=except and r(0x0622+i)==0x00 and in_map_region(r(0x06BA+i),r(0x06E2+i)) then
            if group_dist(i,x,y)<=range then return i end
        end
    end
    return nil
end
-- Feld (x,y): ein Trupp hoechstens 1 Feld (Kontakt) und ein zweiter hoechstens range Felder entfernt?
-- Liefert die zwei naechsten {slot,d} oder nil.
local function two_groups_at(x,y,range)
    local first,second
    for i=8,39 do
        if r(0x0622+i)==0x00 and in_map_region(r(0x06BA+i),r(0x06E2+i)) then
            local d=group_dist(i,x,y)
            if d<=range then
                if not first or d<first.d then second=first;first={slot=i,d=d}
                elseif not second or d<second.d then second={slot=i,d=d} end
            end
        end
    end
    if first and second and first.d<=1 then return first,second end
    return nil
end

-- Robuste Breitensuche: bei 8064 Zellen schnell, keine Heap-/Prioritaetsfehler.
-- Passierbarkeit streng, erst im zweiten Versuch optional unbekannte 20-Spuren.
-- Nur die erste Aktion der gefundenen Route wird ausgefuehrt; dann erneut planen.
-- 29.11. opts.plain: nur Karte/Tueren/Region - ohne gemerkte Kantensperren, Kampfkanten und Gegnerabstand
-- (Rueckfall, wenn die normale Suche nichts findet; Lauf 123604 Etage 1: offline 38 Schritte, im Spiel keiner).
local function route(sx,sy,gx,gy,opts)
    local plain=opts and opts.plain
    if not valid(sx,sy) or not valid(gx,gy) then
        return nil,'Koordinaten ungueltig'
    end
    if not in_map_region(sx,sy) or not in_map_region(gx,gy) then
        return nil,'Start oder Treppe ausserhalb der abgeleiteten Kartenregion'
    end
    local start,target=key(sx,sy),key(gx,gy)
    if start==target then return {},nil end
    local enemies,n_enemy=enemy_map()
    -- 02.12. Schatzraeume umgehen, ausser das Ziel liegt selbst darin.
    local rooms=plain and {} or treasure_boxes()
    local avoid_rooms=#rooms>0 and not in_boxes(rooms,gx,gy)
    local function search(allow_unknown20,enemy_safety,avoid_deadly,avoid_box)
        local queue={{x=sx,y=sy,id=start}}
        local head=1
        local seen={[start]=true}
        local came,stepdir={},{}
        local explored=0
        while head<=#queue do
            local p=queue[head];head=head+1;explored=explored+1
            if p.id==target then
                local path={}
                local id=target
                while id~=start do
                    if not stepdir[id] or not came[id] then
                        return nil,explored,'Pfad-Rekonstruktion fehlgeschlagen'
                    end
                    table.insert(path,1,stepdir[id])
                    id=came[id]
                end
                return path,explored,nil
            end
            for _,dir in ipairs(DIRS) do
                local nx,ny=p.x+dir.dx,p.y+dir.dy
                if in_map_region(nx,ny) and edge_allowed(p.x,p.y,nx,ny,dir)
                    and (plain or not edge_is_blocked(p.x,p.y,dir))
                    and (plain or not state.danger_edges[edgekey(p.x,p.y,dir)]) then
                    local dest=basetile(tile(nx,ny))
                    local isgoal=(nx==gx and ny==gy)
                    local allowed=isgoal or is_door_lane(nx,ny)
                        or (CFG.EDGE_WALLS and (walk_tile(tile(nx,ny)) or is_door_portal(nx,ny)))
                        or (is_door_portal(nx,ny) and (dest==0x00 or dest==0x10 or dest==0x20))
                        or dest==0x00 or dest==0x08 or dest==0x18
                        or (top_edge_10(nx,ny) and top_edge_step(p.x,p.y,nx,ny,dir))
                        or (allow_unknown20 and dest==0x20)
                    local nid=key(nx,ny)
                    if avoid_box and not isgoal and in_boxes(rooms,nx,ny) then allowed=false end
                    if allowed and not seen[nid] and (isgoal or plain or not is_enemy_risk(nx,ny,enemies,enemy_safety,avoid_deadly,
                        p.id==start and dir.name or nil)) then
                        seen[nid]=true
                        came[nid]=p.id
                        stepdir[nid]=dir
                        queue[#queue+1]={x=nx,y=ny,id=nid}
                    end
                end
            end
        end
        return nil,explored,nil
    end
    -- Alle Risikostufen abwaegen, statt immer die strengste erfolgreiche
    -- BFS zu waehlen. Sonst kann der Weg nach EINEM Schritt von 41 auf
    -- 90 springen und unmittelbar wieder zurueck zeigen (Routenflattern).
    -- Jede BFS liefert fuer sich einen kuerzesten ungewichteten Weg.
    -- Der Vergleich zwischen den Risikostufen ist eine explizite Heuristik.
    local candidates={}
    local explored={}
    for _,safety in ipairs({2,1,0}) do
        local p,n=search(false,safety)
        explored[safety]=n
        if p then candidates[#candidates+1]={path=p,safety=safety,unknown=false} end
        -- Kantenwaende: kein 20-Fallback noetig (20 ist regulaerer Boden) -> halbe Suchzeit.
        if not CFG.EDGE_WALLS then
            local fallback,n2=search(true,safety)
            explored['fallback'..safety]=n2
            if fallback then candidates[#candidates+1]={path=fallback,safety=safety,unknown=true} end
        end
    end
    -- 26.11. [Nutzer]: Gibt es einen Weg um einen toedlichen Trupp herum, diesen nehmen (Lauf 102644
    -- Etage 30: Gigatruhe stand still neben dem Treppenweg). Zusaetzlicher Kandidat ohne Felder neben
    -- toedlichen Trupps; Wege daran vorbei bekommen DEADLY_ROUTE_PENALTY. Ohne Umweg wie bisher
    -- (Ausweichen/Schwingen, nach DEADLY_GUARD_LIMIT hindurch).
    local deadly_list={}
    for _,e in ipairs(enemies) do if e.deadly then deadly_list[#deadly_list+1]=e end end
    local guard_active=CFG.DEADLY_GUARD and #deadly_list>0 and (state.deadly_guard or 0)<CFG.DEADLY_GUARD_LIMIT
    if guard_active then
        local p=search(false,0,true)
        if p then candidates[#candidates+1]={path=p,safety=0,unknown=false,around=true} end
    end
    -- 02.12. Kandidaten ausserhalb der Schatzraeume (nur auf Etagen mit einem solchen Raum, ~6 %).
    if avoid_rooms then
        for _,safety in ipairs({2,1,0}) do
            local p=search(false,safety,guard_active,true)
            if p then candidates[#candidates+1]={path=p,safety=safety,unknown=false,outside=true} end
        end
    end
    local function touches_room(path)
        if not avoid_rooms then return false end
        local cx,cy=sx,sy
        for _,d in ipairs(path) do
            cx,cy=cx+d.dx,cy+d.dy
            if in_boxes(rooms,cx,cy) then return true end
        end
        return false
    end
    local function touches_deadly(path)
        local cx,cy=sx,sy
        for k,d in ipairs(path) do
            cx,cy=cx+d.dx,cy+d.dy
            if k<#path then
                for _,e in ipairs(deadly_list) do if md(cx,cy,e.x,e.y)<=1 then return true end end
            end
        end
        return false
    end
    local best,bestscore=nil,math.huge
    for _,c in ipairs(candidates) do
        local score=#c.path
        if guard_active and touches_deadly(c.path) then score=score+CFG.DEADLY_ROUTE_PENALTY end
        if touches_room(c.path) then score=score+(CFG.TREASURE_ROOM_ROUTE_PENALTY or 0) end
        if c.safety==1 then score=score+CFG.RISK_NEAR_PENALTY
        elseif c.safety==0 then score=score+CFG.RISK_ON_PENALTY end
        if c.unknown then score=score+CFG.FALLBACK_20_PENALTY end
        local first=c.path[1]
        if first and state.last_move_from
            and sx+first.dx==state.last_move_from.x
            and sy+first.dy==state.last_move_from.y then
            score=score+CFG.REVERSE_STEP_PENALTY
        end
        if score<bestscore then best=c;bestscore=score end
    end
    if best then
        if monitor then
            local spawnx,spawny=spawn()
            monitor.set_plan({action=best.path[1] and best.path[1].name or 'Treppe abwarten',
                steps=#best.path,score=bestscore,safety=best.safety,unknown=best.unknown,x=sx,y=sy,
                signature=string.format('%d,%d/%d,%d',gx,gy,spawnx,spawny)})
        end
        state.safety_mode=best.safety
        if state.actions==0 then
            log(string.format('Pfadtest: %d Schritte, Risiko=%d, unbekannte20=%s, Score=%.1f',
                #best.path,best.safety,tostring(best.unknown),bestscore))
        end
        if state.last_plan_safety~=best.safety or state.last_plan_unknown~=best.unknown then
            if best.safety<2 or best.unknown then
                log(string.format('Routenwahl: %d Schritte, Risikostufe %d, 20-Fallback=%s',
                    #best.path,best.safety,tostring(best.unknown)))
            end
            state.last_plan_safety=best.safety
            state.last_plan_unknown=best.unknown
        end
        return best.path,nil
    end
    local nstrict=explored[2] or 0
    local nrelaxed=explored.fallback2 or 0
    local nadj=explored.fallback1 or 0
    local nrisky=explored.fallback0 or 0
    local n_enemy=#enemies
    local err,err2=nil,nil
    do
        local nb,ns,nd=0,0,0
        for _ in pairs(state.blocked) do nb=nb+1 end
        for _ in pairs(state.soft_blocked) do ns=ns+1 end
        for _ in pairs(state.danger_edges) do nd=nd+1 end
        local bd=state.bounds
        record_event('no_path_diag',string.format('plain=%d;from=%d:%d;to=%d:%d;explored=%d/%d/%d;start=%02X;goal=%02X;doors=%d;enemies=%d;blocked=%d;soft=%d;danger=%d;bounds=%s',
            plain and 1 or 0,sx,sy,gx,gy,explored[2] or 0,explored[1] or 0,explored[0] or 0,tile(sx,sy) or 0,tile(gx,gy) or 0,
            state.doorcount or 0,n_enemy,nb,ns,nd,bd and string.format('%d-%d/%d-%d',bd.xmin,bd.xmax,bd.ymin,bd.ymax) or 'nil'))
    end
    log(string.format('DIAGNOSE: Kein Pfad; strikt=%d, Fallback=%d, ohne Nachbarzone=%d, Risiko=%d Knoten, Starttile=%02X, Ziel=%02X, Tuerspuren=%d, Gegner=%d',
        nstrict,nrelaxed,nadj,nrisky,tile(sx,sy) or 0,tile(gx,gy) or 0,state.doorcount,n_enemy))
    for _,dir in ipairs(DIRS) do
        local nx,ny=sx+dir.dx,sy+dir.dy
        if valid(nx,ny) then
            log(string.format('  Nachbar %s: (%d,%d) tile=%02X door=%s edge=%s blocked=%s',
                dir.name,nx,ny,tile(nx,ny) or 0,
                tostring(is_door_lane(nx,ny)),tostring(edge_allowed(sx,sy,nx,ny,dir)),
                tostring(edge_is_blocked(sx,sy,dir))))
        end
    end
    return nil,err or err2 or 'Kein erreichbarer Pfad (auch mit Fallback)'
end

-- Schon aus v3: Down halten, Down+A kurz bestaetigen.
-- Nicht jedes Fluchtmenue muss gleich funktionieren, daher begrenzte Versuche.
local function flee()
    state.battles=state.battles+1
    state.last='KAMPF: Fluchtversuch'; log('Kampf '..state.battles..' | Flucht')
    record_event('battle_start',(state.last_battle_origin or '')..ip_probe()..battle_flags())
    wait_battle(CFG.FLIGHT_START_DELAY)
    ensure_not_dead('Kampfstart')
    if not battle() then return true end
    for attempt=1,CFG.FLIGHT_MAX_TRIES do
        hold({Down=true},CFG.FLIGHT_DOWN_FRAMES)
        hold({Down=true,A=true},CFG.FLIGHT_CONFIRM_FRAMES)
        wait_battle(CFG.FLIGHT_WAIT_FRAMES)
        if not battle() then
            log('Kampf nach Fluchtversuch '..attempt..' beendet (Ausgang nicht eindeutig)')
            record_event('battle_end','escape_input_cycles='..attempt..ip_probe()..battle_flags())
            idle(35)
            ensure_not_dead('Fluchtversuch')
            return true
        end
        log('Fluchtversuch '..attempt..' ohne Ende des Kampfmarkers')
        record_event('escape_input_cycle','cycle='..attempt)
    end
    error('Flucht nicht bestaetigt; Bot aus Sicherheitsgruenden angehalten.')
end

-- A-Angriff fuer die Vierergruppe. Menueabfolge ist durch Nutzer getestet,
-- aber die Tasten werden nicht mit dem Kampfrunden-Zustand synchronisiert:
-- deshalb nur eine experimentelle Erstversion mit Obergrenzen.
local function battle_species()
    local ids={}
    for i=0,5 do
        local p=r(0x0A6E+2*i)+256*r(0x0A6F+2*i)
        if p>=0x0BAD and p<=0x1C00 and r(p+0x11)+256*r(p+0x12)>0 then ids[#ids+1]=r(p+0x50) end
    end
    return ids
end
-- 26.11. Ein Fluchtversuch. from_wheel: erst B vom Befehlsrad der ersten Figur zurueck ins Startmenue.
local function flee_attempt(n,from_wheel)
    if from_wheel then
        local ctl=state.battle_control
        if not (ctl and ctl.await_input) then return false end
        local okw,seen=pcall(ctl.await_input,CFG.ATTACK_WHEEL_WAIT*3)
        -- Nur am Rad der ersten Eingabe der Runde: B dort fuehrt ins Startmenue, sonst zur Vorfigur.
        -- 05.12. [Serie 5, Laeufe 2/4]: sind vordere Figuren gefallen, beginnt die Runde bei der ersten LEBENDEN
        -- (Schritt 2/3) - vorher wurde dann jeder Fluchtversuch uebersprungen.
        local first=0
        for i=0,math.min(r(0x0A7A),4)-1 do
            local id=r(0x0A7B+i)
            local p=0x0BAD+id*0xBE
            local hp=r(p+0x11)+256*r(p+0x12)
            if id<=6 and hp>0 and math.floor(r(p+0x0F)/4)%2==0 then first=i;break end
        end
        if not okw or seen~='wheel' or r(0x1BE8)~=first then
            record_event('flee_skipped','attempt='..n..';seen='..tostring(seen)..';step='..r(0x1BE8)..';first='..first)
            return false
        end
        hold({B=true},3);idle(CFG.FLEE_B_SETTLE)
        if not battle() then return true end
        if ctl.at_wheel() then
            record_event('flee_skipped','attempt='..n..';b_not_accepted')
            return false
        end
    end
    record_event('flee_attempt','attempt='..n..';wheel='..(from_wheel and 1 or 0))
    hold({Down=true},CFG.FLIGHT_DOWN_FRAMES)
    hold({Down=true,A=true},CFG.FLIGHT_CONFIRM_FRAMES)
    idle(60)
    local ctl=state.battle_control
    for _=1,CFG.FLEE_RESOLVE_MAX do
        if not battle() then return true end
        -- neues Befehlsrad der ersten Figur = Flucht misslungen, naechste Runde
        if ctl and ctl.at_wheel and ctl.at_wheel() and r(0x1BE8)==0 then return false end
        idle(1)
    end
    return not battle()
end
local function attack_combat()
    state.battles=state.battles+1
    state.last='KAMPF: Angreifen (A)'
    log('Kampf '..state.battles..' | A-Angriff (experimentell)')
    record_event('battle_start','attack;origin='..(state.last_battle_origin or '')..ip_probe()..battle_flags())
    if state.on_battle_start then pcall(state.on_battle_start) end
    if state.battle_control and state.battle_control.begin_battle then pcall(state.battle_control.begin_battle) end
    local function battle_done(reason) if state.on_battle_end then pcall(state.on_battle_end,reason) end end
    wait_battle(CFG.ATTACK_START_DELAY)
    if not battle() then battle_done('start_wait') end
    ensure_not_dead('Kampfstart')
    if not battle() then
        record_event('battle_end','battle_ended_during_start_wait'..ip_probe()..battle_flags())
        return true
    end
    local fleeing=false
    -- 28.11. [Nutzer, DE-Lauf 27.11. Etage 29 Gigatruhe]: Kam der Bot nach der letzten Flucht nicht
    -- weg (Rueckzug 0 Schritte bzw. Kontakt wieder am selben Fleck), bringt eine weitere Flucht nur
    -- einen Treffer mehr -> kaempfen. 28.11. [Nutzer]: kein Heilmenue direkt daneben (siehe heal_blocked).
    local stuck=false
    do
        local lf=state.last_flee
        -- 28.11. [DE-Lauf 204429 Etage 44, Ninja]: nur wenn der Rueckzug 0 Schritte machte. Ist der
        -- Trupp hinterhergelaufen (Rueckzug 4 Schritte), ist erneutes Fliehen weiter moeglich.
        if lf and lf.floor==state.floor and lf.moved==0 then
            local px,py=pos()
            stuck=md(px,py,lf.x,lf.y)<=1
        end
    end
    -- 02.12. [Nutzer, Lauf 201408 Etage 70]: Zyklop stand reglos in der Tuer zur Treppe; der Bot lief 9x
    -- hinein, floh, heilte, lief wieder hinein. Derselbe Trupp an derselben Stelle (<=1 Feld) wie bei einer
    -- frueheren Flucht dieser Etage: weiteres Fliehen kostet nur Treffer und MP -> jetzt (geheilt) kaempfen.
    local repeat_spot=false
    if CFG.FLEE_REPEAT_FIGHT then
        local px,py=pos()
        for _,sp in ipairs(state.flee_spots or {}) do
            if sp.floor==state.floor and md(px,py,sp.x,sp.y)<=1 then
                for _,i in ipairs(state.contact_slots or {}) do repeat_spot=repeat_spot or sp.slots[i]==true end
            end
        end
    end
    -- 03.12. [Vergleich Reihen A/B, Nachtrag 88]: Die Wiederholungsregel erzwang Kaempfe, die verloren gingen
    -- (A 2/11, B 6/9; Gigatruhe 172: 6 von 23 Laeufen). Nur noch kaempfen, wenn das Gedaechtnis den Trupp fuer
    -- gewinnbar haelt (keine Art mit Niederlagenquote >= FLEE_REPEAT_MAX_WIPES); sonst wieder fliehen und den Weg
    -- erneut umgehen lassen (Sperrzaehler der Kontakt-Slots zurueck), bis FLEE_MAX_PER_FLOOR erreicht ist.
    local repeat_hard=false
    if repeat_spot and state.group_wipe_rate then
        local w=state.group_wipe_rate(battle_species())
        if w and w>=(CFG.FLEE_REPEAT_MAX_WIPES or 0.15) then repeat_spot=false;repeat_hard=true end
    end
    local third=state.boss_mode==true -- 06.12.: Endkampf - nie fliehen, alles raushauen
    -- 06.12. [Nutzer]: IP-Farmkampf gegen genau 2 Rostdrachen - nicht fliehen; Steuerung im Kampfcontroller.
    state.ipfarm=nil
    do
        local ids=battle_species()
        if IPF.wanted() and IPF.group(ids) then
            state.ipfarm={active=true,finishing=false}
            state.ipfarm_fights=(state.ipfarm_fights or 0)+1
            third=true
            local g={}
            for _,c in ipairs(IPF.gauges()) do g[#g+1]=c.id..':'..c.ip end
            record_event('ipfarm_start',string.format('kampf=%d;etage=%d;zorn=%s',state.ipfarm_fights,IPF.floor(),table.concat(g,' ')))
            log('IP-FARMEN: 2 Rostdrachen - einen besiegen, dann blocken/heilen bis die Anzeigen voll sind.')
        end
    end
    do
        state.slot_fights=state.slot_fights or {}
        local prev=0
        for _,i in ipairs(state.contact_slots or {}) do
            local k=tostring(state.floor)..':'..i
            prev=math.max(prev,state.slot_fights[k] or 0)
            state.slot_fights[k]=(state.slot_fights[k] or 0)+1
        end
        -- 06.12. [Nutzerlauf: Flucht vor dem Meister]: Bossmodus nicht ueberschreiben.
        third=third or CFG.ALLOUT_AFTER_FIGHTS~=nil and prev>=CFG.ALLOUT_AFTER_FIGHTS
    end
    if third then
        record_event('flee_skipped',string.format('species=%s;reason=third_fight',table.concat(battle_species(),'/')))
        log('Dritter Kampf gegen denselben Trupp auf dieser Etage: nicht mehr fliehen, alles raushauen.')
    end
    if CFG.FLEE_DEADLY and state.battle_deadly and not third
        and (state.flees_floor or 0)<(deep_mode() and CFG.DEEP_FLEE_MAX_PER_FLOOR or CFG.FLEE_MAX_PER_FLOOR) then
        local ids=battle_species()
        local deadly,loss=state.battle_deadly(ids)
        -- 03.12. [Nutzer + Auswertung aller Laeufe]: Fliehen half selten (76 % der Fluchten bis 02.12.: derselbe
        -- Trupp wurde auf der Etage doch noch bekaempft; ab Etage 70 am 03.12.: alle 10 Niederlagen in so einem
        -- zweiten Kampf). Im Kampf daher nur noch vor bekannten Killern fliehen, sonst angreifen.
        if deadly and CFG.FLEE_ONLY_KILLERS and state.is_killer and not state.is_killer(ids) then
            record_event('flee_skipped',string.format('species=%s;loss=%.2f;reason=no_killer',table.concat(ids,'/'),loss or -1))
            deadly=false
        end
        local speed=deadly and state.enemy_fast and state.enemy_fast(ids) or nil
        if deadly and repeat_spot then
            record_event('flee_skipped',string.format('species=%s;loss=%.2f;reason=repeat',table.concat(ids,'/'),loss or -1))
            log('TOEDLICHER TRUPP, aber schon einmal von hier geflohen (er weicht nicht): kaempfen.')
        elseif deadly and stuck then
            record_event('flee_skipped',string.format('species=%s;loss=%.2f;reason=stuck',table.concat(ids,'/'),loss or -1))
            log('TOEDLICHER TRUPP, aber nach der letzten Flucht kein Wegkommen: kaempfen.')
        elseif deadly and farm_battle(ids) then
            -- 29.11. [Nutzer]: Hydras farmen (Hydrastein) - mit Todeswaffe/Eiszauber nicht fliehen.
            record_event('flee_skipped',string.format('species=%s;loss=%.2f;reason=farm',table.concat(ids,'/'),loss or -1))
            log('TOEDLICHER TRUPP, aber Farmziel (Hydrastein) und Werkzeug vorhanden: kaempfen.')
        elseif deadly and speed and speed>=CFG.FAST_ENEMY_TILES then
            -- 28.11. [Nutzer]: schnelle Trupps holen uns nach der Flucht ohnehin ein -> gleich alles raushauen.
            record_event('flee_skipped',string.format('species=%s;loss=%.2f;reason=fast;tiles=%.2f',table.concat(ids,'/'),loss or -1,speed))
            log(string.format('TOEDLICHER, SCHNELLER TRUPP (%.1f Felder je Bewegung): nicht fliehen, alles raushauen.',speed))
        elseif deadly then
            fleeing=true
            log('TOEDLICHER TRUPP im Kampf ('..table.concat(ids,'/')..'): Flucht.')
            record_event('flee_decision',string.format('species=%s;loss=%.2f%s',table.concat(ids,'/'),loss or -1,
                repeat_hard and ';repeat=hard' or ''))
            if repeat_hard then
                for _,i in ipairs(state.contact_slots or {}) do
                    if state.deadly_slot_blocks then state.deadly_slot_blocks[i]=0 end
                end
            end
        end
    end
    -- 05.12. [Nutzer]: Flucht vor immunen Trupps (Todeswaffen wirkungslos), sonst alles raushauen.
    state.force_allout=third
    local flee_immune=false
    if CFG.FLEE_IMMUNE and not fleeing and not third and IPF.floor()>=CFG.FLEE_IMMUNE_FROM and state.species_immune then
        local ids=battle_species()
        local imm=nil
        for _,id in ipairs(ids) do if state.species_immune(id) then imm=id end end
        local dw=state.deadly_weapons_equipped and state.deadly_weapons_equipped() or 0
        if imm and dw>=2 then
            local hopeless=repeat_spot or repeat_hard or stuck or (state.flees_floor or 0)>=CFG.FLEE_IMMUNE_MAX_PER_FLOOR
            if hopeless then
                state.force_allout=true
                record_event('flee_skipped',string.format('species=%s;reason=immune_hopeless',table.concat(ids,'/')))
                log('Immuner Trupp, Flucht aussichtslos: alles raushauen.')
            else
                fleeing=true;flee_immune=true
                record_event('flee_decision',string.format('species=%s;reason=immune;deadly_weapons=%d',table.concat(ids,'/'),dw))
                log('Immuner Trupp ('..table.concat(ids,'/')..'): Flucht, danach umgehen.')
                state.engage_ban=state.engage_ban or {}
                for _,i in ipairs(state.contact_slots or {}) do state.engage_ban[i]=state.actions+CFG.FLEE_IMMUNE_BAN end
            end
        end
    end
    local flee_tries=0
    local seen_enemies=false   -- 29.11.: Ergebnisphase nur nach gesehenen lebenden Gegnern
    state.results_phase=nil
    local function after_flee()
        state.flees_floor=(state.flees_floor or 0)+1
        state.just_fled=true
        battle_done('fled')
        idle(35)
        ensure_not_dead('Flucht')
        record_event('battle_end','fled;tries='..flee_tries..';result='..r(0x1F8A2)..ip_probe()..battle_flags())
        log('Flucht gelungen (Versuch '..flee_tries..').')
        return true
    end
    if fleeing then
        flee_tries=1
        if flee_attempt(1,false) then return after_flee() end
    end
    -- Bei langen Animationsketten koennen Eingabezyklen ins Leere laufen.
    -- Die Obergrenze ist deshalb bewusst hoeher; Sieg/Tod wird separat
    -- ueber das Ende des Kampfmarkers und den Ausgangsteleporter geprueft.
    for cycle=1,CFG.ATTACK_MAX_CYCLES do
        local presses = (cycle==1) and CFG.ATTACK_FIRST_ROUND_A or CFG.ATTACK_NEXT_ROUND_A
        if CFG.FLEE_LONELY and not fleeing and not state.boss_mode and cycle>1 and battle() and state.battle_control
            and IPF.floor()>=(CFG.FLEE_LONELY_FROM or 60) then -- Spielzaehlung (07.12.: RAM-1, Bossraum 99)
            local okp,party=pcall(state.battle_control.party)
            if okp and party and #party>0 then
                local guy_dekar,others,fallen=0,0,0
                for _,c in ipairs(party) do
                    if c.fallen then fallen=fallen+1 elseif c.id==2 or c.id==5 then guy_dekar=guy_dekar+1 else others=others+1 end
                end
                if guy_dekar>0 and others==0 and fallen>0 then
                    fleeing=true
                    log('Nur noch Guy/Dekar am Leben: Flucht, dann beleben und neu versuchen.')
                    record_event('flee_decision',string.format('reason=lonely;alive=%d;fallen=%d;cycle=%d',guy_dekar,fallen,cycle))
                end
            end
        end
        if fleeing and flee_tries<CFG.FLEE_MAX_TRIES and battle() then
            flee_tries=flee_tries+1
            if flee_attempt(flee_tries,true) then return after_flee() end
            if not battle() then break end
            if flee_tries>=CFG.FLEE_MAX_TRIES then
                record_event('flee_failed','tries='..flee_tries);log('Flucht misslungen: es wird gekaempft.')
                if flee_immune then state.force_allout=true end
            end
        end
        for _=1,presses do
            if not battle() then break end
            -- 29.11. Alle Gegner besiegt: Ergebnisphase -> A halten bis zur Karte (unten).
            if CFG.RESULTS_HOLD_UNTIL_FIELD and state.battle_control and state.battle_control.enemies then
                local oke,list=pcall(state.battle_control.enemies)
                if oke and list and #list>0 then seen_enemies=true end
                if oke and list and #list==0 and seen_enemies then state.results_phase=true;break end
            end
            -- 15.11. Kampfcontroller: steht ein Befehlsrad offen, darf er Heilung auf alle,
            -- Zorn-Attacke oder Sog eingeben; sonst wie bisher ein einzelnes A.
            local acted=false
            local ctl=state.battle_control
            if ctl and ctl.enabled then
                -- 22.11.: erst auf ein offenes Befehlsrad/eine Zielwahl warten (begrenzt), sonst
                -- ging das blinde A oft als Angriff durch, bevor der Controller gefragt wurde.
                local okw,seen=pcall(ctl.await_input,CFG.ATTACK_WHEEL_WAIT)
                if okw and seen=='target' and r(0x24)==0x82 then
                    -- Zielcursor beim Standardangriff (Vorarbeit Zielwahl: Cursor -> Gegnerplatz),
                    -- je Figur und Runde nur einmal.
                    local key=string.format('%d:%d:%d',cycle,r(0xD5)+256*r(0xD6),r(0x26))
                    if state.last_attack_target~=key then
                        state.last_attack_target=key
                        record_event('attack_target',string.format('cursor=%d;side=%02X;%s',r(0x26),r(0x27),target_probe_state()))
                        -- 29.11. Messmodus [Nutzer]: jeden MEASURE_TARGET_EVERY-ten Standardangriff gegen >=2
                        -- Gegner einmal Rechts vor dem A (harmlos: nur anderes Ziel). Protokolliert Cursor,
                        -- Zielmarken und Gegner-KP davor/danach, um Zielcursor <-> Gegnerplatz zu belegen.
                        state.target_probe_n=(state.target_probe_n or 0)+1
                        local alive=0
                        local okl,list=pcall(ctl.enemies)
                        if okl and list then alive=#list end
                        -- 01.12.: Zielwahl (Kampfmodell) ersetzt den Messmodus.
                        if CFG.SMART_TARGETS then
                            local oka,res=pcall(ctl.aim)
                            if not oka then record_event('aim_error',tostring(res)) end
                        end
                        if CFG.MEASURE_TARGETS and alive>=2 and state.target_probe_n%(CFG.MEASURE_TARGET_EVERY or 3)==0 then
                            local before=r(0x26)
                            hold({Right=true},3);idle(18)
                            if battle() and r(0x24)==0x82 then
                                record_event('target_probe',string.format('from=%d;to=%d;%s',before,r(0x26),target_probe_state()))
                            end
                        end
                    end
                end
                local ok,res=pcall(ctl.turn)
                if not ok then
                    ctl.enabled=false;ctl.disabled_reason=tostring(res) -- naechster Kampf: begin_battle
                    record_event('battle_control_off',tostring(res));log('Kampfcontroller aus: '..tostring(res))
                elseif res=='acted' then acted=true end
            end
            if not acted and battle() then
                hold({A=true},CFG.ATTACK_A_PRESS_FRAMES)
                idle(CFG.ATTACK_A_RELEASE_FRAMES)
            end
        end
        if not battle() or state.results_phase then break end
        wait_battle(CFG.ATTACK_ROUND_WAIT)
        if not battle() then break end
        if cycle==1 or cycle%5==0 then
            log('Kampf aktiv nach Eingabezyklus '..cycle..' (keine bestaetigte Spielrunde)')
            record_event('attack_cycle','cycle='..cycle)
        end
    end
    -- 26.11.: Kampfergebnis 7F:F8A2=2 (Flucht, US-Quelle; DE: Lauf 173118 result=2) -> als Flucht werten.
    if fleeing and not battle() and r(0x1F8A2)==2 then return after_flee() end
    state.results_phase=nil
    -- 29.11. [DE-Lauf 131719]: Die EP-/Level-up-Texte kommen oft erst NACH dem Kampfmarker; das feste
    -- 90-Frame-Halten war zu kurz -> Heilmenue ging nicht auf (main_menu_not_ready, Stopp). Jetzt nach
    -- jedem Kampf (nicht Flucht) A halten, bis die Karte RESULTS_FIELD_STABLE Frames am Stueck Eingaben
    -- annimmt; in diesen Pruef-Frames wird A losgelassen (kommt noch Text, geht das Halten weiter).
    -- 29.11. [DE-Lauf 131719, no_path_diag]: direkt nach dem Kampf stehen in 7E:4000 noch fremde Werte
    -- (D5/6F/79 statt 00-3F) -> Wegsuche ohne Weg. Mindestens das alte 90-Frame-Halten, dann erst
    -- "bereit", wenn auch die Karte wieder plausibel ist (Stichprobe: alle Kacheln < 0x40).
    local function map_plausible()
        for i=0,8063,16 do if r(0x4000+i)>=0x40 then return false end end
        return true
    end
    local results=CFG.RESULTS_HOLD_UNTIL_FIELD
    if results then
        local held,stable,minimum=0,0,CFG.ATTACK_RESULTS_HOLD_A or 90
        while held<CFG.RESULTS_HOLD_MAX do
            local ready=held>=minimum and not battle() and not field_input_blocked() and map_plausible()
            if ready then stable=stable+1 else stable=0 end
            if stable>=(CFG.RESULTS_FIELD_STABLE or 20) then break end
            frame((ready or held>=minimum and not battle() and not field_input_blocked()) and {}
                or {[CFG.RESULTS_HOLD_BUTTON or 'A']=true})
            held=held+1
        end
        record_event('results_hold',string.format('frames=%d;field=%d;map=%d',held,
            (not battle() and not field_input_blocked()) and 1 or 0,map_plausible() and 1 or 0))
    end
    battle_done(battle() and 'timeout' or 'end')
    if battle() then
        record_event('attack_timeout','cycles='..CFG.ATTACK_MAX_CYCLES)
        error('A-Angriff: Kampfmarker bleibt aktiv; Sicherheitsstopp nach maximalen Eingabezyklen.')
    end
    -- Level-Up / EP-Texte koennen nach dem Kampfmarker erscheinen.
    -- Kurzer A-Hold; anschließend Controller freigeben, damit kein A-Dauerfeuer
    -- auf der Feldkarte Truhen oder Dialoge oeffnet. (29.11.: entfaellt nach dem Halten oben.)
    if not results then hold({A=true},CFG.ATTACK_RESULTS_HOLD_A) end
    idle(results and 4 or 25)
    ensure_not_dead('Kampfende')
    record_event('battle_end','attack;result_unverified'..ip_probe()..battle_flags())
    log('Kampfmarker beendet; A fuer Ergebnis/Level-Up gehalten. Sieg nicht separat verifiziert.')
    return true
end
-- 29.11. Testraum: Kampf nicht ausfechten. Warten, bis die Eroeffnung 7E:11E7 gesetzt ist (1/2/3),
-- Ergebnis an den Testraum-Starter, der den Speicherstand neu laedt. Danach Jagdzustand frisch.
local function testraum_reset()
    state.attack_repeat={} -- 30.11.: Kaempfe an derselben Kante sind im Testraum (Neuladen) gewollt
    state.hunt=nil;state.failures=0;state.edgefails={};state.blocked={};state.last_move_attempt=nil;state.phase=nil;state.stalk_logged=nil;state.stalk_n=0;state.stalk_slot=nil;state.stalk_gave_up=nil
    state.tr_target=nil;state.tr_how=nil;state.tr_pre=nil;state.tr_turn=nil;state.tr_idle=0;state.tr_miss=0
    state.battles=(state.battles or 0)+1 -- neuer Navigationskontext nach dem Neuladen
    local st=TESTRAUM.strategy or 'direkt'
    CFG.HUNT_FROM_BEHIND=(st=='hinten' or st=='hinten_schlagen' or st=='gerade_hinten')
    CFG.HUNT_STRAIGHT=(st=='gerade' or st=='gerade_hinten')
    CFG.HUNT_STALK=(st=='lauern')
    if st=='lauern' then CFG.HUNT_FROM_BEHIND=true;CFG.HUNT_STRAIGHT=true end
    clear_soft_blocks()
    idle(2)
end
local function testraum_contact()
    local opening=r(0x11E7)
    for _=1,240 do
        if opening>=1 and opening<=3 then break end
        idle(1);opening=r(0x11E7)
    end
    local t=state.tr_target or {}
    -- 29.11. [Nutzer: Hydras/Drachen 2x2]: Lage des Zielankers zu Maxim beim Kontakt + Groessenbyte
    -- 7F:E216 -> welche Felder gehoeren zur Figur.
    if t.slot then
        local px,py=pos()
        state.tr_pre=(state.tr_pre or '')..string.format(';rel=%d,%d;size=%02X;pblick=%d',
            r(0x06BA+t.slot)-px,r(0x06E2+t.slot)-py,r(0x1E216+t.slot),r(0x0692))
    end
    local info={opening=opening,contact=r(0x1F8A1),source=r(0x1F8A3),flags=battle_flags(),
        how=state.tr_how or 'unbekannt',pre=state.tr_pre or '',slot=t.slot,pattern=t.pattern,
        enemy_facing=t.facing,ids=t.ids,dir=t.dir,behind=t.behind,steps=t.steps,turn=state.tr_turn}
    record_event('testraum_contact',string.format('opening=%d;contact=%02X;src=%d;how=%s;slot=%s;pattern=%s;ids=%s%s',
        opening,info.contact,info.source,info.how,tostring(t.slot),tostring(t.pattern),tostring(t.ids),info.pre))
    TESTRAUM.contact(info)
    testraum_reset()
end
local function resolve_battle()
    if TESTRAUM then return testraum_contact() end
    if CFG.COMBAT_MODE=='attack' then
        state.just_fled=false
        local res=attack_combat()
        if state.ipfarm then
            local g,dekar={},nil
            for _,c in ipairs(IPF.gauges()) do g[#g+1]=c.id..':'..c.ip;if c.id==5 then dekar=c.ip end end
            if dekar and dekar>=255 then state.ipfarm_done=true end
            record_event('ipfarm_end',string.format('grund=%s;zorn=%s;fertig=%d',tostring(state.ipfarm.reason or 'kampfende'),
                table.concat(g,' '),state.ipfarm_done and 1 or 0))
            log('IP-FARMEN Ende ('..tostring(state.ipfarm.reason or 'Kampfende')..'): Zorn '..table.concat(g,' ')
                ..(state.ipfarm_done and ' - Dekar voll, Gruppe spart jetzt bis zum Endgegner.' or ''))
            state.ipfarm=nil
        end
        if state.just_fled then
            state.just_fled=false
            -- Fluchtkontakte zaehlen nicht als "Kampf ohne Vorankommen" an dieser Kante.
            local k=state.last_encounter_key
            if k and state.attack_repeat[k] then state.attack_repeat[k]=math.max(0,state.attack_repeat[k]-1) end
            if state.flee_retreat then pcall(state.flee_retreat) end
        end
        return res
    end
    return flee()
end

local function remember_encounter()
    local a=state.last_move_attempt
    -- 02.12.: Kontakt-Trupp (aktive Feldgegner hoechstens 2 Felder neben uns) fuer den Rueckzug nach einer
    -- Flucht merken - auch falls sein Zustandsbyte danach kurz nicht 00 ist. Hydra-Farmbedingung (volle KP)
    -- jetzt pruefen, im Kampf sind die KP nicht mehr voll.
    do
        local px,py=pos();local slots={}
        for i=8,39 do
            if r(0x0622+i)==0x00 and md(px,py,r(0x06BA+i),r(0x06E2+i))<=2 then slots[#slots+1]=i end
        end
        state.contact_slots=slots
        local ok,res=pcall(farm_ready)
        state.farm_contact_ready=ok and res or false
    end
    if CFG.COMBAT_MODE=='attack' then
        if a then
            local k=tostring(key(a.x,a.y))..'/'..a.dir
            state.attack_repeat[k]=(state.attack_repeat[k] or 0)+1
            state.last_encounter_key=k
            state.last_battle_origin=string.format('%d:%d:%s:%d:%d',a.x,a.y,a.dir,a.tx,a.ty)
            record_event('attack_encounter',state.last_battle_origin)
            if state.attack_repeat[k]>CFG.ATTACK_MAX_SAME_EDGE then
                error('Mehrfacher Kampf an derselben Kante ohne Vorankommen; Sicherheitsstopp.')
            end
            state.last_move_attempt=nil
        end
        return
    end
    if not a or not CFG.REMEMBER_BATTLE_EDGES then return end
    local px,py=pos()
    -- Nur die zuletzt angesteuerte Kante markieren, wenn Maxim am Ausgangspunkt
    -- blieb oder im Kampf darauf zurueckgesetzt wurde. Bei Vorwaertsbewegung
    -- waere die Kante nicht notwendigerweise die Ursache.
    if px~=a.x or py~=a.y then
        record_event('encounter_unlocated','last='..a.x..':'..a.y..':'..a.dir)
        state.last_move_attempt=nil
        return
    end
    local k=tostring(key(a.x,a.y))..'/'..a.dir
    local n=(state.danger_edges[k] or 0)+1
    state.danger_edges[k]=n
    state.last_battle_origin=string.format('%d:%d:%s:%d:%d',a.x,a.y,a.dir,a.tx,a.ty)
    log('GEGNER-ENGSTELLE: Kante '..state.last_battle_origin..' nach Kampf gesperrt; alternative Route suchen.')
    record_event('encounter_edge_blocked',state.last_battle_origin)
    state.last_move_attempt=nil
end

local function grass_cut(x,y,dir)
    local epoch=state.input_epoch
    local tx,ty=x+dir.dx,y+dir.dy
    local before=tile(tx,ty)
    if before~=0x08 and before~=0x18 and before~=0x28 and before~=0x38 then return true end
    state.last='Gras bei '..tx..','..ty
    log(string.format('Gras %d,%d (%02X): B',tx,ty,before))
    -- Antippen der Richtung richtet Maxim aus (kann je nach Eingabetiming bewegen).
    hold({[dir.name]=true},CFG.GRASS_TURN_FRAMES)
    idle(5)
    if state.input_epoch~=epoch or field_input_blocked() or battle() then return false end
    local nx,ny=pos()
    if nx~=x or ny~=y then return true end -- bewegt: naechste Runde neu planen
    hold({B=true},CFG.GRASS_B_FRAMES) -- SNES B, unabhaengig von Tastaturbelegung
    idle(CFG.GRASS_WAIT_FRAMES)
    local after=tile(tx,ty)
    if after==0x08 or after==0x18 or after==0x28 or after==0x38 then
        log('Gras noch da; erneut pruefen. (B in BizHawk belegt?)')
        return false
    end
    log(string.format('Gras entfernt: %02X -> %02X',before,after or 0))
    record_event('grass_cut',string.format('%d:%d',tx,ty))
    return true
end

local function do_move(dir,gx,gy)
    if field_input_blocked() then return 'paused' end
    local epoch=state.input_epoch
    local chest_mask=r(0x1E733)
    local function interrupted()
        return state.input_epoch~=epoch or r(0x1E733)~=chest_mask or field_input_blocked()
    end
    local x,y=pos()
    local tx,ty=x+dir.dx,y+dir.dy
    if not valid(tx,ty) then return 'blocked' end
    local v=tile(tx,ty)
    state.last_move_attempt={x=x,y=y,tx=tx,ty=ty,dir=dir.name}
    if v==0x08 or v==0x18 or v==0x28 or v==0x38 then
        grass_cut(x,y,dir)
        if battle() then return 'battle' end
        if interrupted() then return 'paused' end
        local nx,ny=pos()
        if nx~=x or ny~=y then return 'moved' end
        if grass_tile(tile(tx,ty)) and tile(tx,ty)%2==0 then
            return 'retry'
        end
    end
    state.last='Laufen '..dir.name
    -- Bei 0x20 (oft Tueren, gelegentlich Wand) wiederholte, getrennte
    -- Bewegungspulse. Die Tueroeffnung und der eigentliche Schritt koennen
    -- zwei getrennte Tasteneingaben erfordern.
    local tries=(basetile(v)==0x20 or is_door_connector(tx,ty)) and CFG.DOOR_EXTRA_TRIES or 2
    for attempt=1,tries do
        for _=1,CFG.MOVE_HOLD_MAX do
            frame({[dir.name]=true})
            if battle() then return 'battle' end
            if interrupted() then return 'paused' end
            local nx,ny=pos()
            if nx~=x or ny~=y then
                idle(CFG.RELEASE_FRAMES)
                return 'moved'
            end
        end
        idle(CFG.DOOR_WAIT_FRAMES)
        if battle() then return 'battle' end
        if interrupted() then return 'paused' end
        local nx,ny=pos()
        if nx~=x or ny~=y then return 'moved' end
        if basetile(v)==0x20 then
            log(string.format('Tuer/Wand? bei (%d,%d), Versuch %d/%d, Zielwert=%02X',
                tx,ty,attempt,tries,tile(tx,ty) or 0))
        end
    end
    -- Bewegungsfehler nicht mit A uebergehen: Truhen und Dialoge werden
    -- ausschliesslich durch ihre jeweiligen Controller bedient.
    if interrupted() then return 'paused' end
    return 'blocked'
end


-- 26.11. [Nutzer]: nach gelungener Flucht bis zu FLEE_RETREAT_STEPS Schritte weg von toedlichen
-- Trupps in der Naehe, erst dann heilen.
-- 02.12. [Nutzer + DE-Laeufe 30.11.-02.12.]: 23 von 34 Fluchten endeten binnen 3 Schritten im naechsten Kampf
-- (oft 0 Schritte: der alte Rueckzug pruefte nur den Kartenrand, lief in Waende/Gras oder neben einen anderen
-- Trupp). Neu: Schrittwahl nach begehbaren Kanten (ohne Gras - B waere eine Aktion - und ohne Treppe), nie auf
-- oder direkt neben einen Gegner (auch den 2. Platz breiter Gegner und den gemerkten Kontakt-Trupp), groesster
-- Abstand zum naechsten Gegner, Summe der Abstaende als Gleichstandsregel, nicht zurueck. Mindestens
-- FLEE_RETREAT_MIN Schritte, dann weiter bis Abstand >= FLEE_RETREAT_SAFE. Danach heilt die Hauptschleife
-- (Menue gesperrt nur bei Gegner direkt daneben).
local function retreat_options(x,y,threats,step_ok,last_dir)
    local opts={}
    for _,dir in ipairs(DIRS) do
        local nx,ny=x+dir.dx,y+dir.dy
        if step_ok(x,y,nx,ny,dir) then
            local near,sum=99,0
            for _,t in ipairs(threats) do
                local d=md(nx,ny,t.x,t.y)
                if t.wide then d=math.min(d,md(nx,ny,t.x+1,t.y)) end
                if d<near then near=d end
                sum=sum+math.min(d,8)
            end
            if near>=2 then
                local score=math.min(near,6)*100+sum
                if last_dir and dir.dx==-last_dir.dx and dir.dy==-last_dir.dy then score=score-150 end
                -- Sackgassen meiden: Weiterwege vom neuen Feld (ohne den Rueckweg) als Gleichstandsregel.
                local onward=0
                for _,d2 in ipairs(DIRS) do
                    if not (d2.dx==-dir.dx and d2.dy==-dir.dy) and step_ok(nx,ny,nx+d2.dx,ny+d2.dy,d2) then
                        onward=onward+1
                    end
                end
                score=score+onward*5-(onward==0 and 80 or 0)
                opts[#opts+1]={dir=dir,near=near,score=score,onward=onward}
            end
        end
    end
    table.sort(opts,function(a,b) return a.score>b.score end)
    return opts
end
local function retreat_step_ok(x,y,nx,ny,dir)
    if not in_map_region(nx,ny) then return false end
    local gx,gy=stairs()
    if nx==gx and ny==gy then return false end
    if not edge_allowed(x,y,nx,ny,dir) or edge_is_blocked(x,y,dir) then return false end
    local v=tile(nx,ny)
    if v==0x08 or v==0x18 or v==0x28 or v==0x38 then return false end
    local dest=basetile(v)
    return is_door_lane(nx,ny) or (CFG.EDGE_WALLS and (walk_tile(v) or is_door_portal(nx,ny)))
        or (is_door_portal(nx,ny) and (dest==0 or dest==0x10 or dest==0x20)) or dest==0
end
local function retreat_threats(x,y)
    local out,seen={}, {}
    local function add(i)
        if seen[i] then return end
        local ex,ey=r(0x06BA+i),r(0x06E2+i)
        if in_map_region(ex,ey) and md(x,y,ex,ey)<=8 then
            seen[i]=true
            out[#out+1]={x=ex,y=ey,slot=i,wide=math.floor(r(0x1E216+i)/2)%2==1}
        end
    end
    for i=8,39 do if r(0x0622+i)==0x00 then add(i) end end
    for _,i in ipairs(state.contact_slots or {}) do add(i) end
    return out
end
local function nearest_threat(x,y,threats)
    local near=99
    for _,t in ipairs(threats) do
        local d=md(x,y,t.x,t.y)
        if t.wide then d=math.min(d,md(x,y,t.x+1,t.y)) end
        if d<near then near=d end
    end
    return near
end
state.flee_retreat=function()
    -- Messung fuer die "freie erste Bewegung": Zustand/Zeitgeber der Kontakt-Slots direkt nach der Flucht.
    local diag={}
    for _,i in ipairs(state.contact_slots or {}) do
        diag[#diag+1]=string.format('%d:%02X:%d',i,r(0x0622+i),r(0x1E3C6+i))
    end
    -- 02.12. [Nutzer, Lauf 201408 Etage 70]: Kontaktstelle + Trupp merken (siehe repeat_flee_spot).
    do
        local cx,cy=pos()
        local slots={}
        for _,i in ipairs(state.contact_slots or {}) do slots[i]=true end
        state.flee_spots=state.flee_spots or {}
        table.insert(state.flee_spots,{floor=state.floor,x=cx,y=cy,slots=slots})
    end
    local moved,last_dir,why=0,nil,'max'
    for _=1,CFG.FLEE_RETREAT_STEPS do
        if battle() or field_input_blocked() then why='battle_or_menu';break end
        local x,y=pos()
        local threats=retreat_threats(x,y)
        local near=nearest_threat(x,y,threats)
        if #threats==0 then why='clear';break end
        if moved>=(CFG.FLEE_RETREAT_MIN or 3) and near>=(CFG.FLEE_RETREAT_SAFE or 3) then why='safe';break end
        local opts=retreat_options(x,y,threats,retreat_step_ok,last_dir)
        if #opts==0 then why='no_option';break end
        local stepped=false
        for _,o in ipairs(opts) do
            local gx,gy=stairs()
            local res=do_move(o.dir,gx,gy)
            if res=='moved' then stepped=true;moved=moved+1;last_dir=o.dir;break end
            if res=='battle' or res=='paused' then break end
        end
        if not stepped then why=battle() and 'battle' or 'blocked';break end
    end
    local x,y=pos()
    local near=nearest_threat(x,y,retreat_threats(x,y))
    record_event('flee_retreat',string.format('steps=%d;x=%d;y=%d;near=%d;why=%s;contact=%s',moved,x,y,near,why,
        table.concat(diag,',')))
    log('Nach der Flucht '..moved..' Schritt(e) vom Trupp weg (naechster Gegner '..near..' Felder).')
    state.last_flee={floor=state.floor,x=x,y=y,moved=moved}
end

local function signature()
    local gx,gy=stairs();local sx,sy=spawn()
    return string.format('%d,%d/%d,%d',gx,gy,sx,sy)
end
-- Verstecktes Heilfeld (12.11.). Nur Lesen: Header-Position, Kachel, Partywerte.
local HEAL_TILE_TILES={[0x08]=true,[0x18]=true,[0x00]=true,[0x10]=true}
local function heal_tile()
    if not CFG.AUTO_HEAL_TILE then return nil,'disabled' end
    local hx,hy=r(0x1E6AD),r(0x1E6AE)
    if hx==0xFF and hy==0xFF then return nil,'none' end
    if not valid(hx,hy) or not in_map_region(hx,hy) then return nil,'invalid_position' end
    local key=signature()..':'..hx..':'..hy
    if state.heal_tiles_used[key] then return nil,'used' end
    -- Gras vor dem Schnitt, Boden/Oberrand danach. Alles andere: kein Ziel.
    if not HEAL_TILE_TILES[tile(hx,hy)] then return nil,'unexpected_tile' end
    return hx,hy,key
end
local function party_hp()
    local hp,mx,low=0,0,1
    for i=0,math.min(r(0x0A7A),4)-1 do
        local id=r(0x0A7B+i);local p=r(0x0A80+2*i)+256*r(0x0A81+2*i)
        if id<=6 and p==0x0BAD+id*0xBE then
            local h=r(p+0x11)+256*r(p+0x12);local m=r(p+0x25)+256*r(p+0x26)
            local fallen=h==0 or math.floor(r(p+0x0F)/4)%2==1
            if m>0 and not fallen then hp=hp+h;mx=mx+m;low=math.min(low,h/m) end
        end
    end
    return hp,mx,low
end
-- 14.11. Blickrichtung je Actor-Slot [DE gemessen]: 0 unten, 2 links, 4 oben, 6 rechts.
local FACING={[0]={dx=0,dy=1},[2]={dx=-1,dy=0},[4]={dx=0,dy=-1},[6]={dx=1,dy=0}}
local function facing(slot) return FACING[r(0x0692+slot)],r(0x0692+slot) end
local DIR_CODE={Down=0,Left=2,Up=4,Right=6}
-- Fuer Kampfprotokolle: Maxims Blickrichtung und die der Gegner im Abstand <=1.
local function contact_facing()
    local x,y=r(0x06BA),r(0x06E2)
    local parts={'p:'..r(0x0692)}
    for i=8,39 do
        if r(0x0622+i)==0x00 then
            local ex,ey=r(0x06BA+i),r(0x06E2+i)
            if math.abs(ex-x)+math.abs(ey-y)<=1 then
                parts[#parts+1]=string.format('%d:%d,%d:%d',i,ex-x,ey-y,r(0x0692+i))
            end
        end
    end
    return ';facing='..table.concat(parts,'|')
end
-- Gegnerjagd: liefert Ziel und Pfad aus der vorhandenen Truhen-Wegsuche (kein Zusatz-BFS
-- je Gegner). Nur Fruehphase, gute Gesundheit, begrenzte Zuege.
local CORE_IDS={}
for _,id in ipairs(CFG.HUNT_CORE_IDS or {}) do CORE_IDS[id]=true end
-- Feld-Slots, deren Gegnergruppe eine Core-Art enthaelt (Slot -> Eintrag).
-- 29.11. Stufenziel je Etage (CFG.LEVEL_TARGETS, linear) gegen die niedrigste Stufe der lebenden Gruppe.
local function level_target(floor)
    local t=CFG.LEVEL_TARGETS
    if not t or not floor or #t==0 then return nil end
    if floor<=t[1].floor then return t[1].level end
    for k=2,#t do
        if floor<=t[k].floor then
            local a,b=t[k-1],t[k]
            return a.level+(b.level-a.level)*(floor-a.floor)/(b.floor-a.floor)
        end
    end
    return t[#t].level
end
local function level_behind(o,floor)
    local need=level_target(floor)
    if not need or not o or not o.party then return false end
    local low
    for _,c in ipairs(o.party) do
        if c.valid~=false and (c.hp or 0)>0 and c.level then low=math.min(low or 99,c.level) end
    end
    if not low then return false end
    return low<math.floor(need),low,need
end
local function core_slots(o,field_encounters)
    local out={}
    if not CFG.HUNT_CORES or not field_encounters then return out end
    local ok,list=pcall(field_encounters,r,o)
    if not ok or type(list)~='table' then return out end
    -- 29.11. [Nutzer + Speedrun-Praxis]: "Hydras farmen" - Gruppen mit einer Art aus HUNT_DROP_TARGETS
    -- wie Kerne jagen, solange das Zielitem fehlt (Beutel oder angelegt). Toedliche Trupps bleiben aus.
    local function owned(id)
        if ((o.inventory or {})[id] or 0)>0 then return true end
        for _,p in ipairs(o.party or {}) do
            for _,q in ipairs(p.equipment or {}) do if q.id==id then return true end end
        end
        return false
    end
    -- 02.12. [Nutzer]: Hydras nur mit farm_ready (Eiszauber, 2 Todeswaffen, alle volle KP); andere Drop-Ziele
    -- wie bisher, aber ohne Ausnahme fuer toedliche Trupps (strict=false -> risky in choose_hunt).
    local ready=nil
    -- 06.12. [Nutzer]: Trupp aus genau 2 Rostdrachen als Farmziel (IP fuer den Endgegner).
    local ipf=IPF.wanted() and IPF.ready()
    for _,e in ipairs(list) do
        if ipf and IPF.group(e.ids) then
            e.farm=true;e.strict=true;e.ipfarm=true;out[e.slot]=e
        else
            for _,id in ipairs(e.ids) do
                local want=CFG.HUNT_DROP_TARGETS and CFG.HUNT_DROP_TARGETS[id]
                if CORE_IDS[id] then out[e.slot]=e;break end
                if want and not owned(want) then
                    if not farm_strict(id) then e.farm=true;out[e.slot]=e;break end
                    if ready==nil then ready=farm_ready(o) end
                    if ready then e.farm=true;e.strict=true;out[e.slot]=e;break end
                end
            end
        end
    end
    return out
end
local STALK_PATTERNS={[0x0B]=3} -- Muster -> Periode (Aktionen bis zum naechsten Zug)
local function choose_hunt(o,analysis,loot_choice,x,y,dungeon_floor,floor_key,field_encounters)
    if not analysis or not analysis.path_to then return nil end
    -- 02.12. [Nutzer]: Kloetze immer aufsuchen (nur 12 Etagen: 11-13, 32-34, 41-43, 58-60), auch ohne
    -- "Gegner jagen" und im Tiefenmodus. Normale Gegner/Farmziele nur mit AUTO_HUNT und nicht im Tiefenmodus.
    local normal=CFG.AUTO_HUNT and not deep_mode()
    if not normal and not CFG.HUNT_CORES then return nil end
    local clear=normal and CFG.CLEAR_UNTIL_FLOOR and dungeon_floor~=nil and dungeon_floor<=CFG.CLEAR_UNTIL_FLOOR
    local early=clear or normal and dungeon_floor~=nil and dungeon_floor<=CFG.HUNT_UNTIL_FLOOR
    -- 29.11.: unter dem Stufenziel weiter gewoehnliche Gegner jagen (strenge Gesundheitsgrenzen).
    local behind,lvl,need=level_behind(o,dungeon_floor)
    if behind and not early and normal then
        early=true
        if state.level_behind_floor~=floor_key then
            state.level_behind_floor=floor_key
            record_event('level_behind',string.format('floor=%s;level=%d;target=%.1f',tostring(dungeon_floor),lvl,need))
        end
    end
    local cores=core_slots(o,field_encounters)
    -- 05.12. [Nutzer: Hydra-/Krebssteine farmen] CFG.FARM_IN_DEEP: Farmziele auch im Tiefenmodus (mit AUTO_HUNT).
    local farm_ok=normal or (CFG.AUTO_HUNT and CFG.FARM_IN_DEEP)
    if not farm_ok then for k,e in pairs(cores) do if e.farm then cores[k]=nil end end end
    if not early and not next(cores) then return nil end
    local h=state.hunt
    if not h or h.floor_key~=floor_key then
        h={floor_key=floor_key,moves=0,target=nil,target_moves=0,off=false};state.hunt=h
    end
    if h.off or not o.party_valid then return nil end
    if h.off_until and (state.actions or 0)<h.off_until then
        -- 05.12. [Nutzer: "Paraklotze muss er mitnehmen"]: kurz vor der Treppe Pause aufheben -> Ziele nochmal pruefen.
        local sx1,sy1=stairs()
        if md(x,y,sx1,sy1)>3 then return nil end
        h.off_until=nil
    end
    local hp,mx,low=0,0,1
    for _,c in ipairs(o.party) do
        if not c.valid or c.max_hp==0 then return nil end
        if c.hp==0 or math.floor(c.status/4)%2==1 then return nil end
        low=math.min(low,c.hp/c.max_hp)
        hp=hp+c.hp;mx=mx+c.max_hp
    end
    if mx==0 then return nil end
    -- Normale Gegner: nur Fruehphase, strenge Gesundheit, eigenes Etagenbudget.
    -- 22.11. [Nutzer]: im Raeummodus (bis Etage 20) keine KP-Schwelle - alle Gegner bekaempfen.
    -- Toedliche Trupps bleiben ausgenommen (siehe risky unten); ein Gefallener stoppt weiter.
    early=early and h.moves<(clear and CFG.CLEAR_HUNT_MAX_MOVES_FLOOR or CFG.HUNT_MAX_MOVES_FLOOR)
        and (clear or low>=CFG.HUNT_MEMBER and hp/mx>=CFG.HUNT_PARTY)
    local core_ok=h.moves<CFG.HUNT_CORE_MAX_MOVES_FLOOR and low>=CFG.HUNT_CORE_MEMBER and hp/mx>=CFG.HUNT_CORE_PARTY
    if not early and not core_ok then return nil end
    local best
    -- 27.11. [Nutzer, DE-Lauf 222834]: beim Jagen auf die Treppe gelaufen -> Etage mit Truhen/Gegnern
    -- verlassen. Die Wegsuche geht nie *ueber* die Treppe, ein Jagdweg durfte aber auf ihr enden
    -- (Gegner/Nachbarfeld/Feld dahinter = Treppe). Solche Wege nie nehmen.
    local sx0,sy0=stairs()
    local function touches_stairs(path)
        if not path then return false end
        local cx,cy=x,y
        for _,d in ipairs(path) do
            cx,cy=cx+d.dx,cy+d.dy
            if cx==sx0 and cy==sy0 then return true end
        end
        return false
    end
    -- Gerader Anlauf auf (ex,ey): Nachbarfeld a und Feld b davor in Richtung d; Weg nach b, dann d,d.
    -- Steht Maxim schon auf a und blickt in d: nur noch der Schritt. only = nur diese Richtung.
    local function straight_approach(ex,ey,only)
        local me=r(0x0692)
        local best
        for _,d in ipairs(DIRS) do
            if not only or (d.dx==only.dx and d.dy==only.dy) then
                local ax,ay=ex-d.dx,ey-d.dy
                local q
                if ax==x and ay==y then
                    if me==DIR_CODE[d.name] then q={d} end
                elseif in_map_region(ax,ay) and analysis.path_to(ax,ay) then
                    local bx2,by2=ax-d.dx,ay-d.dy
                    local bp=(bx2==x and by2==y) and {} or analysis.path_to(bx2,by2)
                    if bp and not touches_stairs(bp) then
                        local cx,cy,bad=x,y,false
                        for _,st in ipairs(bp) do
                            cx,cy=cx+st.dx,cy+st.dy
                            if (cx==ex and cy==ey) or (cx==ax and cy==ay) then bad=true;break end
                        end
                        if not bad then
                            q={};for k,st in ipairs(bp) do q[k]=st end
                            q[#q+1]=d;q[#q+1]=d
                        end
                    end
                end
                if q and (not best or #q<#best) then best=q end
            end
        end
        return best
    end
    local rooms=treasure_boxes()
    for i=8,39 do
        local ex,ey=r(0x06BA+i),r(0x06E2+i)
        local core=cores[i]~=nil and core_ok
        local limit=core and CFG.HUNT_CORE_MAX_STEPS or clear and CFG.CLEAR_HUNT_MAX_STEPS
            or loot_choice and CFG.HUNT_MAX_STEPS_WITH_LOOT or CFG.HUNT_MAX_STEPS
        local target_limit=core and CFG.HUNT_CORE_MAX_MOVES_TARGET or clear and CFG.CLEAR_HUNT_MAX_MOVES_TARGET
            or CFG.HUNT_MAX_MOVES_TARGET
        local risky=false
        if state.enemy_danger and not TESTRAUM then -- Testraum: Stand wird neu geladen, nichts ist toedlich
            -- 22.11.: toedliche Trupps nie jagen, auch keine Kloetze-Gruppen mit toedlichen Begleitern.
            -- 02.12. [Nutzer]: Kloetze auch im Tiefenmodus - dort zaehlt nur das echte Kampfmodell.
            local _,dangerous,deadly=(core and not cores[i].farm and state.enemy_danger_base or state.enemy_danger)(i)
            -- 29.11. [Nutzer]: Hydras trotzdem farmen, wenn wir das Werkzeug haben (angelegte Todeswaffe
            -- oder ein lebender Eiszauber-Kenner); sonst wie bisher nicht.
            -- 02.12. [Nutzer]: nur noch Hydras unter farm_ready (strict); andere Drop-Ziele nie toedlich jagen.
            local farm=core and cores[i].farm and cores[i].strict and (cores[i].ipfarm or farm_ready(o))
            risky=(deadly and not farm) or (not core and dangerous) or false
        end
        -- 29.11. Testraum mit Lauern: nur Gegner mit Lauer-Muster (sonst lief er zum Gegner weiter oben).
        if TESTRAUM and CFG.HUNT_STALK and not STALK_PATTERNS[r(0x070A+i)] then risky=true end
        -- 02.12. [Nutzer]: keine Jagd im Schatzraum und keine auf einen Trupp, neben dem ein zweiter steht
        -- (nach dem Kampf stuende der zweite neben uns - kein Heilen, Kettenkampf).
        -- 02.12. [Nutzer]: Kloetze immer; einzige Abwaegung ab Etage 58 (CFG.HUNT_CORE_ROOM_CHECK_FROM): im
        -- Schatzraum bzw. mit zweitem Trupp daneben nur, wenn kein anderer Trupp im Umkreis steht.
        local real_core=core and not cores[i].farm
        if real_core and not risky and not TESTRAUM and r(0x0622+i)==0x00 then
            if dungeon_floor and dungeon_floor>=(CFG.HUNT_CORE_ROOM_CHECK_FROM or 58)
                and in_boxes(rooms,ex,ey) and other_group_near(i,ex,ey,CFG.MULTI_GUARD_RANGE) then risky=true end
        elseif not risky and not TESTRAUM and r(0x0622+i)==0x00 then
            if in_boxes(rooms,ex,ey) then risky=true
            elseif CFG.MULTI_GUARD and other_group_near(i,ex,ey,CFG.MULTI_GUARD_RANGE) then risky=true end
        end
        if (core or early) and not risky and r(0x0622+i)==0x00 and in_map_region(ex,ey) and (h.target~=i or h.target_moves<target_limit)
            and not (h.given_up and h.given_up[i]) then
            local p=analysis.path_to(ex,ey)
            if touches_stairs(p) then p=nil end
            -- 19.11. [DE, run_20261119_123156 Etage 11]: ein Lavaklotz floh auf die Wandkachel 20
            -- (7,52); die Truhen-Wegsuche betritt 20 nie -> kein Weg, Klotz verpasst. Dann das
            -- naechste erreichbare Nachbarfeld nehmen und von dort in den Gegner laufen.
            -- [Annahme] Der Kontakt loest auch so den Kampf aus; sonst begrenzen target_moves.
            local adjacent=false
            if not p then
                for _,d in ipairs(DIRS) do
                    local nx,ny=ex-d.dx,ey-d.dy
                    if nx==x and ny==y then p={d};break end
                    local q=analysis.path_to(nx,ny)
                    if q and touches_stairs(q) then q=nil end
                    if q and (not p or #q+1<#p) then
                        local full={};for k,step in ipairs(q) do full[k]=step end
                        full[#full+1]=d
                        p=full
                    end
                end
                if p and touches_stairs(p) then p=nil end
                adjacent=p~=nil
            end
            -- 28.11. Gegner am Weg zum Truhenziel (nur normale Gegner).
            local extra=nil
            local lr=loot_choice and loot_choice.route
            if p and not core and CFG.HUNT_ON_WAY_EXTRA and lr and lr.steps and lr.x and analysis.steps_between then
                local between=analysis.steps_between(ex,ey,lr.x,lr.y)
                if not between then
                    -- Gegner auf nicht begehbarem Feld: ueber das Ende des Weges messen
                    local cx,cy=x,y
                    for _,d in ipairs(p) do cx,cy=cx+d.dx,cy+d.dy end
                    between=analysis.steps_between(cx,cy,lr.x,lr.y)
                end
                extra=between and (#p+between-lr.steps) or math.huge
                if extra>CFG.HUNT_ON_WAY_EXTRA then p=nil end
            end
            if p and #p>0 and #p<=limit then
                local choice={slot=i,x=ex,y=ey,path=p,behind=false,core=core,adjacent=adjacent or nil,
                    ids=core and table.concat(cores[i].ids,'/') or nil,extra=extra}
                local f=not adjacent and CFG.HUNT_FROM_BEHIND and facing(i)
                if f then
                    local bx,by=ex-f.dx,ey-f.dy
                    if bx==x and by==y then
                        choice.behind=true -- schon hinter dem Gegner: direkt hinein
                    else
                        local bp=analysis.path_to(bx,by)
                        -- Der Weg zum Feld dahinter darf nicht vorher durch den Gegner fuehren.
                        local through=false
                        if bp then
                            local cx,cy=x,y
                            for _,d in ipairs(bp) do
                                cx,cy=cx+d.dx,cy+d.dy
                                if cx==ex and cy==ey then through=true;break end
                            end
                        end
                        local into -- vom Feld dahinter in Blickrichtung des Gegners auf ihn
                        for _,d in ipairs(DIRS) do if d.dx==f.dx and d.dy==f.dy then into=d end end
                        if bp and not through and into and #bp+1<=#p+CFG.HUNT_BEHIND_EXTRA and not touches_stairs(bp) then
                            local q={};for k,d in ipairs(bp) do q[k]=d end
                            q[#q+1]=into
                            choice.path,choice.behind=q,true
                        end
                    end
                end
                -- 29.11. Gerader Anlauf (siehe HUNT_STRAIGHT); bei Jagd von hinten zuerst aus Blickrichtung.
                if CFG.HUNT_STRAIGHT and not adjacent then
                    local sp=f and CFG.HUNT_FROM_BEHIND and straight_approach(ex,ey,f) or nil
                    if sp then choice.behind=true else sp=straight_approach(ex,ey,nil) end
                    if sp and #sp<=#p+CFG.HUNT_STRAIGHT_EXTRA then choice.path=sp;choice.straight=true end
                end
                -- Cores vor normalen Gegnern, sonst der kuerzeste Weg (bisheriges Ziel mit Bonus).
                local function eff(c) return #c.path-(c.slot==h.target and (CFG.HUNT_STICKY or 0) or 0) end
                -- 29.11. Lauer-Modus: Gegner mit bekanntem Lauer-Muster (Hydras) vor allen anderen.
                choice.stalkable=(CFG.HUNT_STALK and STALK_PATTERNS[r(0x070A+i)]~=nil) or nil
                if not best or choice.stalkable and not best.stalkable
                    or (choice.stalkable==best.stalkable) and (choice.core and not best.core
                    or choice.core==best.core and eff(choice)<eff(best)) then best=choice end
            end
        end
    end
    -- Naeheres zuerst: eine naehere Truhe geht vor (im Raeummodus kommt der Gegner danach dran).
    if best and not best.core and loot_choice and loot_choice.route and loot_choice.route.steps
        and #best.path>=loot_choice.route.steps then return nil end
    if not best then return nil end
    best.clear=clear or nil
    if h.target~=best.slot then h.target=best.slot;h.target_moves=0;h.best_len=nil end
    -- 06.12. [Nutzer: "moeglichst Erstschlag"]: Rostdrachen-Farmziel nur von hinten (siehe dodge_vm).
    h.ipfarm_target=cores[best.slot]~=nil and cores[best.slot].ipfarm or nil
    -- 02.12. [Nutzer, DE-Lauf 184021 Etage 58]: Klotz 2 Felder vor dem Ziel aufgegeben - gezaehlt waren auch
    -- Ausweichschritte, Fluchtrueckzuege und Zwischenkaempfe. Jetzt zaehlen nur Zuege ohne neuen Bestabstand.
    local len=#best.path
    if not h.best_len or len<h.best_len then h.best_len=len;h.target_moves=0 end
    return best
end
-- 30.11. Zufall [US-Decomp system/random.c; DE Testraum 30.11.: 60 Bilder ohne Eingabe -> Zeiger unveraendert]:
-- Tabelle 7E:0521 (55 Bytes), Zeiger 7E:0559; naechstes Byte = Tabelle[Zeiger+1], nach 0x36 Neufuellung
-- (XOR mit Abstand 31/24). Zufall(n) = Byte*n/256. Laeuft nur bei Aktionen weiter -> vorhersagbar.
-- [DE, Testraum 30.11., 6/6 sichtbare + 4/4 gesperrte Zuege]: Muster 0B waehlt die Richtung mit Zufall(4):
-- 0 hoch, 1 runter, 2 links, 3 rechts; gesperrt -> nur Blick.
local RNG_DIR={[0]={name='Up',dx=0,dy=-1},[1]={name='Down',dx=0,dy=1},[2]={name='Left',dx=-1,dy=0},[3]={name='Right',dx=1,dy=0}}
local function rng_read()
    local t={}
    for k=0,54 do t[k]=r(0x0521+k) end
    return t,r(0x0559)
end
-- Byte n Schritte nach dem Stand (t,idx); Tabelle wird kopiert, Neufuellung wie im Spiel.
local function rng_peek(t,idx,n)
    local c={};for k=0,54 do c[k]=t[k] end
    local b
    for _=1,n do
        idx=idx+1
        if idx>=0x37 then
            for i=0,23 do c[i]=c[i]~c[i+31] end
            for i=24,54 do c[i]=c[i]~c[i-24] end
            idx=0
        end
        b=c[idx]
    end
    return b
end
local function rng_dir(t,idx,n)
    local b=rng_peek(t,idx,n)
    return b and RNG_DIR[math.floor(b*4/256)] or nil
end
-- 29.11. Gegnerphase: nach jeder Entscheidung Lage/Blick der Feldgegner mit dem letzten Stand vergleichen.
-- since[slot] = unsere Aktionen seit seinem letzten Zug (Schritt oder Drehung); seen = Phase bekannt.
local function phase_update()
    local ph=state.phase
    if not ph then ph={snap={},since={},seen={},act=state.act_n or 0};state.phase=ph end
    local d=(state.act_n or 0)-ph.act
    ph.act=state.act_n or 0
    local rt,ridx=rng_read()
    ph.delta=ph.delta or {};ph.kvote=ph.kvote or {}
    local used=ph.rng_idx and (ridx-ph.rng_idx)%0x37 or nil
    for i=8,39 do
        if r(0x0622+i)==0x00 then
            local sig=r(0x06BA+i)..','..r(0x06E2+i)..','..r(0x0692+i)
            -- Verbrauch der letzten Aktion je Phase merken (nur bei genau einer Aktion).
            if d==1 and used and ph.since[i] and STALK_PATTERNS[r(0x070A+i)] then
                ph.delta[i]=ph.delta[i] or {};ph.delta[i][ph.since[i]]=used
            end
            -- 30.11. [DE Testraum F3]: ein Zug erscheint oft zweigeteilt - erst der Blick (nach unserer Aktion
            -- sichtbar), die neue Lage erst nach der naechsten. Folgt auf eine reine Drehung (since<=1) ein
            -- Schritt in genau diese Blickrichtung, ist das derselbe Zug: Phase nicht erneut auf 0 setzen.
            local same_move=false
            if ph.snap[i] and ph.snap[i]~=sig and ph.turned and ph.turned[i] and (ph.since[i] or 9)<=1 then
                local ox,oy,of=ph.snap[i]:match('^(%d+),(%d+),(%d+)$')
                local fd=FACING[r(0x0692+i)]
                if ox and tonumber(of)==r(0x0692+i) and fd and r(0x06BA+i)-tonumber(ox)==fd.dx
                    and r(0x06E2+i)-tonumber(oy)==fd.dy then same_move=true end
            end
            if same_move then
                ph.turned[i]=nil
                ph.since[i]=(ph.since[i] or 0)+d
            elseif ph.snap[i] and ph.snap[i]~=sig then
                ph.turned=ph.turned or {}
                local ox,oy=ph.snap[i]:match('^(%d+),(%d+),')
                ph.turned[i]=(ox and tonumber(ox)==r(0x06BA+i) and tonumber(oy)==r(0x06E2+i)) or nil
                -- Kalibrieren: welches der in dieser Aktion verbrauchten Bytes erklaert die neue Blickrichtung?
                if d==1 and used and ph.rng_t and STALK_PATTERNS[r(0x070A+i)] then
                    local fnew=r(0x0692+i)
                    for k=1,math.max(used,1) do
                        local dd=rng_dir(ph.rng_t,ph.rng_idx,k)
                        if dd and DIR_CODE[dd.name]==fnew then
                            ph.kvote[i]=ph.kvote[i] or {};ph.kvote[i][k]=(ph.kvote[i][k] or 0)+1
                            ph.klast=ph.klast or {};ph.klast[i]=k
                        end
                    end
                end
                ph.since[i]=0;ph.seen[i]=true
            elseif ph.since[i] then
                if d>=1 and ph.turned then ph.turned[i]=nil end -- Schritt kam nicht: gesperrt
                ph.since[i]=ph.since[i]+d
                -- 0-0-1 gegen Wand/Truhe ohne Blickwechsel: unsichtbarer Zug, Phase laeuft weiter.
                if r(0x070A+i)==0x0B and ph.since[i]>=3 then ph.since[i]=ph.since[i]%3 end
            else ph.since[i]=0 end
            ph.snap[i]=sig
            -- 30.11. [US-Decomp memory_map 7F:E3C6 "per-slot timer ... dispatches when it reaches zero";
            -- DE Testraum F3]: zaehlt je unserer Aktion 2,1,0; bei 0 zieht er mit unserer naechsten Aktion -
            -- egal ob Schritt oder Schlag. Aktionen zaehlen versagte bei gemischten Schritten/Schlaegen.
            local per=STALK_PATTERNS[r(0x070A+i)]
            local tm=r(0x1E3C6+i)
            -- [DE Testraum F3 212244, Spur]: der Zug faellt in die Aktion, in der t von 1 auf 0 springt.
            -- t=0: gerade gezogen (since 0), t=2: since 1, t=1: zieht mit der naechsten Aktion (since 2).
            if per and tm<=per-1 then ph.since[i]=(per-tm)%per;ph.seen[i]=true end
        else ph.snap[i]=nil;ph.since[i]=nil;ph.seen[i]=nil end
    end
    ph.rng_t,ph.rng_idx=rt,ridx
end
-- Vorhersage der naechsten Zugrichtung eines Lauer-Gegners. Versatz k = welches Byte seiner Zugaktion
-- (kalibriert; ohne Beleg: das letzte Byte dieser Aktion, wie in der DE-Messung). Liefert dd,quelle.
local function predict_dir(slot)
    local ph=state.phase
    if not ph or not ph.seen[slot] or not ph.since[slot] then return nil end
    local since=ph.since[slot]
    local dl=ph.delta and ph.delta[slot] or {}
    local k
    local votes=ph.kvote and ph.kvote[slot]
    if votes then
        local best
        for kk,v in pairs(votes) do if not best or v>votes[best] then best=kk end end
        k=best
    end
    k=k or dl[2] or 2
    local t,idx=rng_read()
    if since==2 then return rng_dir(t,idx,k),'k'..k end
    if since==1 and dl[1] then return rng_dir(t,idx,dl[1]+k),'k'..k..'+'..dl[1] end
    return nil
end
-- Plan gegen ein Lauer-Muster. Rueckgabe: 'go',Pfad (Ende = Hineinlaufen) | 'move',Pfad | 'swing' | nil.
local function stalk_plan(analysis,x,y,slot)
    -- 30.11. [Nutzer]: "Treppe blockieren, waehrend wir Gegner engagen" - der Bot lief beim Lauern auf die
    -- Treppe und griff dann auf der naechsten Etage an. Kein Lauer-Weg endet auf oder fuehrt ueber die Treppe.
    local sx0,sy0=stairs()
    local function pto(cx,cy)
        if cx==sx0 and cy==sy0 then return nil end
        local q=analysis and analysis.path_to and analysis.path_to(cx,cy)
        if not q then return nil end
        local px,py=x,y
        for _,st in ipairs(q) do
            px,py=px+st.dx,py+st.dy
            if px==sx0 and py==sy0 then return nil end
        end
        return q
    end
    local period=STALK_PATTERNS[r(0x070A+slot)]
    if not period or not analysis or not analysis.path_to then return nil end
    local ph=state.phase
    local since=ph and ph.seen[slot] and ph.since[slot] or nil
    local ax,ay=r(0x06BA+slot),r(0x06E2+slot)
    -- 30.11. [DE Testraum F3]: Zug erscheint zweigeteilt (erst Blick, eine Aktion spaeter die Lage). Hat er
    -- sich gerade gedreht und ist das Feld davor frei, rechnen wir ihn schon dort.
    do
        local tf=FACING[r(0x0692+slot)]
        if tf and ph and ph.turned and ph.turned[slot] then
            local wide=math.floor(r(0x1E216+slot)/2)%2==1
            local free=true
            local cells={{ax,ay}}
            if wide then cells[2]={ax+1,ay} end
            for _,t in ipairs(cells) do
                local nx,ny=t[1]+tf.dx,t[2]+tf.dy
                local inside=false
                for _,u in ipairs(cells) do if u[1]==nx and u[2]==ny then inside=true end end
                if not inside then
                    local v=tile(nx,ny)
                    if v==nil or not walk_tile(v) or grass_tile(v) then free=false end
                    if CFG.EDGE_WALLS then
                        local here=tile(t[1],t[2])
                        if tf.dy==-1 and wall_top(here) or tf.dy==1 and wall_top(v)
                            or tf.dx==-1 and wall_left(here) or tf.dx==1 and wall_left(v) then free=false end
                    end
                end
            end
            if free then ax,ay=ax+tf.dx,ay+tf.dy;state.stalk_pending=true else state.stalk_pending=nil end
        else state.stalk_pending=nil end
    end
    -- [DE Aufnahme 220224]: Kontakt auch ueber das Feld rechts vom Anker (Groesse 7F:E216 Bit 1).
    local foot={{ax,ay}}
    if math.floor(r(0x1E216+slot)/2)%2==1 then foot[2]={ax+1,ay} end
    local function infoot(cx,cy)
        for _,t in ipairs(foot) do if t[1]==cx and t[2]==cy then return true end end
        return false
    end
    local function dist(cx,cy)
        local m=99
        for _,t in ipairs(foot) do m=math.min(m,md(cx,cy,t[1],t[2])) end
        return m
    end
    local function clean(q)
        local cx,cy=x,y
        for _,st in ipairs(q) do
            cx,cy=cx+st.dx,cy+st.dy
            if infoot(cx,cy) then return false end
        end
        return true
    end
    -- 29.11. [DE Testraum 223129 + US-Decomp field_actor_contact.c]: Steht ein Gegner direkt neben Maxim,
    -- loest JEDE Aktion (Schritt in jede Richtung, Schlag, R-Drehen) den Kampf aus, mit Maxims bisherigem
    -- Blick. Also nie neben ihn geraten - ausser mit dem letzten, geraden Schritt hinter ihn.
    -- [Nutzer]: "so nah wie moeglich, aber so viel Abstand, dass wenn sie auf ihn zugeht, noch 1 Feld bleibt"
    -- = Abstand 3 (2 freie Felder). Nach ihrem Zug: von 3 dahinter Schritt, Schritt, Taste (wie Aufnahme 220224).
    -- 30.11. [DE Testraum F3: 2 Basilisken + Glotzer]: statt beim ersten anderen Gegner abzubrechen, jeden
    -- anderen Feldgegner mit seiner Regel als Gefahr rechnen. Ein Feld ist unsicher, wenn er dort neben
    -- Maxim stehen kann, bevor wir wieder handeln (daneben loest jede Aktion den Kampf aus).
    -- 0B: zieht er nicht -> Abstand >=2; zieht er -> Vorhersage (neue Lage >=2) oder >=3.
    -- 0x15 Glotzer (gleiche Zeile: 2 Schritte) / 0x14 Bueffel (gleiche Spalte): dort >=4, sonst >=3.
    -- Andere Muster: >=3.
    local others={}
    for i=8,39 do
        if i~=slot and r(0x0622+i)==0x00 then
            local ex,ey=r(0x06BA+i),r(0x06E2+i)
            if in_map_region(ex,ey) and md(x,y,ex,ey)<=10 then
                local tfi=FACING[r(0x0692+i)]
                if tfi and state.phase and state.phase.turned and state.phase.turned[i] then
                    local v=tile(ex+tfi.dx,ey+tfi.dy)
                    local here=tile(ex,ey)
                    local edge=CFG.EDGE_WALLS and (tfi.dy==-1 and wall_top(here) or tfi.dy==1 and wall_top(v)
                        or tfi.dx==-1 and wall_left(here) or tfi.dx==1 and wall_left(v))
                    if v~=nil and walk_tile(v) and not grass_tile(v) and not edge then ex,ey=ex+tfi.dx,ey+tfi.dy end
                end
                local of={{ex,ey}}
                if math.floor(r(0x1E216+i)/2)%2==1 then of[2]={ex+1,ey} end
                local o={slot=i,foot=of,pat=r(0x070A+i)}
                local ps=state.phase and state.phase.seen[i] and state.phase.since[i]
                if STALK_PATTERNS[o.pat] and ps and ps<STALK_PATTERNS[o.pat]-1 then o.still=true
                elseif STALK_PATTERNS[o.pat] and ps then
                    local D=predict_dir(i)
                    if D then
                        o.next={}
                        local blocked_o=false
                        for _,t in ipairs(of) do
                            local v=tile(t[1]+D.dx,t[2]+D.dy)
                            if v==nil or not walk_tile(v) or grass_tile(v) then blocked_o=true end
                        end
                        for _,t in ipairs(of) do o.next[#o.next+1]=blocked_o and {t[1],t[2]} or {t[1]+D.dx,t[2]+D.dy} end
                    end
                end
                others[#others+1]=o
            end
        end
    end
    local function fdist(of,cx,cy)
        local m=99
        for _,t in ipairs(of) do m=math.min(m,md(cx,cy,t[1],t[2])) end
        return m
    end
    local function near_other(cx,cy)
        for _,o in ipairs(others) do
            local d=fdist(o.foot,cx,cy)
            if d<=1 then return true end
            if o.still then
                -- steht beim naechsten Mal: nur daneben ist gefaehrlich (oben)
            elseif o.next then
                if fdist(o.next,cx,cy)<=1 then return true end
            elseif o.pat==0x15 then
                if (cy==o.foot[1][2] and d<4) or d<3 then return true end
            elseif o.pat==0x14 then
                local same=false
                for _,t in ipairs(o.foot) do if t[1]==cx then same=true end end
                if (same and d<4) or d<3 then return true end
            elseif d<3 then return true end
        end
        return false
    end
    local f=FACING[r(0x0692+slot)]
    local about=(since==nil) or since>=period-1 -- unsere naechste Aktion kann ihren Zug ausloesen
    local function safe_path(q,last_ok)
        -- Kein Feld des Weges neben/in dem Abdruck (ausser dem letzten, wenn last_ok); andere Gegner: nie
        -- direkt daneben (genaue Gefahr prueft near_other fuer den ersten Schritt).
        local cx,cy=x,y
        for k,st in ipairs(q) do
            cx,cy=cx+st.dx,cy+st.dy
            local dc=dist(cx,cy)
            if dc==0 then return false end
            if dc==1 and not (last_ok and k==#q) then return false end
            for i=8,39 do
                if i~=slot and r(0x0622+i)==0x00 then
                    local ex,ey=r(0x06BA+i),r(0x06E2+i)
                    local w=math.floor(r(0x1E216+i)/2)%2==1
                    if md(cx,cy,ex,ey)<=1 or (w and md(cx,cy,ex+1,ey)<=1) then return false end
                end
            end
        end
        return true
    end
    if since and f then
        local budget=period-since
        local d
        for _,dd in ipairs(DIRS) do if dd.dx==f.dx and dd.dy==f.dy then d=dd end end
        local best,best_back
        for _,t in ipairs(foot) do
            local bx,by=t[1]-f.dx,t[2]-f.dy -- Feld direkt hinter dem Kontaktfeld
            if d and not infoot(bx,by) and in_map_region(bx,by) then
                if bx==x and by==y and r(0x0692)==DIR_CODE[d.name] and budget>=1 then return 'go',{d} end
                for back=1,budget-1 do
                    local sx,sy=bx-back*f.dx,by-back*f.dy
                    local ok=true
                    for k=0,back-1 do
                        local cx,cy=bx-k*f.dx,by-k*f.dy
                        if not ((cx==x and cy==y) or pto(cx,cy)) then ok=false end
                    end
                    local q=ok and ((sx==x and sy==y) and {} or pto(sx,sy)) or nil
                    local clear_go=true
                    do
                        local cx,cy=x,y
                        local full_steps={}
                        for _,st in ipairs(q or {}) do full_steps[#full_steps+1]=st end
                        for _=1,back do full_steps[#full_steps+1]=d end
                        for _,st in ipairs(full_steps) do
                            cx,cy=cx+st.dx,cy+st.dy
                            if near_other(cx,cy) then clear_go=false end
                        end
                    end
                    if q and clear_go and #q+back+1<=budget and safe_path(q,false) then
                        local full={};for k,st in ipairs(q) do full[k]=st end
                        for _=1,back do full[#full+1]=d end
                        full[#full+1]=d
                        if not best or #full<#best or (#full==#best and back>best_back) then best=full;best_back=back end
                    end
                end
            end
        end
        if best then return 'go',best end
    end
    local dn=dist(x,y)
    if dn<=1 then return nil end -- schon daneben: jede Aktion loest den Kampf aus
    local need=about and 3 or 2  -- Mindestabstand nach unserer Aktion
    if near_other(x,y) then
        -- 30.11.: hier kann uns ein anderer Gegner erreichen -> zuerst auf ein sicheres Nachbarfeld.
        local best,bd
        for _,dd in ipairs(DIRS) do
            local nx,ny=x+dd.dx,y+dd.dy
            if dist(nx,ny)>=need and not near_other(nx,ny) then
                local q=pto(nx,ny)
                if q and #q==1 and (not best or dist(nx,ny)<bd) then best,bd=q,dist(nx,ny) end
            end
        end
        if best then
            state.stalk_wait='ausweichen_anderer_gegner'
            return 'move',best
        end
    end
    -- 29.11. [DE Testraum 225847]: stur nach oben ausweichen trieb Maxim in die Ecke. Ziel beim Ausweichen
    -- und Warten: das Feld 3 hinter ihrem Ruecken (W); um sie herum, nicht von ihr weg, Ecken meiden.
    local wx,wy
    -- 29.11. [Nutzer]: "Es kann nur klappen, wenn das Movement der Hydra blockiert ist": Dreht sie uns den
    -- Ruecken zu, geht sie normal einen Schritt weg (Abstand 4 = zu weit). Nur wenn das Feld in dieser
    -- Richtung fuer sie gesperrt ist (Wand, Truhe, Gras, Kantenwand), dreht sie sich bloss - Abstand bleibt 3,
    -- Schritt-Schritt-Taste ist sicher. Wartefeld daher: 3 vor ihr auf einer Achse, deren Gegenseite gesperrt ist.
    local function hydra_blocked(cx,cy) -- Feld fuer den Gegner nicht betretbar
        local v=tile(cx,cy)
        return v==nil or not walk_tile(v) or grass_tile(v)
    end
    local function move_blocked(dd)
        for _,t in ipairs(foot) do
            local nx,ny=t[1]+dd.dx,t[2]+dd.dy
            if not infoot(nx,ny) then
                if hydra_blocked(nx,ny) then return true end
                if CFG.EDGE_WALLS then
                    local here,there=tile(t[1],t[2]),tile(nx,ny)
                    if dd.dy==-1 and wall_top(here) or dd.dy==1 and wall_top(there)
                        or dd.dx==-1 and wall_left(here) or dd.dx==1 and wall_left(there) then return true end
                end
            end
        end
        return false
    end
    local function wait_tile(dd)
        -- Hinterste Haelfte gegen dd; bei Gleichstand die naehere zu Maxim.
        local best,bv
        for _,t in ipairs(foot) do
            local v=-(t[1]*dd.dx+t[2]*dd.dy)
            local cx,cy=t[1]-3*dd.dx,t[2]-3*dd.dy
            if in_map_region(cx,cy) and (not best or v>bv or v==bv and md(x,y,cx,cy)<md(x,y,best[1],best[2])) then
                best,bv={cx,cy},v
            end
        end
        return best
    end
    local wsrc='blick'
    -- 30.11. Vorhersage: kennt der Bot ihre naechste Richtung D, ist das Zielfeld 3 hinter ihrer neuen Lage
    -- (gesperrt: Lage bleibt, nur Blick D). Erreichbar bis zu ihrem Zug und sicher -> dorthin.
    if since and since>=1 then
        local D,src=predict_dir(slot)
        if D then
            local left=period-since -- unsere Aktionen bis einschliesslich der, in der sie zieht
            local blocked=move_blocked(D)
            local nfoot={}
            for _,t in ipairs(foot) do nfoot[#nfoot+1]=blocked and {t[1],t[2]} or {t[1]+D.dx,t[2]+D.dy} end
            local function ndist(cx,cy)
                local m=99
                for _,t in ipairs(nfoot) do m=math.min(m,md(cx,cy,t[1],t[2])) end
                return m
            end
            local rear,rv
            for _,t in ipairs(nfoot) do
                local v=-(t[1]*D.dx+t[2]*D.dy)
                if not rear or v>rv then rear,rv=t,v end
            end
            local tx,ty=rear[1]-3*D.dx,rear[2]-3*D.dy
            state.stalk_predict=string.format('%s,%s,%s',D.name,blocked and 'gesperrt' or 'frei',src)
            if in_map_region(tx,ty) and not near_other(tx,ty) and ndist(tx,ty)>=3 then
                local q=(tx==x and ty==y) and {} or pto(tx,ty)
                if q and #q<=left then
                    -- Sicherheit: kein Zwischenfeld neben ihrer jetzigen Lage, Ziel nicht neben der neuen.
                    local cx,cy,ok=x,y,true
                    for kk,st in ipairs(q) do
                        cx,cy=cx+st.dx,cy+st.dy
                        if dist(cx,cy)<=1 or (kk==#q and ndist(cx,cy)<=1) then ok=false end
                    end
                    if ok then
                        state.stalk_wait=string.format('%d,%d,vorhersage_%s',tx-x,ty-y,D.name)
                        if #q==0 then return 'swing' end
                        return 'move',q
                    end
                end
            end
            -- Zieht sie auf uns zu: Abstand nach ihrem Zug >= 2 sicherstellen.
            if ndist(x,y)<=1 then
                for _,dd in ipairs(DIRS) do
                    local nx,ny=x+dd.dx,y+dd.dy
                    if dist(nx,ny)>=2 and ndist(nx,ny)>=2 and not near_other(nx,ny) then
                        local q=pto(nx,ny)
                        if q and #q==1 then return 'move',q end
                    end
                end
            end
        end
    end
    for _,dd in ipairs(DIRS) do
        if move_blocked(dd) then
            local w=wait_tile(dd)
            if w and dist(w[1],w[2])>=3 and not near_other(w[1],w[2])
                and ((w[1]==x and w[2]==y) or pto(w[1],w[2]))
                and (not wx or md(x,y,w[1],w[2])<md(x,y,wx,wy)) then
                wx,wy,wsrc=w[1],w[2],'sperre_'..dd.name
            end
        end
    end
    if not wx and f then
        -- Keine gesperrte Seite erreichbar: wie bisher 3 hinter dem aktuellen Blick.
        local w=wait_tile(f)
        if w then wx,wy=w[1],w[2] end
    end
    state.stalk_wait=wx and string.format('%d,%d,%s',wx-x,wy-y,wsrc) or nil
    local function free_around(cx,cy)
        local n=0
        for _,dd in ipairs(DIRS) do if pto(cx+dd.dx,cy+dd.dy) then n=n+1 end end
        return n
    end
    local function step_toward_w(require_closer)
        local best,bscore
        for _,dd in ipairs(DIRS) do
            local nx,ny=x+dd.dx,y+dd.dy
            if dist(nx,ny)>=need and not near_other(nx,ny) then
                local q=pto(nx,ny)
                if q and #q==1 then
                    local score=(wx and md(nx,ny,wx,wy) or 0)*10-free_around(nx,ny)
                    local closer=not wx or md(nx,ny,wx,wy)<md(x,y,wx,wy)
                    if (closer or not require_closer) and (not best or score<bscore) then best,bscore=q,score end
                end
            end
        end
        return best
    end
    if dn<need then
        -- Zu nah fuer ihren naechsten Zug: einen Schritt auf Abstand >= need, Richtung W.
        local q=step_toward_w(false)
        if q then return 'move',q end
        return 'swing'
    end
    if dn<=3 then
        -- [Nutzer]: auf Abstand schlagen. Nur direkt nach ihrem Zug (2 sichere Aktionen) Richtung W ruecken,
        -- und nur auf Abstand 3 (dann muss vor ihrem naechsten Zug nicht wieder zurueckgewichen werden).
        if since==0 and wx and not (x==wx and y==wy) then
            local keep=need;need=3
            local q=step_toward_w(true)
            need=keep
            if q then return 'move',q end
        end
        return 'swing'
    end
    -- Weiter weg: zuerst direkt Richtung Wartefeld W (gesperrte Seite), sonst Abstand 3 irgendwo.
    if wx then
        local q=pto(wx,wy)
        if q and #q>0 and safe_path(q,false) then
            local nx,ny=x+q[1].dx,y+q[1].dy
            if dist(nx,ny)>=need then return 'move',q end
        end
    end
    -- Weiter weg: einen Schritt naeher, Ziel Abstand 3; der Schritt endet nie unter dem Mindestabstand.
    local best
    for _,t in ipairs(foot) do
        for ox=-3,3 do for oy=-3,3 do
            local cx,cy=t[1]+ox,t[2]+oy
            if dist(cx,cy)==3 and in_map_region(cx,cy) and not near_other(cx,cy) then
                local q=pto(cx,cy)
                if q and #q>0 and safe_path(q,false) then
                    local nx,ny=x+q[1].dx,y+q[1].dy
                    if dist(nx,ny)>=need and (not best or #q<#best) then best=q end
                end
            end
        end end
    end
    if best then return 'move',best end
    return 'swing'
end
local function heal_tile_risk_ok(hpath,x0,y0)
    if IPF.floor()<(CFG.HEAL_TILE_SAFE_FROM or 999) then return true end
    -- Heilzauber bezahlbar? Dann kein Umweg zum Heilfeld.
    local oko,o=pcall(function() return state.decode_now and state.decode_now() end)
    if oko and o and o.party then
        local costs={[0x19]=3,[0x1A]=8,[0x1B]=16}
        for _,c in ipairs(o.party) do
            if c.valid and c.hp>0 and c.status==0 then
                for _,id in ipairs(c.spells or {}) do if costs[id] and c.mp>=costs[id] then return false,'spell' end end
            end
        end
    end
    -- Kein wacher Gegner nahe am Weg.
    local gap=CFG.HEAL_TILE_ENEMY_GAP or 2
    local list=enemy_map()
    local px,py=x0,y0
    for _,d in ipairs(hpath or {}) do
        px,py=px+d.dx,py+d.dy
        for _,e in ipairs(list) do
            if not e.core and math.max(math.abs(e.x-px),math.abs(e.y-py))<=gap then return false,'enemy' end
        end
    end
    return true
end
local function heal_tile_needed()
    local hp,mx,low=party_hp()
    if mx==0 or hp>=mx then return nil end
    if low<CFG.HEAL_TILE_MEMBER then return 'member_low' end
    if hp/mx<CFG.HEAL_TILE_PARTY then return 'party_low' end
    return nil
end
-- WICHTIG: Beim Stockwerkswechsel sind Header und Spielerkoordinaten frueher
-- gueltig als die aus 7E:4000 aufgebaute Attributkarte. Eine A*-Route auf
-- teilweise geladenem Raster produziert beliebige Werte wie 0F/A3/F5.
-- Keine einzelnen Tuermuster als Bereitschaftskriterium: manche Etagen
-- enthalten wenige oder noch unbekannte Tuertypen.
local function map_probe()
    local total,known,structure = 0,0,0
    local hash = 2166136261
    for y=0,H-1 do
        for x=0,W-1 do
            local v=tile(x,y)
            total=total+1
            -- Es gibt auch 02 (Truhe unbesetzt) und 28 (Gras + 20).
            local ok=(v==0x00 or v==0x01 or v==0x02 or v==0x03
                or v==0x08 or v==0x10 or v==0x11 or v==0x18
                or v==0x20 or v==0x21 or v==0x28 or v==0x30)
            if ok then known=known+1 end
            if v==0x10 or v==0x11 or v==0x20 or v==0x21
                or v==0x30 then structure=structure+1 end
            -- Numerischer Fingerabdruck, nicht kryptographisch.
            hash=(hash*33+v) % 2147483647
        end
    end
    local px,py=pos();local gx,gy=stairs();local sx,sy=spawn()
    local actor_tile=valid(px,py) and tile(px,py) or nil
    local target_tile=valid(gx,gy) and tile(gx,gy) or nil
    local actor_ok=(actor_tile==0x01 or actor_tile==0x11
        or actor_tile==0x21 or actor_tile==0x03
        or CFG.EDGE_WALLS and (actor_tile==0x31 or actor_tile==0x09 or actor_tile==0x19
            or actor_tile==0x29 or actor_tile==0x39))
    local target_ok=(target_tile==0x10 or target_tile==0x11
        or target_tile==0x00 or target_tile==0x01 or target_tile==0x20)
    local ready=valid(px,py) and valid(gx,gy) and valid(sx,sy)
        and (gx~=0 or gy~=0) and (sx~=0 or sy~=0)
        and not battle() and not field_input_blocked() and actor_ok and target_ok
        and known/total >= CFG.MAP_MIN_KNOWN_RATIO
        and structure >= CFG.MAP_MIN_STRUCTURE
    return ready,hash,known,total,structure,actor_tile,target_tile
end

local function await_map_ready(reason,limit)
    local lastsig,last_hash=nil,nil
    local streak=0
    for i=1,limit do
        frame({})
        -- 26.11.: ein Kampf beendet das Kartenwarten sofort (Aufrufer fuehrt ihn, siehe map_ready_or_fight).
        if battle() then return false end
        if i%CFG.MAP_CHECK_EVERY==0 then
            local ok,hash,known,total,structure,actor_tile,target_tile=map_probe()
            local sig=signature()
            if ok and sig==lastsig and hash==last_hash then
                streak=streak+1
            elseif ok then
                streak=1
            else
                streak=0
            end
            lastsig,last_hash=sig,hash
            if streak>=CFG.MAP_STABLE_CHECKS then
                log(string.format('Karte geladen/stabil (%s): %d/%d bekannte Bytes, %d Strukturwerte; %d Checks',
                    reason,known,total,structure,streak))
                return true
            end
            if i%80==0 then
                log(string.format('Warte Karte (%s) %d/%d Frames | ok=%s bekannte=%d/%d Struktur=%d Spieler=%02X Treppe=%02X',
                    reason,i,limit,tostring(ok),known,total,structure,actor_tile or 0,target_tile or 0))
            end
        end
    end
    log('STOP: Kartendaten nach '..limit..' Frames nicht plausibel/stabil ('..reason..')')
    return false
end


-- 26.11. [DE, Laeufe 093619 Etage 38 und 182202 Etage 33]: Ein Schwung beim Ausweichen traf einen
-- danebenstehenden Gegner; der Kampf begann waehrend des Kartenwartens, und der Bot stoppte mit
-- "Karte nach Unterbrechung nicht bereit". Jetzt: Kampf fuehren und erneut warten (hoechstens 3x).
local function map_ready_or_fight(reason,limit)
    local ok=await_map_ready(reason,limit)
    for _=1,3 do
        if ok or not battle() then break end
        record_event('battle_during_map_wait','reason='..reason)
        remember_encounter();resolve_battle()
        ensure_not_dead('Kampf beim Kartenwarten ('..reason..')')
        ok=await_map_ready(reason..' nach Kampf',limit)
    end
    return ok
end
local function await_field_control(reason)
    state.last='Warte Feld: '..reason
    record_event('field_wait',reason)
    for _=1,CFG.FIELD_RESUME_WAIT_FRAMES do
        frame({})
        if battle() then return 'battle' end
        if not field_input_blocked() then
            if await_map_ready(reason,CFG.INIT_WAIT_FRAMES) then
                clear_soft_blocks()
                return 'ready'
            end
            return 'not_ready'
        end
    end
    return 'timeout'
end

local function await_floor(old_sig,oldx,oldy,limit)
    state.last='Treppe / Etagenwechsel'
    log('Treppe erreicht/ausgeloest: warte auf neue Etage ...')
    for i=1,(limit or CFG.TRANSITION_WAIT_FRAMES) do
        frame({})
        if battle() then return 'battle' end
        local x,y=pos()
        if signature()~=old_sig and valid(x,y) then
            -- Header signalisiert neue Etage; erst die komplette Karte laden lassen.
            if await_map_ready('Etagenwechsel',CFG.INIT_WAIT_FRAMES) then
                return 'floor'
            end
            return 'not_ready'
        end
        if field_input_blocked() then return 'paused' end
        if valid(x,y) and (x~=oldx or y~=oldy) then
            record_event('stairs_wait_interrupted','position='..x..':'..y)
            return 'replan'
        end
    end
    return 'unknown'
end

-- Read-only diagnostics reuse this bot's directed collision rules.
-- Candidate battle phases do NOT alter combat timing or controller decisions.
local monitor_loader,monitor_load_error=loadfile(SCRIPT_DIR..'lufia_live_monitor.lua')
if not monitor_loader and package.config:sub(1,1)=='\\' then
    monitor_loader,monitor_load_error=loadfile(legacy_path(SCRIPT_DIR..'lufia_live_monitor.lua'))
end
local monitor_module=assert(monitor_loader,monitor_load_error)()
state.decode_now=function() return monitor_module.core.decode(r) end
state.decode=function() return monitor_module.core.decode(r) end
-- 19.11. Feldphase auch auf Kantenwand-/Graskacheln mit Belegungsbit (31/09/19/29/39).
if CFG.EDGE_WALLS and monitor_module.core then monitor_module.core.edge_actor_tiles=true end
local retry_loader,retry_error=loadfile(SCRIPT_DIR..'lufia_stair_retry.lua')
if not retry_loader and package.config:sub(1,1)=='\\' then
    retry_loader,retry_error=loadfile(legacy_path(SCRIPT_DIR..'lufia_stair_retry.lua'))
end
local stair_retry=assert(retry_loader,retry_error)()
local heal_loader,heal_error=loadfile(SCRIPT_DIR..'lufia_healing.lua')
if not heal_loader and package.config:sub(1,1)=='\\' then
    heal_loader,heal_error=loadfile(legacy_path(SCRIPT_DIR..'lufia_healing.lua'))
end
local healing_module=assert(heal_loader,heal_error)()
local function load_strategy(name)
    local f,err=loadfile(SCRIPT_DIR..name)
    if not f and package.config:sub(1,1)=='\\' then f,err=loadfile(legacy_path(SCRIPT_DIR..name)) end
    return assert(f,err)()
end
local loot_module=load_strategy('lufia_loot.lua')
-- 29.11. Gegnerdaten (Muster, Immunitaet, Elemente); fehlt die Datei, laeuft alles wie zuvor.
local enemy_patterns=nil
do local ok,m=pcall(load_strategy,'lufia_enemy_patterns.lua');if ok then enemy_patterns=m end end
-- 05.12. Sofort-Tod-immune Art (ohne Kloetze) und Zahl angelegter Todeswaffen (fuer Fluchtregeln im Kampf).
state.species_immune=function(id)
    local sp=enemy_patterns and enemy_patterns.species[id]
    return sp~=nil and sp.death_immune==true and not (CFG.HUNT_CORE_IDS_SET or {})[id]
end
state.deadly_weapons_equipped=function()
    local set={[0x045]=true,[0x07D]=true,[0x092]=true}
    local n=0
    for i=0,math.min(r(0x0A7A),4)-1 do
        local id=r(0x0A7B+i)
        if id<=6 then
            local p=0x0BAD+id*0xBE
            local w=(r(p+0x66)+256*r(p+0x67))%0x200
            if set[w] then n=n+1 end
        end
    end
    return n
end
-- 02.12. Bewegungsvorhersage je Muster (lufia_enemy_motion.lua); fehlt die Datei, kein Ausweichen nach Vorhersage.
do
    local ok,m=pcall(load_strategy,'lufia_enemy_motion.lua')
    if ok then state.motion=m else log('Bewegungsvorhersage nicht geladen: '..tostring(m)) end
end
-- 05.12. Gemeinsame Gegner-Skript-VM, NUR BEOBACHTEND (CFG.EVM_LOG): je Entscheidung mit Gegner in der Naehe wird
-- die Welt gelesen (Karte als Kopie, Zufall, Gegnerfelder); bei der naechsten Entscheidung wird Maxims echte Aktion
-- aus seiner Lage abgeleitet (Schritt = 1 Feld weiter, Schlag = swing_once) und die VM-Vorhersage ueber 1..EVM_K
-- Aktionen gegen die echte Lage geprueft. Kette reisst bei Kampf, Etagenwechsel oder nicht ableitbarer Aktion.
local evm=nil
do
    if CFG.EVM_LOG or CFG.DODGE_VM then
        local ok,m=pcall(load_strategy,'lufia_enemy_vm.lua')
        if ok and type(m)=='table' and m.simulate then
            local io=m.bizhawk_io(memory)
            io.map_key=function() return state.floor end   -- Zellwoerter/Feldarten je Etage zwischenspeichern
            if m.rom_ok(io) then evm={m=m,io=io,hist={},fs={},seen_unknown={},miss=0}
            else log('Gegner-VM: ROM-Skripte nicht lesbar - Beobachtung aus') end
        else log('Gegner-VM nicht geladen: '..tostring(m)) end
    end
end
local function evm_near(x,y,range)
    for i=8,39 do
        if r(0x0622+i)==0 then
            local ex,ey=r(0x06BA+i),r(0x06E2+i)
            if (ex~=0 or ey~=0) and math.max(math.abs(ex-x),math.abs(ey-y))<=range then return true end
        end
    end
    return false
end
local function evm_floor_report(reason)
    if not evm then return end
    local fs=evm.fs
    local t={}
    for k=1,CFG.EVM_K do
        local s=fs[k]
        if s then t[#t+1]=string.format('k%d=%d/%d/u%d',k,s.ok,s.ok+s.bad,s.uns) end
    end
    if #t>0 or (fs.kampf or 0)>0 then
        record_event('evm_floor',string.format('reason=%s;floor=%d;%s;zeiger=%d/%d;kampf=%d;kampf_mit_kontakt=%d;kontakt_ohne_kampf=%d;fehler=%d',
            reason,evm.floor or state.floor,table.concat(t,';'),fs.zok or 0,fs.zn or 0,fs.kampf or 0,fs.kampf_kontakt or 0,fs.kontakt_ohne or 0,fs.err or 0))
    end
    evm.fs={};evm.miss=0;evm.hist={}
end
local function evm_check(x,y,now)
    local M=evm.m
    local H=evm.hist
    local last=H[#H]
    local fs=evm.fs
    -- Aktion ableiten
    local step
    local dx,dy=x-last.x,y-last.y
    local sw=(state.evm_swing or 0)-last.swing
    if math.abs(dx)+math.abs(dy)==1 and sw==0 then
        local name=dx==1 and 'Right' or dx==-1 and 'Left' or dy==1 and 'Down' or 'Up'
        step={kind='step',x=x,y=y,f=M.DIR_OF[name],held=M.HELD[name]}
    elseif dx==0 and dy==0 and sw==1 then step={kind='B',x=x,y=y,held=0} end
    if not step then evm.hist={};return end
    last.step=step
    if state.battles==last.battles+1 then
        -- Kampf in dieser Aktion: hatte die VM nach der Aktion einen Kontakt?
        local ok,fr=pcall(M.forecast,last.world,{step})
        fs.kampf=(fs.kampf or 0)+1
        if ok and fr[1] and #fr[1].contacts>0 then fs.kampf_kontakt=(fs.kampf_kontakt or 0)+1 end
        evm.hist={};return
    end
    if not now then evm.hist={};return end
    local ist={}
    for _,e in ipairs(now.list) do ist[e.slot]=e end
    local n=#H
    for k=1,math.min(CFG.EVM_K,n) do
        local steps={}
        for j=n-k+1,n do steps[#steps+1]=H[j].step end
        local ok,frames,wend=pcall(M.forecast,H[n-k+1].world,steps,{stop_on_contact=false})
        local fr=ok and frames[k]
        if not fr then fs.err=(fs.err or 0)+1;break end
        local s=fs[k] or {ok=0,bad=0,uns=0};fs[k]=s
        for slot,pe in pairs(fr.enemies) do
            local q=ist[slot]
            if math.max(math.abs(pe.x-x),math.abs(pe.y-y))<=CFG.EVM_RANGE or (q and math.max(math.abs(q.x-x),math.abs(q.y-y))<=CFG.EVM_RANGE) then
                local j=M.judge(pe,q)
                if j=='ok' then s.ok=s.ok+1
                elseif j=='falsch' then
                    s.bad=s.bad+1
                    if k==1 and evm.miss<CFG.EVM_MISS_PER_FLOOR then
                        evm.miss=evm.miss+1
                        local e0=M.find(H[n].world,slot)
                        record_event('evm_miss',string.format('floor=%d;slot=%d;pat=%02X;cur=%03X;akt=%s;von=%d,%d,%d;soll=%d,%d,%d;ist=%s',
                            state.floor,slot,e0 and e0.pat or 0,e0 and e0.cur or 0,step.kind=='B' and 'B' or tostring(step.f),
                            e0 and e0.x or 0,e0 and e0.y or 0,e0 and e0.f or 0,pe.x,pe.y,pe.f,q and string.format('%d,%d,%d',q.x,q.y,q.f) or 'weg'))
                    end
                else s.uns=s.uns+1 end
            end
        end
        if k==1 then
            if not wend.g.lost then
                fs.zn=(fs.zn or 0)+1
                if wend.g.idx==r(0x0559) then fs.zok=(fs.zok or 0)+1 end
            end
            if #fr.contacts>0 then fs.kontakt_ohne=(fs.kontakt_ohne or 0)+1 end
            for _,e in ipairs(wend.list) do
                local u=e.unsure
                if u and u~='Zufall' and not evm.seen_unknown[u] then
                    evm.seen_unknown[u]=true
                    record_event('evm_unknown',string.format('floor=%d;grund=%s;slot=%d;pat=%02X;cur=%03X',state.floor,u,e.slot,e.pat or 0,e.cur or 0))
                end
            end
        end
    end
end
-- Aufruf je Wegentscheidung (vor der Aktion). Kosten nur, wenn ein Gegner nahe ist oder eine Pruefung aussteht.
local function evm_observe(x,y)
    if not evm then return end
    if evm.floor~=state.floor then
        if evm.floor then evm_floor_report('floor') end
        evm.floor=state.floor
    end
    local H=evm.hist
    local last=H[#H]
    local pending=last and not last.step and last.floor==state.floor and state.actions==last.actions+1
    if last and not pending and not last.step then evm.hist={};H=evm.hist;last=nil end
    local near=evm_near(x,y,CFG.EVM_RANGE)
    if not near and not pending then evm.hist={};return end
    local ok,now=pcall(evm.m.read_world,evm.io)
    if not ok then evm.fs.err=(evm.fs.err or 0)+1;evm.hist={};return end
    evm.now,evm.now_frame=now,emu.framecount()   -- 05.12. dieselbe Welt nutzt das Ausweichen im selben Bild
    if pending then
        local okc,err=pcall(evm_check,x,y,now)
        if not okc then evm.fs.err=(evm.fs.err or 0)+1;evm.hist={};log('Gegner-VM Pruefung: '..tostring(err)) end
    end
    if not near then evm.hist={};return end
    H=evm.hist
    H[#H+1]={world=now,x=x,y=y,floor=state.floor,actions=state.actions,battles=state.battles,swing=state.evm_swing or 0}
    while #H>CFG.EVM_K do table.remove(H,1) end
end
-- 01.12. Kampfwissen der AC Reference [Community/US]: Gegneraktionen/-werte und Kampfformeln.
local enemy_data,combat_model=nil,nil
-- 06.12. Endkampf (Schadensschaetzung, Boss-Ausruestung, Schadenszaehler).
local boss_module=nil
do local okb,mb=pcall(load_strategy,'lufia_boss.lua');if okb then boss_module=mb else print('[AHNENBOT] lufia_boss.lua nicht geladen: '..tostring(mb)) end end
do
    local ok1,m1=pcall(load_strategy,'lufia_enemy_actions.lua');if ok1 then enemy_data=m1 end
    local ok2,m2=pcall(load_strategy,'lufia_combat_model.lua');if ok2 then combat_model=m2 end
end
local loot_values=load_strategy('lufia_loot_values.lua')
-- Raeummodus: Truhen-Fruehphase bis CLEAR_UNTIL_FLOOR, ohne Umweg-/Gegner-/Wertgrenzen.
-- Gegner am Weg werden ohnehin bekaempft; die Gesundheitsgrenzen der Truhenwahl bleiben.
if CFG.CLEAR_UNTIL_FLOOR and loot_values.early then
    local e=loot_values.early
    e.until_floor=math.max(e.until_floor or 0,CFG.CLEAR_UNTIL_FLOOR)
    e.max_detour=9999;e.max_enemy_tiles=9999;e.max_near_tiles=9999;e.max_near_enemies=9999
    e.min_value=0;e.min_score=-math.huge
end
loot_values.skip_until_floor=CFG.CHEST_SKIP_UNTIL_FLOOR or nil
-- 02.12. Tiefenmodus: Truhenwahl ab derselben Etage wie der Bot (CFG.DEEP_FROM; false = aus).
if loot_values.deep then
    -- 'ausruestung': erst aus (math.huge), checklist_report setzt from_floor=1, sobald alles da ist.
    if type(CFG.DEEP_FROM)=='number' then loot_values.deep.from_floor=CFG.DEEP_FROM
    elseif CFG.DEEP_FROM=='ausruestung' then loot_values.deep.from_floor=math.huge
    else loot_values.deep=nil end
end
-- 02.12. Schatzraeume: dieselbe Erkennung fuer Truhenwahl (lufia_loot), Wegsuche und Jagd.
if not CFG.TREASURE_ROOM_AVOID then loot_values.treasure_room=nil end
if loot_values.treasure_room and loot_module.treasure_rooms then
    state.treasure_rooms_fn=function(chests) return loot_module.treasure_rooms(chests,loot_values.treasure_room) end
end
local equipment_module=load_strategy('lufia_equipment.lua')
local spell_module=load_strategy('lufia_field_spells.lua')
local item_data_module=load_strategy('lufia_item_data.lua')
state.navigation=load_strategy('lufia_navigation_guard.lua').new()
if CFG.BATTLE_LEARN then
    local ok,learn_module=pcall(load_strategy,'lufia_battle_learn.lua')
    if ok then
        state.learn=learn_module.new({read8=r,root=CFG.RUN_ROOT,
            read_range=function(a,n)
                local t=memory.read_bytes_as_array(a,n,'WRAM')
                local parts={}
                for i=1,#t,4096 do parts[#parts+1]=string.char(table.unpack(t,i,math.min(i+4095,#t))) end
                return table.concat(parts)
            end,
            joypad=function() return joypad.get(1) end,
            framecount=function() return emu.framecount() end,
            observe=function() return monitor_module.core.decode(r) end,
            emit=function(kind,details) record_event(kind,details) end})
    else log('Lernrekorder nicht geladen: '..tostring(learn_module)) end
end
if CFG.BATTLE_LOG then
    local ok,blog_module=pcall(load_strategy,'lufia_battle_log.lua')
    if ok then
        local blog=blog_module.new({read8=r,now=function() return state.framecount end,
            emit=function(kind,details) record_event(kind,details) end,
            path=CFG.RUN_ROOT..'gegner_gefahr.txt',open=io.open},{min_battles=CFG.DANGER_MIN_BATTLES})
        pcall(blog.load)
        state.blog=blog;state.blog_module=blog_module
        state.on_battle_start=function()
            local names={}
            local okd,o=pcall(monitor_module.core.decode,r)
            if okd and o and o.enemies then
                for _,e in ipairs(o.enemies) do if e.name_valid then names[e.slot]=e.name end end
            end
            blog.begin({floor=state.start_dungeon_floor and state.start_dungeon_floor+state.floor-1 or state.floor,
                origin=state.last_battle_origin or '',names=names})
        end
        state.on_battle_end=function(reason) blog.finish(reason) end
        -- 01.12. Berechnete Gefahr eines Trupps (Kampfmodell + AC-Gegnerdaten) mit der aktuellen Gruppe.
        -- Gruppenwerte aus den Figurendatensaetzen (+0x29.. Gesamtwerte, US-Decomp); ohne plausible Werte nil.
        -- Zwischenspeicher je Bild und Artenliste (die Wegplanung fragt oft).
        local model_cache={}
        state.model_fight=function(ids)
            if not (CFG.COMBAT_MODEL and combat_model and enemy_data) or #ids==0 then return nil end
            -- 03.12. [Nutzer]: "Paraklotz auf jeden Fall jagen - nicht toedlich, kaum Zauberabwehr, in einer Runde
            -- erledigt". Das Modell kennt die 75 % Escape nicht und hielt reine Klotz-Trupps fuer toedlich
            -- (Lauf 214933 Etage 58/59). Reine Klotz-Trupps: nur das gelernte Gedaechtnis zaehlt.
            do
                local all_core=true
                for _,id in ipairs(ids) do all_core=all_core and (CFG.HUNT_CORE_IDS_SET or {})[id]==true end
                if all_core then return nil end
            end
            local key=tostring((emu and emu.framecount and emu.framecount()) or state.framecount or 0)..':'..table.concat(ids,'/')
            if model_cache.key==key then return model_cache.val end
            local party={}
            for i=0,math.min(r(0x0A7A),4)-1 do
                local id=r(0x0A7B+i);local p=r(0x0A80+2*i)+256*r(0x0A81+2*i)
                if id<=6 and p==0x0BAD+id*0xBE then
                    local function w(o) return r(p+o)+256*r(p+o+1) end
                    local hp,mx,st=w(0x11),w(0x25),r(p+0x0F)
                    if hp>0 and math.floor(st/4)%2==0 then
                        local m={hp=hp,max_hp=mx,atp=w(0x29),dfp=w(0x2B),mgr=w(0x35),back=i>=2,
                            deadly=({[0x045]=true,[0x07D]=true,[0x092]=true})[w(0x66)%0x200] or false}
                        if m.atp<=0 or m.atp>=1000 or m.dfp<=0 or m.dfp>=1000 or m.mgr<=0 or m.mgr>=1000 then
                            model_cache={key=key,val=nil};return nil
                        end
                        party[#party+1]=m
                    end
                end
            end
            local enemies={}
            for _,id in ipairs(ids) do
                local st=enemy_data.stats[id]
                if not st then model_cache={key=key,val=nil};return nil end
                enemies[#enemies+1]={species=id,hp=st.hp}
            end
            local immune=function(sp) local x=enemy_patterns and enemy_patterns.species[sp];return x~=nil and x.death_immune==true end
            local ok,f=pcall(combat_model.fight,enemies,party,enemy_data.actions,enemy_data.stats,immune)
            model_cache={key=key,val=ok and f or nil}
            return model_cache.val
        end
        -- Feldgegner-Slot -> erwarteter Gruppenschaden (Anteil Max-KP) und "gefaehrlich".
        -- Arten ueber 7E:F756 [DE gemessen: 477/478 Nahkontakte passend].
        state.enemy_danger=function(slot)
            if not CFG.DANGER_AVOID then return nil,false end
            local actor=r(0x05FA+slot)
            if actor<0x50 or actor>=0x70 then return nil,false end
            local index=actor-0x50
            local ids={}
            for j=0,5 do
                local id=r(0x1F756+10*index+j)
                if id~=255 and id<=223 then ids[#ids+1]=id end
            end
            local loss=blog_module.group_danger(blog.memory,ids,CFG.DANGER_MIN_BATTLES)
            -- 29.11. [Speedrun-Tafeln]: feste Hinweise zusaetzlich zum gelernten Gedaechtnis.
            local s_avoid,s_care=false,false
            for _,id in ipairs(ids) do
                s_avoid=s_avoid or (CFG.AVOID_SPECIES or {})[id]~=nil
                s_care=s_care or (CFG.CAREFUL_SPECIES or {})[id]~=nil
            end
            -- 01.12.: berechnete Gefahr (Kampfmodell) - die hoehere Schaetzung zaehlt; Sofort-Tod-Risiko
            -- macht einen Trupp gefaehrlich bzw. toedlich.
            local mf=state.model_fight(ids)
            if mf then
                loss=math.max(loss or 0,mf.loss)
                if mf.death>=CFG.DANGER_MODEL_DEATH or mf.loss>=CFG.DANGER_MODEL_DEADLY then s_avoid=true
                elseif mf.death>=0.20 then s_care=true end
            end
            if not loss then
                if s_avoid or s_care then return 0,true,s_avoid end
                return nil,false
            end
            local hp,mx=0,0
            for i=0,math.min(r(0x0A7A),4)-1 do
                local id=r(0x0A7B+i);local p=r(0x0A80+2*i)+256*r(0x0A81+2*i)
                if id<=6 and p==0x0BAD+id*0xBE then hp=hp+r(p+0x11)+256*r(p+0x12);mx=mx+r(p+0x25)+256*r(p+0x26) end
            end
            local frac=mx>0 and hp/mx or 1
            local deadly=loss>=CFG.DANGER_DEADLY_LOSS
            for _,id in ipairs(ids) do
                local d=blog_module.danger(blog.memory,id,CFG.DANGER_MIN_BATTLES)
                if d and d.battles>0 and d.wipes/d.battles>=CFG.DANGER_DEADLY_WIPES then deadly=true end
            end
            return loss,s_care or s_avoid or loss>=CFG.DANGER_AVOID_LOSS or loss>=CFG.DANGER_HP_SHARE*frac,deadly or s_avoid
        end
        -- 26.11.: dieselbe Toedlich-Regel fuer die Arten im laufenden Kampf (Flucht-Entscheidung).
        state.battle_deadly=function(ids)
            if #ids==0 then return false end
            local loss=blog_module.group_danger(blog.memory,ids,CFG.DANGER_MIN_BATTLES)
            local deadly=loss~=nil and loss>=CFG.DANGER_DEADLY_LOSS
            -- 01.12.: berechnete Gefahr wie im Feld (protokolliert, wenn erst das Modell den Trupp toedlich macht).
            local mf=state.model_fight(ids)
            if mf then
                local learned=loss
                loss=math.max(loss or 0,mf.loss)
                if (mf.death>=CFG.DANGER_MODEL_DEATH or mf.loss>=CFG.DANGER_MODEL_DEADLY) and not deadly then
                    deadly=true
                    record_event('danger_model',string.format('ids=%s;loss=%.2f;death=%.2f;rounds=%.1f;learned=%s',
                        table.concat(ids,'/'),mf.loss,mf.death,mf.rounds,tostring(learned)))
                end
            end
            for _,id in ipairs(ids) do
                if (CFG.AVOID_SPECIES or {})[id] then deadly=true end
                local d=blog_module.danger(blog.memory,id,CFG.DANGER_MIN_BATTLES)
                if d and d.battles>0 and d.wipes/d.battles>=CFG.DANGER_DEADLY_WIPES then deadly=true end
            end
            return deadly,loss
        end
        -- 03.12.: hoechste gelernte Niederlagenquote einer Art des Trupps (nil = keine Art mit genug Kaempfen).
        state.group_wipe_rate=function(ids)
            local worst
            for _,id in ipairs(ids or {}) do
                local d=blog_module.danger(blog.memory,id,CFG.DANGER_MIN_BATTLES)
                if d and d.battles>0 then worst=math.max(worst or 0,d.wipes/d.battles) end
            end
            return worst
        end
        -- 03.12.: bekannter Killer = Speedrun-"Avoid"-Art oder Art mit Niederlagenquote >= KILLER_WIPES bei
        -- mindestens KILLER_MIN_BATTLES Kaempfen (Stand 03.12.: Gigatruhe 7/19, Liebeswuerger 2/8).
        state.is_killer=function(ids)
            for _,id in ipairs(ids or {}) do
                if (CFG.AVOID_SPECIES or {})[id] then return true end
                local d=blog_module.danger(blog.memory,id,CFG.KILLER_MIN_BATTLES)
                if d and d.battles>0 and d.wipes/d.battles>=CFG.KILLER_WIPES then return true end
            end
            return false
        end
        -- 02.12. [Nutzer] Tiefenmodus: jeder Trupp ist toedlich (Feld und Kampf).
        do
            local base_ed,base_bd=state.enemy_danger,state.battle_deadly
            state.enemy_danger_base=base_ed
            -- 02.12. [Nutzer]: Klotz-Trupps (Kern-Arten) ausgenommen - die werden immer gejagt.
            local function core_actor(actor)
                for j=0,5 do if CORE_IDS[r(0x1F756+10*(actor-0x50)+j)] then return true end end
                return false
            end
            state.enemy_danger=function(slot)
                local actor=r(0x05FA+slot)
                if deep_mode() and actor>=0x50 and actor<0x70 and not core_actor(actor) then
                    local loss=base_ed(slot)
                    return loss or 0,true,true
                end
                return base_ed(slot)
            end
            state.battle_deadly=function(ids)
                local core=false
                for _,id in ipairs(ids) do core=core or CORE_IDS[id]==true end
                if deep_mode() and #ids>0 and not core then
                    local _,loss=base_bd(ids)
                    return true,loss or 0
                end
                return base_bd(ids)
            end
        end
        -- 28.11. Feldgegner-Tempo (nur lesen): Art(en) je Feldplatz ueber 7E:F756 wie enemy_danger.
        local tempo={path=CFG.RUN_ROOT..'gegner_tempo.txt',mem={},prev={},dirty=false}
        do
            local f=io.open(tempo.path,'r')
            if f then
                for line in f:lines() do
                    local id,mv,tl,nm=line:match('^(%d+);(%d+);(%d+);?(.*)$')
                    if id then tempo.mem[tonumber(id)]={moves=tonumber(mv),tiles=tonumber(tl),name=nm} end
                end
                f:close()
            end
        end
        local function slot_ids(slot)
            local actor=r(0x05FA+slot)
            if actor<0x50 or actor>=0x70 then return nil end
            local ids={}
            for j=0,5 do
                local id=r(0x1F756+10*(actor-0x50)+j)
                if id~=255 and id<=223 then ids[#ids+1]=id end
            end
            return ids
        end
        state.tempo_track=function()
            local fr=state.framecount
            for i=8,39 do
                if r(0x0622+i)==0x00 then
                    local ex,ey=r(0x06BA+i),r(0x06E2+i)
                    local p=tempo.prev[i]
                    if p and p.floor==state.floor and fr-p.frame<=40 then
                        local t=math.abs(ex-p.x)+math.abs(ey-p.y)
                        if t>0 and t<=4 then
                            local ids=slot_ids(i)
                            local same=ids and #ids>0
                            for _,id in ipairs(ids or {}) do if id~=ids[1] then same=false end end
                            if same then
                                local m=tempo.mem[ids[1]] or {moves=0,tiles=0,name=''}
                                m.moves=m.moves+1;m.tiles=m.tiles+t
                                tempo.mem[ids[1]]=m;tempo.dirty=true
                            end
                        end
                    end
                    tempo.prev[i]={x=ex,y=ey,frame=fr,floor=state.floor}
                else tempo.prev[i]=nil end
            end
        end
        state.tempo_save=function()
            if not tempo.dirty then return end
            local ids={}
            for id in pairs(tempo.mem) do ids[#ids+1]=id end
            table.sort(ids)
            local f=io.open(tempo.path,'w')
            if not f then return end
            f:write('# art;bewegungen;felder;name  (Feldgegner-Tempo: Felder je eigenem Schritt, nur Schritte mit Bewegung)\n')
            for _,id in ipairs(ids) do
                local m=tempo.mem[id]
                f:write(string.format('%d;%d;%d;%s\n',id,m.moves,m.tiles,(m.name or ''):gsub('[;\r\n]',' ')))
            end
            f:close();tempo.dirty=false
        end
        -- Schnellster Gegner im Trupp: Felder je Bewegung (nur mit genug Messungen) oder nil.
        state.enemy_fast=function(ids)
            local best
            for _,id in ipairs(ids or {}) do
                local m=tempo.mem[id]
                if m and m.moves>=CFG.FAST_ENEMY_MIN then
                    local v=m.tiles/m.moves
                    if not best or v>best then best=v end
                end
            end
            return best
        end
        log('Kampf-Recorder aktiv; Gefahrengedaechtnis: '..CFG.RUN_ROOT..'gegner_gefahr.txt')
    else log('Kampf-Recorder nicht geladen: '..tostring(blog_module)) end
end
state.loot={enabled=CFG.AUTO_LOOT,points=0,ranks={}}
local function loot_edge(x,y,nx,ny,dir)
    if not in_map_region(x,y) or not in_map_region(nx,ny) then return false end
    if not edge_allowed(x,y,nx,ny,dir) or edge_is_blocked(x,y,dir)
        or state.danger_edges[edgekey(x,y,dir)] then return false end
    local dest=basetile(tile(nx,ny));local gx,gy=stairs()
    -- Loot detours never introduce the unknown-20 fallback used by the stair route.
    return (nx==gx and ny==gy) or is_door_lane(nx,ny)
        or (CFG.EDGE_WALLS and (walk_tile(tile(nx,ny)) or is_door_portal(nx,ny)))
        or (is_door_portal(nx,ny) and (dest==0 or dest==0x10 or dest==0x20))
        or dest==0 or dest==0x08 or dest==0x18
        or (top_edge_10(nx,ny) and top_edge_step(x,y,nx,ny,dir))
end
local function recovery_step_allowed(x,y,dir,goal)
    if battle() or field_input_blocked() then return false end
    local nx,ny=x+dir.dx,y+dir.dy
    if not in_map_region(nx,ny) or not edge_allowed(x,y,nx,ny,dir)
        or edge_is_blocked(x,y,dir) or state.danger_edges[edgekey(x,y,dir)] then return false end
    local enemies=enemy_map()
    for _,enemy in ipairs(enemies) do
        if enemy.x==nx and enemy.y==ny then return false end
    end
    if goal.kind=='chest' then
        local tx,ty=stairs()
        return (nx~=tx or ny~=ty) and loot_edge(x,y,nx,ny,dir)
    end
    local dest=basetile(tile(nx,ny))
    return (nx==goal.x and ny==goal.y) or is_door_lane(nx,ny)
        or (CFG.EDGE_WALLS and (walk_tile(tile(nx,ny)) or is_door_portal(nx,ny)))
        or (is_door_portal(nx,ny) and (dest==0 or dest==0x10 or dest==0x20))
        or dest==0 or dest==0x08 or dest==0x18
        or (top_edge_10(nx,ny) and top_edge_step(x,y,nx,ny,dir))
        or (goal.unknown20 and dest==0x20)
end
state.stair_retries=0
state.spawned_on_stairs=false

local function retrigger_stair(old_sig,x,y)
    if state.stair_retries>=CFG.STAIR_MAX_RETRIES then
        record_event('stop_stair_retry_limit','attempts='..state.stair_retries)
        error('Treppenwechsel trotz begrenztem Weg-/Zurueck-Test nicht bestaetigt.')
    end
    state.stair_retries=state.stair_retries+1
    state.spawned_on_stairs=false
    log('TREPPEN-RETRY '..state.stair_retries..': sicheres Nachbarfeld und zurueck; links bevorzugt.')
    record_event('stair_retry_start','attempt='..state.stair_retries)
    local result=stair_retry.attempt({
        pos=pos,stairs=stairs,signature=signature,
        ready=function() return not battle() and not field_input_blocked() and map_probe() end,
        record=record_event,
        can_leave=function(px,py,nx,ny,dir)
            if not in_map_region(nx,ny) or is_door_connector(nx,ny) then return false end
            local v=basetile(tile(nx,ny))
            if CFG.EDGE_WALLS then
                if not walk_tile(tile(nx,ny)) or grass_tile(tile(nx,ny)) then return false end
            elseif v~=0 and not (v==0x10 and top_edge_step(px,py,nx,ny,dir)) then return false end
            local back={name=dir.back,dx=-dir.dx,dy=-dir.dy}
            if not edge_allowed(px,py,nx,ny,dir) or not edge_allowed(nx,ny,px,py,back)
                or edge_is_blocked(px,py,dir) or edge_is_blocked(nx,ny,back)
                or state.danger_edges[edgekey(px,py,dir)] then return false end
            local enemies=enemy_map()
            for _,e in ipairs(enemies) do if md(nx,ny,e.x,e.y)<=1 then return false end end
            return true
        end,
        move=function(dir,gx,gy)
            if state.actions>=CFG.MAX_ACTIONS then error('Aktionslimit beim Treppen-Retry erreicht.') end
            state.actions=state.actions+1
            return do_move(dir,gx,gy)
        end,
    })
    if result=='returned' or result=='changed' then
        local outcome=await_floor(old_sig,x,y)
        if outcome=='unknown' and state.stair_retries<CFG.STAIR_MAX_RETRIES then
            return retrigger_stair(old_sig,x,y)
        end
        return outcome
    elseif result=='no_safe_neighbor' then
        record_event('stop_stair_no_safe_neighbor','')
        error('Kein sicheres Nachbarfeld fuer Treppen-Retry; keine blinden Eingaben.')
    end
    return result
end
monitor=monitor_module.new({
    output_dir=CFG.RUN_ROOT,
    title='Lufia II - Ahnenhoehlen-Bot v1.7.9 / Live-Monitor',
    route_options={enemy_cost=12,near_cost=1},
    toggle_pause=function()
        state.manual_pause=not state.manual_pause
        return state.manual_pause
    end,
    context=function() return state end,
    enemies=function() local e=enemy_map();return e end,
    edge=function(x,y,nx,ny,dir)
        if not in_map_region(x,y) or not in_map_region(nx,ny) then return false end
        if not edge_allowed(x,y,nx,ny,dir) or edge_is_blocked(x,y,dir)
            or state.danger_edges[edgekey(x,y,dir)] then return false end
        local dest=basetile(tile(nx,ny));local gx,gy=stairs()
        return (nx==gx and ny==gy) or is_door_lane(nx,ny)
            or (CFG.EDGE_WALLS and (walk_tile(tile(nx,ny)) or is_door_portal(nx,ny)))
            or (is_door_portal(nx,ny) and (dest==0 or dest==0x10 or dest==0x20))
            or dest==0 or dest==0x08 or dest==0x18
            or (top_edge_10(nx,ny) and top_edge_step(x,y,nx,ny,dir))
            or (state.last_plan_unknown==true and dest==0x20)
    end,
})
local function make_recovery(item_id,mp_trigger)
    local controller=healing_module.new({
    read8=r,
    observe=function() return monitor_module.core.decode(r) end,
    epoch=function() return state.input_epoch end,
    frame=frame,
    emit=function(kind,details)
        state.last='VERSORGUNG: '..kind
        record_event(kind,details)
        if kind~='heal_input' and kind~='revive_input' and kind~='mp_input' and kind~='stat_input' and kind~='cure_input' and kind~='curse_input' then log('VERSORGUNG '..kind..': '..details) end
        pcall(monitor.event,kind,details,monitor_module.core.decode(r))
        if kind=='heal_fault' or kind=='revive_fault' or kind=='mp_fault' or kind=='stat_fault' or kind=='cure_fault' or kind=='curse_fault' then pcall(monitor.mark,'Versorgung Fehler') end
    end,
},{party_threshold=CFG.HEAL_PARTY_THRESHOLD,critical_threshold=CFG.HEAL_CRITICAL_THRESHOLD,
    target_fraction=CFG.HEAL_TARGET_FRACTION,item_id=item_id,
    -- 24.11. [Nutzer]: ohne Heilzauber KP-Traenke schon unter 90 % (ab 3 Traenken im Beutel).
    no_spell_threshold=CFG.POTION_NO_SPELL_THRESHOLD,
    -- 24.11. [Nutzer]: Heilsirup heilt eine lebende Figur unter 25 %, wenn sonst nichts heilen kann.
    heal_critical_below=item_id==9 and CFG.MIRACLE_HEAL_BELOW or nil,
    -- 05.12. [Nutzer]: Heilsirup auch zum MP-Auffuellen (ohne andere MP-Items, Reserve zum Beleben).
    miracle_mp_below=item_id==9 and CFG.MIRACLE_MP_BELOW or nil,
    miracle_mp_min_stock=item_id==9 and CFG.MIRACLE_MP_MIN_STOCK or nil,
    -- 25.11. [Nutzer]: Kraftwasser erst, wenn einer Figur mindestens 30 KP fehlen (oder sie kritisch ist).
    min_missing=item_id==2 and CFG.KRAFTWASSER_MIN_MISSING or nil,
    max_uses=(item_id==8 or item_id==9 or item_id==0x0A) and 4 or (item_id>=5 and item_id<=7) and 1 or (item_id>=0x11 and item_id<=0x16) and 20 or 40,
    defer_to=item_id==9 and {8} or nil,mp_trigger=mp_trigger})
    controller.enabled=CFG.AUTO_HEAL
    return controller
end
local recovery_controllers={make_recovery(8),make_recovery(9),make_recovery(2),make_recovery(3),make_recovery(4)}
if CFG.AUTO_STAT_ITEMS then
    for _,item_id in ipairs({0x13,0x14,0x16,0x11,0x15,0x12}) do
        recovery_controllers[#recovery_controllers+1]=make_recovery(item_id)
    end
end
-- 15.11.: im Lauf gemessene Feldheilmengen je Figur/Zauber (Plan und MP-Regel teilen sie).
state.heal_amounts={}
if CFG.AUTO_FIELD_SPELLS then
    local spells=spell_module.new({read8=r,menu=healing_module.menu,frame=frame,
        observe=function() return monitor_module.core.decode(r) end,
        epoch=function() return state.input_epoch end,
        emit=function(kind,details)
            state.last='ZAUBER: '..kind
            record_event(kind,details)
            if kind~='spell_input' then log('ZAUBER '..kind..': '..details) end
            pcall(monitor.event,kind,details,monitor_module.core.decode(r))
            if kind=='spell_fault' then pcall(monitor.mark,'Zauber Fehler') end
        end,
    },{party_threshold=CFG.HEAL_PARTY_THRESHOLD,critical_threshold=CFG.HEAL_CRITICAL_THRESHOLD,
        target_fraction=CFG.SPELL_TARGET_FRACTION,amounts=state.heal_amounts})
    spells.enabled=CFG.AUTO_HEAL
    state.full_heal_tables={spells.settings}
    table.insert(recovery_controllers,1,spells)
    state.spell_controller=spells
    if CFG.AUTO_MP_ITEMS then
        -- Same thresholds as the spell controller: an MP item is used only when its plan
        -- reports that no caster can afford the needed healing/revival spell.
        local spell_options={party_threshold=CFG.HEAL_PARTY_THRESHOLD,
            critical_threshold=CFG.HEAL_CRITICAL_THRESHOLD,target_fraction=CFG.SPELL_TARGET_FRACTION,
            amounts=state.heal_amounts}
        state.full_heal_tables[#state.full_heal_tables+1]=spell_options
        local function mp_trigger(o) return spell_module.mp_need(o,spell_options) end
        -- After spells and revival items, before HP potions.
        for k,item_id in ipairs({5,6,7}) do
            table.insert(recovery_controllers,3+k,make_recovery(item_id,mp_trigger))
        end
    end
end
-- 17.11. Gegengift (Nutzerwunsch): nur im Menue, vor allen Heilungen (Gift sperrt sonst die
-- Gruppenheilung). Aktiv nur, wenn Item 0x0A in der ROM-Namenstabelle wirklich 'Gegengift' heisst.
if CFG.AUTO_CURE_POISON then
    local okn,names=pcall(item_data_module.parse_names,function(off) return memory.read_u8(off,'CARTROM') end)
    if okn and names and names[0x0A]=='Gegengift' then
        -- 18.11.: nach dem Zauber-Controller (Serum zuerst, 2 MP); Gegengift, wenn kein Serum moeglich.
        local pos=1
        for k,c in ipairs(recovery_controllers) do if c==state.spell_controller then pos=k+1 end end
        table.insert(recovery_controllers,pos,make_recovery(0x0A))
        log('Gegengift-Versorgung aktiv (ROM-Name bestaetigt).')
    else
        log('Gegengift-Versorgung aus: ROM-Name fuer 0x0A nicht bestaetigt ('..tostring(okn and names and names[0x0A])..').')
        record_event('cure_disabled','name='..tostring(okn and names and names[0x0A]))
    end
end
-- 26.11. [Nutzer]: Fluchheiler (0x2C) nach den Heilungen; nur wenn die DE-ROM 0x2C 'Fluchheiler' nennt.
if CFG.AUTO_CURSE_LIFT then
    local okn,names=pcall(item_data_module.parse_names,function(off) return memory.read_u8(off,'CARTROM') end)
    if okn and names and names[0x2C]=='Fluchheiler' then
        state.curse_controller=make_recovery(0x2C)
        recovery_controllers[#recovery_controllers+1]=state.curse_controller
        log('Fluchheiler aktiv (ROM-Name bestaetigt).')
    else
        log('Fluchheiler aus: ROM-Name fuer 0x2C nicht bestaetigt ('..tostring(okn and names and names[0x2C])..').')
        record_event('curse_lift_disabled','name='..tostring(okn and names and names[0x2C]))
    end
end
state.healing=recovery_controllers[1]
if CFG.AUTO_CAPSULE_FEED then
    -- 05.12.: Item-IDs der Checkliste (fuer den Fuetter-Schutz) einmal sammeln.
    do
        local ids={[0x02C]=true}   -- Fluchheiler [Nutzer 05.12.: "1 Fluchheiler fuer Maxim ist wichtig"]
        local c=loot_values.checklist or {}
        local function add(list) for _,id in ipairs(list or {}) do ids[id]=true end end
        for _,id in pairs(c.items or {}) do ids[id]=true end
        for _,l in pairs(c.any_item or {}) do add(l) end
        for _,g in pairs(c.at_least or {}) do
            add(g.items)
            for _,grp in ipairs(g.groups or {}) do
                add(grp.items)
                for _,combo in ipairs(grp.combos or {}) do add(combo) end
            end
        end
        state.checklist_ids=ids
    end
    local okc,cf=pcall(load_strategy,'lufia_capsule_feed.lua')
    if okc then
        state.capsule_feed=cf.new({read8=r,frame=frame,
            observe=function() return monitor_module.core.decode(r) end,
            epoch=function() return state.input_epoch end,
            menu=healing_module.menu,list_position=healing_module.list_position,
            names=function() return state.item_names_de end,
            battles=function() return state.battles or 0 end,
            -- 27.11. [Nutzer]: ueberzaehliges Futter nach ROM-Wert/Appetit; erst wenn Optimal gelaufen ist.
            food=function(id) return state.capsule_food and state.capsule_food(id) or nil end,
            bars=function(form,tier,wish) return state.capsule_bars and state.capsule_bars(form,tier,wish) or 0 end,
            -- 27.11. [Nutzer]: Items aus blauen Truhen nie verfuettern. Blau = im Lauf aus blauer Truhe
            -- erhalten, oder schon beim Start im Beutel (nach einer Niederlage bleiben nur blaue Items).
            -- 29.11.: Prioritaetsitems (Todeswaffen, Gotteshand) ebenfalls nie verfuettern.
            -- 05.12. [Serie F1 Lauf 3: Dekarschwert auf Etage 89 verfuettert]: alle Checklisten-Teile (Dekarschwert,
            -- Finisher, Todeswaffen, Kombi-Teile wie Fluchheiler 0x02C) nie verfuettern.
            -- 06.12. [Nutzer]: vor dem Endkampf alle Reste verfuettern (Vorraete/Fluchheiler schuetzt cfg.supplies).
            protected=function(id) if state.boss_mode then return false end
                return state.blue_items and state.blue_items[id]
                or loot_values.priority_items and loot_values.priority_items[id]
                or state.checklist_ids and state.checklist_ids[id] and true or false end,
            equipment_settled=function()
                local e=state.equipment
                if not e or not e.enabled or e.disabled then return true end
                return not e.pending and e.last_floor~=nil
            end,
            emit=function(kind,details)
                record_event(kind,details)
                if kind~='capsule_input' then log('KAPSEL '..kind..': '..details) end
            end})
    else log('Kapsel-Fuettern nicht geladen: '..tostring(cf)) end
    -- 05.12. [Nutzer]: Start mitten in der Hoehle (Speicherstand, z. B. Etage 58 mit Fran) -> das gespeicherte
    -- Kapselmonster behalten, nicht neu auslosen.
    local deep_start=r(0x1E696)>2
    if state.capsule_feed and deep_start then record_event('capsule_pick','keep;raw_floor='..r(0x1E696)) end
    if state.capsule_feed and not deep_start and type(CFG.CAPSULE_RANDOM_PICK)=='table' then
        local sum=0
        for id=0,6 do sum=sum+(CFG.CAPSULE_RANDOM_PICK[id] or 0) end
        if sum>0 then
            local roll=math.random()*sum
            local pick=6
            for id=0,6 do
                roll=roll-(CFG.CAPSULE_RANDOM_PICK[id] or 0)
                if roll<0 then pick=id;break end
            end
            state.capsule_feed.switch_target=pick
            record_event('capsule_pick','target='..pick)
            log('Kapselmonster fuer diesen Lauf ausgelost: id '..pick)
        end
    end
    -- Beutel beim Start = blaue Items aus dem vorigen Lauf (oder Startvorraete): nie verfuettern.
    local okd,o0=pcall(monitor_module.core.decode,r)
    state.blue_items={}
    local n=0
    for id,q in pairs(okd and o0 and o0.inventory or {}) do if q>0 then state.blue_items[id]=true;n=n+1 end end
    record_event('capsule_protected_start','n='..n)
end
-- 13.11.: Itemrecords einmal aus CARTROM lesen (nur lesen), gemeinsam fuer Truhenbewertung
-- und Ringe/Steine. Die Bewertung braucht nur den ROM-Fingerabdruck (geht schon am
-- Hoehlenstart); Ausruesten verlangt weiterhin die Live-Pruefung der getragenen Items.
local item_rom={parsed=nil,error=nil,fingerprint=false}
local function item_records()
    if item_rom.parsed==nil and not item_rom.error then
        local ok,res=pcall(item_data_module.parse,function(off) return memory.read_u8(off,'CARTROM') end)
        if ok then
            item_rom.parsed=res;item_rom.fingerprint=item_data_module.fingerprint(res)
            local okn,names=pcall(item_data_module.parse_names,function(off) return memory.read_u8(off,'CARTROM') end)
            state.item_names_de=okn and names or nil
            log('Itemdaten aus ROM gelesen; Fingerabdruck '..(item_rom.fingerprint and 'ok' or 'abweichend'))
            -- 26.11.: Fluchliste fuer den Fluchheiler direkt aus dem ROM-Fluchbit.
            if state.curse_controller and state.curse_controller.settings then
                local set,n={},0
                for id,it in pairs(res) do if it.cursed and it.slot and id<0x1D3 then set[id]=true;n=n+1 end end
                if n>0 then state.curse_controller.settings.cursed=set end
                record_event('curse_list','n='..n)
            end
            record_event('item_data','fingerprint='..tostring(item_rom.fingerprint))
        else
            item_rom.error=tostring(res)
            log('Itemdaten nicht lesbar: '..item_rom.error);record_event('item_data','error')
        end
    end
    return item_rom.parsed
end
-- 27.11. Kapsel-Futter: Wert/Stufe je Item und Balken je Klasse (Tabellen aus der DE-ROM, einmal gelesen).
local capsule_food_tables=nil
local function food_tables()
    if capsule_food_tables==nil then
        local ok,t=pcall(item_data_module.parse_capsule_food,function(off) return memory.read_u8(off,'CARTROM') end)
        capsule_food_tables=ok and t or false
        record_event('capsule_food_tables',capsule_food_tables and 'valid' or ('invalid:'..tostring(t)))
        log('Kapsel-Futtertabellen aus ROM: '..(capsule_food_tables and 'bestaetigt' or 'nicht bestaetigt - nur Wunsch-Fuettern'))
    end
    return capsule_food_tables or nil
end
state.capsule_food=function(id)
    local items,t=item_records(),food_tables()
    if not items or not t or not items[id] then return nil end
    return {tier=item_data_module.food_tier(t,items[id]),value=items[id].value}
end
state.capsule_bars=function(form,tier,wish) return item_data_module.food_bars(food_tables(),form,tier,wish) end
-- Truhen nach Etage 20: Ausruestung, die dem Kapselmonster noch Balken braechte, ist erwuenscht.
loot_values.capsule_food=function(o,id)
    local cap=o.capsule
    if not CFG.AUTO_CAPSULE_FEED or not cap or not cap.valid or not cap.form or cap.form>=4 then return false end
    local f=state.capsule_food(id)
    return f~=nil and f.tier~=nil and f.tier>=(cap.craving or 0) and state.capsule_bars(cap.form,f.tier,false)>0
end
-- 30.11. Ring-Erkennung fuer die Truhenwahl (Platz 5 laut ROM-Itemdaten).
loot_values.is_ring=function(id)
    local items=item_records()
    local it=items and items[id]
    return it~=nil and it.slot==item_data_module.RING_SLOT
end
local valuation=loot_values.equipment_valuation
local valuation_ip=valuation and {values=valuation.ip_class_values,weight=valuation.ip_weight}
if valuation and valuation.enabled then
    loot_values.equipment_value=function(o,id)
        local items=item_records()
        if not items or not item_rom.fingerprint then return nil end
        return (item_data_module.equipment_value(items,o,id,valuation))
    end
end
-- Ringe/Steine: Itemrecords einmal aus CARTROM lesen (nur lesen). Vorschlaege erst, wenn
-- alle getragenen Items zur Slotart und Charaktermaske passen (deutsche Laufevidenz:
-- 60 Optimal-Kombinationen aus 38 Aufnahmen stimmen mit den Records ueberein).
local accessory_plan=nil
if CFG.AUTO_EQUIP and CFG.AUTO_ACCESSORIES then
    local parsed,items,item_state=nil,nil,'unchecked'
    accessory_plan=function(o,index)
        if item_state=='unchecked' and not parsed then
            parsed=item_records()
            if not parsed then item_state='rom_unavailable: '..tostring(item_rom.error) end
        end
        if item_state=='unchecked' then
            local valid,why=item_data_module.validate(parsed,o)
            if valid then
                items,item_state=parsed,'valid'
                log('Itemdaten bestaetigt: '..tostring(why)..' getragene Items passen.')
                record_event('accessory_data','valid;checked='..tostring(why))
            elseif why=='too_little_equipment_evidence' and item_rom.fingerprint then
                -- 14.11.: Zu Laufbeginn traegt niemand etwas; der ROM-Fingerabdruck
                -- (Dekarschwert, Goldauge, Hexenring, Kraftwasser) belegt die Records auch
                -- ohne getragene Teile. Fehlpassungen getragener Teile stoppen weiterhin.
                items,item_state=parsed,'valid'
                log('Itemdaten per ROM-Fingerabdruck bestaetigt.')
                record_event('accessory_data','valid;checked=fingerprint')
            elseif why=='too_little_equipment_evidence' then
                return nil,why
            else
                item_state='invalid: '..tostring(why)
            end
        end
        if item_state~='valid' then
            if not state.accessory_data_reported then
                state.accessory_data_reported=true
                log('Ringe/Steine deaktiviert: '..item_state);record_event('accessory_data',item_state)
            end
            return nil,item_state
        end
        -- 01.12. [Nutzer]: ab Etage 99 (vor dem Endgegner) keine Todeswaffe mehr anlegen - nach dem Fluchheiler
        -- legt Optimal/Ausruestung die beste normale Waffe an.
        -- 06.12. [Nutzer]: Endkampf - Waffe/Stein nach geschaetztem Boss-Schaden ueber 3 Runden (Bruchteil-IP,
        -- starke IP, ANG); verfluchte Teile nie.
        if state.boss_mode and boss_module then
            return boss_module.plan_member(items,o,index,{ip_table=item_data_module.IP,
                atp=function(c) return r(c.ptr+0x29)+256*r(c.ptr+0x2A) end,
                gauge=function(c) return r(c.ptr+0xBC) end})
        end
        local df=state.dungeon_floor_now and state.dungeon_floor_now() or nil
        local opts=valuation and {weights=valuation.stat_weights,ip=valuation_ip} or {}
        if df and df>=healing_module.RELEASE_DEADLY_FROM_FLOOR then opts.weapon_wearer={} end
        return item_data_module.plan_member(items,o,index,opts)
    end
end
if CFG.AUTO_BATTLE_CONTROL and CFG.COMBAT_MODE=='attack' then
    local ok,bc=pcall(load_strategy,'lufia_battle_control.lua')
    if ok then
        local class_values=loot_values.equipment_valuation and loot_values.equipment_valuation.ip_class_values or {}
        local ip_cache={}
        state.battle_control=bc.new({read8=r,battle=battle,
            frame=function(pad) frame(pad) end,
            emit=function(kind,details)
                record_event(kind,details)
                if kind~='battle_input' then log('KAMPF '..kind..': '..details) end
                if kind=='battle_action' or kind=='battle_plan' then state.last='KAMPF: '..details end
            end,
            -- IP eines Ausruestungsteils aus den ROM-Itemrecords [ROM-DE] und M.IP (Kosten/Klasse).
            ip_of=function(id)
                if ip_cache[id]~=nil then return ip_cache[id] or nil end
                local items=item_records()
                local it=items and items[id]
                local info=it and it.ip and it.ip~=0 and item_data_module.IP[it.ip]
                ip_cache[id]=info and {id=it.ip,class=info.class,cost=info.cost} or false
                return ip_cache[id] or nil
            end,
            ip_value=function(ip) return class_values[ip.class] or 0 end,
            -- 22.11. Deutsche Zaubertabelle aus CARTROM (nur lesen, Gegenprobe in parse_spells).
            spell_info=function(id)
                if state.spell_table==nil then
                    local oks,t=pcall(item_data_module.parse_spells,function(off) return memory.read_u8(off,'CARTROM') end)
                    state.spell_table=oks and t or false
                    record_event('spell_data',state.spell_table and 'valid' or ('invalid:'..tostring(t)))
                    log('Zaubertabelle aus ROM: '..(state.spell_table and 'bestaetigt' or 'nicht bestaetigt'))
                end
                return state.spell_table and state.spell_table[id] or nil
            end,
            -- 22.11. Gefahr des aktuellen Trupps aus dem Gedaechtnis (IP-/Sog-Regel).
            battle_danger=function(ids)
                if not (state.blog and state.blog_module) then return nil,#ids end
                return state.blog_module.group_danger(state.blog.memory,ids,CFG.DANGER_MIN_BATTLES)
            end,
            -- 29.11. [Nutzer, Meuchler Etage 37]: schnelle Arten (Felder je Bewegung) -> alles raushauen.
            enemy_fast=function(ids) return state.enemy_fast and state.enemy_fast(ids) or nil end,
            force_allout=function() return state.force_allout==true end,
            ip_save=function(id)
                if state.boss_mode then return false end
                -- 06.12. IP-Farmen: im Farmkampf und danach bis zum Endgegner spart die ganze Gruppe.
                if state.ipfarm or state.ipfarm_done then return true end
                return CFG.IP_SAVE_DEKAR_FROM~=nil and id==5 and IPF.floor()>=CFG.IP_SAVE_DEKAR_FROM
            end,
            ipfarm=function() return state.ipfarm~=nil and state.ipfarm.active end,
            ipfarm_careful=function() return IPF.floor()>=(CFG.IPFARM_CAREFUL_FROM or 98) end,
            -- 06.12. Beutelplatz (0..95) eines Items mit Bestand, sonst nil [Beutel 7E:0A8D, Wort = Menge<<9 | Item].
            bag_slot=function(item)
                for i=0,95 do
                    local w=r(0x0A8D+2*i)+256*r(0x0A8E+2*i)
                    if w%0x200==item and w>=0x200 then return i end
                end
                return nil
            end,
            ipfarm_finishing=function() return state.ipfarm~=nil and state.ipfarm.finishing end,
            ipfarm_finish=function(reason)
                if state.ipfarm and not state.ipfarm.finishing then
                    state.ipfarm.finishing=true;state.ipfarm.reason=reason
                    record_event('ipfarm_finish','grund='..tostring(reason))
                    log('IP-FARMEN: Drachen jetzt besiegen ('..tostring(reason)..').')
                end
            end,
            -- 06.12. Endkampf: nur Schaden (lufia_boss.lua).
            boss_mode=function() return state.boss_mode==true end,
            boss=boss_module,
            -- 29.11. [Referenz, Arten ueber ROM-Werte]: Sofort-Tod-Immunitaet und Elementfaktor je Art.
            death_immune=function(species)
                local sp=enemy_patterns and enemy_patterns.species[species]
                return sp~=nil and sp.death_immune==true
            end,
            element_factor=function(species,element)
                local sp=enemy_patterns and enemy_patterns.species[species]
                if not sp then return 1 end
                local f=1
                for _,x in ipairs(sp.immune or {}) do if x==element then return 0 end end
                for _,x in ipairs(sp.weak or {}) do if x==element then f=f*2 end end
                for _,x in ipairs(sp.resist or {}) do if x==element then f=f*0.5 end end
                return f
            end,
            -- 01.12.: Kampfmodell (Zielwahl, Zauber nach Toetungsschwelle, berechnete Gefahr).
            combat_model=CFG.COMBAT_MODEL and combat_model or nil,
            enemy_data=CFG.COMBAT_MODEL and enemy_data or nil,
            enemy_stats=CFG.COMBAT_MODEL and enemy_data and function(species) return enemy_data.stats[species] end or nil},
            {use_targets=CFG.SMART_TARGETS,use_kill_spells=CFG.KILL_SPELLS})
    else log('Kampfcontroller nicht geladen: '..tostring(bc)) end
end
local equipment=equipment_module.new({read8=r,frame=frame,accessory_plan=accessory_plan,
    observe=function() return monitor_module.core.decode(r) end,
    epoch=function() return state.input_epoch end,
    emit=function(kind,details)
        state.last='AUSRUESTUNG: '..kind
        record_event(kind,details)
        if kind~='equipment_input' then log('AUSRUESTUNG '..kind..': '..details) end
        pcall(monitor.event,kind,details,monitor_module.core.decode(r))
        if kind=='equipment_fault' or kind=='accessory_fault' then pcall(monitor.mark,'Ausrüstung Fehler') end
    end,
},{interval_floors=CFG.EQUIP_INTERVAL_FLOORS})
equipment.enabled=CFG.AUTO_EQUIP
state.equipment=equipment
-- 29.11. [Nutzer]: Formation Dekar/Guy vorne, Maxim/Artea hinten (lufia_formation.lua).
local formation=nil
if CFG.AUTO_FORMATION then
    local okf,fm=pcall(load_strategy,'lufia_formation.lua')
    if okf and fm then
        formation=fm.new({read8=r,frame=frame,menu=equipment_module.menu,
            observe=function() return monitor_module.core.decode(r) end,
            epoch=function() return state.input_epoch end,
            emit=function(kind,details)
                state.last='FORMATION: '..kind
                record_event(kind,details)
                if kind~='formation_input' then log('FORMATION '..kind..': '..details) end
            end})
    else log('Formation nicht geladen: '..tostring(fm)) end
end
state.formation=formation
-- 17.11. Ergebnis fuer Nutzer: erreichte Etage, verstaendlicher Grund, Bestwert ueber alle Laeufe
-- (Datei bestwert.txt) und eine Zeile je Lauf in lauf_uebersicht.csv (beides lokal im Lab-Ordner).
local BEST_FILE=CFG.RUN_ROOT..'bestwert.txt'
do
    local f=CFG.RUN_RECORD and io.open(BEST_FILE,'r')
    if f then
        local txt=f:read('*a') or '';f:close()
        state.best_floor=tonumber(txt:match('best_floor=(%d+)'))
        state.best_floor_date=txt:match('date=([^\r\n]+)')
    end
end
function state.dungeon_floor_now()
    return state.start_dungeon_floor and state.start_dungeon_floor+state.floor-1 or nil
end
local function friendly_end(reason)
    local s=tostring(reason or '')
    local counts=state.run_counts or {}
    if state.goal_complete or counts.success then return 'Ziel erreicht',true end
    if s:find('Bosslogik fehlt noch') then return 'Bosslogik fehlt noch (Start auf Etage 99)' end
    do local t=s:match('Endkampf beendet: ([^\n]*)');if t then return 'Endkampf: '..t:sub(1,90) end end
    if s:find('Endkampf gestoppt') then return 'Endkampf: Sicherheitsstopp' end
    if s:find('Endetage erreicht') then return 'Endetage erreicht (Speicherstand fuer den Endkampf)' end
    if s:find('Ausgang der Ahnenhoehle') then return 'Gruppe besiegt (zurueck am Hoehleneingang)' end
    if s:find('Pfad nicht gefunden') then return 'Kein Weg zur Treppe gefunden' end
    if s:find('Bewegungsschleife') or s:find('ohne Fortschritt') or s:find('derselben Kante') then return 'Festgelaufen (Schleifenschutz)' end
    if s:find('Lua gestoppt') then return 'Manuell gestoppt' end
    if s:find('Feldsteuerung') then return 'Dialog oder Menue blieb offen' end
    if s:find('Truhe') then return 'Truhe: Sicherheitsstopp' end
    if s:find('Versorgung') or s:find('Optimal') then return 'Menue (Heilung/Ausruestung): Sicherheitsstopp' end
    if s:find('Kampfmarker') or s:find('Flucht') then return 'Kampf: Sicherheitsstopp' end
    if s=='Bot beendet' then return 'Aktionslimit erreicht' end
    return 'Fehler: '..(s:match('^[^\n]*') or s):gsub('%[string "main"%]:%d+: ',''):sub(1,90)
end
local function finalize(reason)
    local floor=state.dungeon_floor_now()
    local text,success=friendly_end(reason)
    local counts=state.run_counts or {}
    local previous=state.best_floor
    -- 30.11. [Nutzer]: Rekord nur, wenn der Lauf auf Etage 1 begann (60 -> 68 zaehlt nicht, 1 -> 68 schon).
    local from1=(state.start_dungeon_floor or 1)<=1
    local record=from1 and floor~=nil and (previous==nil or floor>previous)
    state.final={floor=floor,observed=state.floor,reason=text,success=success or false,record=record,
        previous_best=previous,seconds=os.time()-(state.run_started or os.time()),
        battles=state.battles or 0,chests=counts.chest_opened or 0}
    if EPISODE then EPISODE.final=state.final end
    log(string.format('ERGEBNIS: Etage %s erreicht - %s%s',tostring(floor or '?'),text,record and ' - NEUER BESTWERT!' or ''))
    if not CFG.RUN_RECORD then return end
    if record then
        state.best_floor=floor
        local f=io.open(BEST_FILE,'w')
        if f then f:write('best_floor='..floor..'\ndate='..os.date('%Y-%m-%d %H:%M')..'\n');f:close() end
    end
    local path=CFG.RUN_ROOT..'lauf_uebersicht.csv'
    local exists=io.open(path,'r')
    if exists then exists:close() end
    local f=io.open(path,'a')
    if f then
        if not exists then f:write('datum,startetage,erreichte_etage,grund,dauer_min,kaempfe,truhen,bestwert,lauf\n') end
        f:write(string.format('%s,%s,%s,%s,%d,%d,%d,%s,%s\n',os.date('%Y-%m-%d %H:%M'),
            tostring(state.start_dungeon_floor or ''),tostring(floor or ''),(text:gsub(',',' ')),
            math.floor(state.final.seconds/60),state.final.battles,state.final.chests,record and 'neu' or '',
            recorder.prefix and recorder.prefix:match('[^/\\]+$') or ''))
        f:close()
    end
end
-- 19.11. Messwrapper: dieselben Funktionen, nur mit Zeitmessung (alle Aufrufer profitieren).
do
    local raw_route,raw_move,raw_grass,raw_ready,raw_doors,raw_bounds,raw_event=
        route,do_move,grass_cut,await_map_ready,scan_doors,scan_bounds,record_event
    route=function(...) return timed('wegsuche',raw_route,...) end
    do_move=function(...) return timed('bewegung',raw_move,...) end
    grass_cut=function(...) return timed('gras',raw_grass,...) end
    await_map_ready=function(...) return timed('karte_pruefen',raw_ready,...) end
    scan_doors=function(...) return timed('karte_scannen',raw_doors,...) end
    scan_bounds=function(...) return timed('karte_scannen',raw_bounds,...) end
    record_event=function(...) return timed('ereignisse',raw_event,...) end
end
prof.start=prof.clock();prof.start_frame=0
local capsule_names={[0]='Avor','Basuk','Craos','Dulan','Erik','Fran','Gordo'} -- [Nutzer 27.11.]
-- 28.11. [Nutzer] Navigationsmessung (Schritt 1, nur messen): je Etage Schritte nach Ziel-Art,
-- Zielwechsel, Kaempfe, Truhen und eine gute Reihenfolge ueber die tatsaechlich geoeffneten Truhen
-- (Start -> Truhen -> Treppe; naechster Nachbar + 2-opt auf echten Wegstrecken der Etage).
local function nav_state()
    local n=state.nav
    if not n or n.floor~=state.floor then
        n={floor=state.floor,steps={},total=0,loot_switch=0,hunt_switch=0,battles0=state.battles or 0,opened={},plan=nil}
        state.nav=n
    end
    return n
end
local function nav_plan(o,analysis)
    local n=nav_state()
    if n.plan or not analysis or not analysis.steps_between or not analysis.path_to then return end
    local nodes={{kind='start',x=o.x,y=o.y}}
    for _,c in ipairs(o.chests or {}) do
        if c.valid and not c.open then
            -- Truhe: das erreichbare Nachbarfeld mit dem kuerzesten Weg vom Start
            local best
            for _,d in ipairs(DIRS) do
                local nx,ny=c.x+d.dx,c.y+d.dy
                local q=analysis.path_to(nx,ny)
                if q and (not best or #q<best.n) then best={x=nx,y=ny,n=#q} end
            end
            if best then nodes[#nodes+1]={kind='chest',index=c.index,x=best.x,y=best.y} end
        end
    end
    nodes[#nodes+1]={kind='stairs',x=o.sx,y=o.sy}
    local dist={}
    for i,a in ipairs(nodes) do
        dist[i]={}
        for j,b in ipairs(nodes) do
            dist[i][j]=i==j and 0 or analysis.steps_between(a.x,a.y,b.x,b.y)
        end
    end
    n.plan={nodes=nodes,dist=dist}
end
local function nav_tour(plan,want,to_stairs)
    local idx={}
    for i,nd in ipairs(plan.nodes) do if nd.kind=='chest' and want[nd.index] then idx[#idx+1]=i end end
    local last=#plan.nodes
    local D=plan.dist
    local function len(order)
        local t,cur=0,1
        for _,i in ipairs(order) do
            local d=D[cur][i];if not d then return nil end
            t=t+d;cur=i
        end
        if to_stairs then local d=D[cur][last];if not d then return nil end;t=t+d end
        return t
    end
    local order,left,cur={},{},1
    for _,i in ipairs(idx) do left[i]=true end
    for _=1,#idx do
        local bi,bd
        for i in pairs(left) do
            local d=D[cur][i]
            if d and (not bd or d<bd or d==bd and i<bi) then bi,bd=i,d end
        end
        if not bi then return nil,#idx end
        order[#order+1]=bi;left[bi]=nil;cur=bi
    end
    local best=len(order)
    local improved=best~=nil
    while improved do
        improved=false
        for i=1,#order-1 do
            for j=i+1,#order do
                local c={}
                for k=1,i-1 do c[#c+1]=order[k] end
                for k=j,i,-1 do c[#c+1]=order[k] end
                for k=j+1,#order do c[#c+1]=order[k] end
                local l=len(c)
                if l and l<best then order,best,improved=c,l,true end
            end
        end
    end
    return best,#idx
end
local function nav_report(reason)
    local n=state.nav
    if not n or n.floor~=state.floor then return end
    state.nav=nil
    local opened,left=0,0
    for _ in pairs(n.opened) do opened=opened+1 end
    local tour,direct,planned='-','-',0
    if n.plan then
        for _,nd in ipairs(n.plan.nodes) do
            if nd.kind=='chest' then planned=planned+1;if not n.opened[nd.index] then left=left+1 end end
        end
        local t=nav_tour(n.plan,n.opened,reason=='floor')
        tour=t and tostring(t) or '?'
        local d=n.plan.dist[1][#n.plan.nodes]
        direct=d and tostring(d) or '?'
    end
    local kinds={}
    for k,v in pairs(n.steps) do kinds[#kinds+1]=k..'='..v end
    table.sort(kinds)
    local details=string.format('reason=%s;floor=%d;steps=%d;%s;loot_switch=%d;hunt_switch=%d;battles=%d;chests=%d/%d;left=%d;tour=%s;direct=%s',
        reason,n.floor,n.total,table.concat(kinds,';'),n.loot_switch,n.hunt_switch,(state.battles or 0)-n.battles0,
        opened,planned,left,tour,direct)
    record_event('nav_floor',details)
    log('WEG '..details)
end
local function checklist_report()
    if not loot_module or not loot_module.checklist then return end
    local okd,o=pcall(monitor_module.core.decode,r)
    if not okd or not o then return end
    local all,st=loot_module.checklist(o,loot_values)
    local parts={}
    for k,v in pairs(st) do parts[#parts+1]=k..'='..(v and 1 or 0) end
    table.sort(parts)
    local txt=table.concat(parts,';')
    if txt~=state.checklist_text then
        state.checklist_text=txt
        record_event('checklist',string.format('complete=%d;%s',all and 1 or 0,txt))
        log('CHECKLISTE '..(all and 'KOMPLETT ' or '')..txt)
    end
    -- 02.12. [Nutzer]: Tiefenmodus, sobald die noetige Ausruestung (DEEP_NEEDS) da ist; bleibt dann an.
    if CFG.DEEP_FROM=='ausruestung' and not state.deep_ready then
        local ready=true
        for _,k in ipairs(CFG.DEEP_NEEDS or {}) do ready=ready and st[k]==true end
        if ready then
            state.deep_ready=true
            if loot_values.deep then loot_values.deep.from_floor=1 end
            record_event('deep_mode','on;reason=ausruestung;'..txt)
            log('TIEFENMODUS an: noetige Ausruestung komplett ('..txt..').')
        end
    end
end
local function prof_report(reason)
    pcall(nav_report,reason)
    pcall(evm_floor_report,reason)
    if state.tempo_save then pcall(state.tempo_save) end
    pcall(checklist_report)
    -- 27.11. [Nutzer]: Kapselbilanz (Schaden/Heilung) je Etagenwechsel und am Laufende.
    if state.blog and state.blog.capsule_report then
        local ok,lines=pcall(state.blog.capsule_report)
        for _,l in ipairs(ok and lines or {}) do
            record_event('capsule_stats','reason='..reason..';'..l)
            local id=tonumber(l:match('^id=(%d+)'))
            log('KAPSEL-BILANZ '..(capsule_names[id] or '?')..': '..l)
        end
    end
    if not CFG.PERF_LOG or not prof.start then return end
    local now=prof.clock()
    local wall=now-prof.start
    local frames=state.framecount-prof.start_frame
    local parts,known={},0
    for k,v in pairs(prof.t) do parts[#parts+1]={k,v};known=known+v end
    table.sort(parts,function(a,b) return a[2]>b[2] end)
    local txt={}
    for _,p in ipairs(parts) do
        if p[2]>=0.0005 then txt[#txt+1]=string.format('%s=%.2f/%d',p[1],p[2],prof.n[p[1]] or 0) end
    end
    local details=string.format('reason=%s;floor=%d;frames=%d;secs=%.2f;fps=%.1f;rest=%.2f;%s',reason,state.floor,
        frames,wall,wall>0 and frames/wall or 0,math.max(0,wall-known),table.concat(txt,';'))
    prof.t,prof.n={},{}
    prof.start=prof.clock();prof.start_frame=state.framecount
    record_event('perf_floor',details)
    log('ZEIT '..details)
end
-- 19.11. Ressourcen knapp? Nur gelesene Werte (Inventar 7E:0A8D, Zauber/MP im Figurendatensatz).
local function low_resources(o)
    if not o.party_valid then return false end
    for _,id in ipairs({2,3,4}) do if (o.inventory[id] or 0)>0 then return false end end
    local mp_items=(o.inventory[5] or 0)+(o.inventory[6] or 0)+(o.inventory[7] or 0)
    local revive_items=(o.inventory[8] or 0)+(o.inventory[9] or 0)
    local hp,mx,low,down=0,0,1,false
    for _,c in ipairs(o.party) do
        local fallen=c.hp==0 or math.floor(c.status/4)%2==1
        if fallen then down=true
        elseif c.max_hp>0 then
            hp=hp+c.hp;mx=mx+c.max_hp;low=math.min(low,c.hp/c.max_hp)
            for _,sp in ipairs(c.healing_spells) do
                local info=spell_module.spells[sp]
                -- Heilzauber bekannt und MP-Items vorhanden: MP auffuellen ist eine Ressource.
                if info and info.prior and mp_items>0 then return false end
                -- 19.11.: Helfer zaehlt jetzt als Heilmittel (Rueckfall im Zauber-Controller).
                if info and info.prior and c.mp>=info.mp then return false end -- Serum (ohne prior) heilt keine KP
            end
        end
    end
    if mx==0 then return false end
    local frac=hp/mx
    return frac<CFG.LOW_RESOURCE_PARTY or low<CFG.LOW_RESOURCE_MEMBER
        or down and revive_items==0 and frac<CFG.LOW_RESOURCE_DOWN_PARTY
end
-- 19.11. Schwung ins Leere: moved=true, wenn sich danach ein Feldgegner bewegt hat.
local function swing_once()
    if battle() or field_input_blocked() then return false,false end
    local before=record_enemies()
    hold({B=true},CFG.GRASS_B_FRAMES)
    state.evm_swing=(state.evm_swing or 0)+1   -- 05.12. Gegner-VM: Schlag erkennen
    idle(CFG.GRASS_WAIT_FRAMES)
    state.act_n=(state.act_n or 0)+1
    return record_enemies()~=before,before~=''
end
-- 02.12. Ausweichen/Anlaufen nach Bewegungsvorhersage (CFG.DODGE, lufia_enemy_motion.lua).
local DIR_BY_NAME,DIR_BY_DELTA={}, {}
for _,d in ipairs(DIRS) do DIR_BY_NAME[d.name]=d;DIR_BY_DELTA[d.dx..','..d.dy]=d end
-- Begehbar fuer einen Schritt (wie der Rueckzug: Kanten, Tueren, kein Gras/Truhe); grass=true erlaubt Gras.
local function field_open(x,y,nx,ny,grass)
    local dir=DIR_BY_DELTA[(nx-x)..','..(ny-y)]
    if not dir or not in_map_region(nx,ny) then return false end
    if not edge_allowed(x,y,nx,ny,dir) or edge_is_blocked(x,y,dir) then return false end
    local v=tile(nx,ny)
    if v==0x08 or v==0x18 or v==0x28 or v==0x38 then return grass==true end
    local dest=basetile(v)
    return is_door_lane(nx,ny) or (CFG.EDGE_WALLS and (walk_tile(v) or is_door_portal(nx,ny)))
        or (is_door_portal(nx,ny) and (dest==0 or dest==0x10 or dest==0x20)) or dest==0
end
-- Schritte bis (gx,gy) je Feld (Rueckwaerts-Breitensuche, Gras erlaubt); je Ziel und Etage zwischengespeichert.
local function goal_field(gx,gy)
    local k=gx..','..gy..':'..signature()..':'..state.floor
    local c=state.goal_field
    if c and c.key==k then return c.dist end
    local dist={[key(gx,gy)]=0}
    local queue={{gx,gy}};local head=1
    -- Truhe (nicht begehbar): ihre begehbaren Nachbarn sind 1 Schritt vom Ziel.
    local gv=tile(gx,gy)
    if gv==0x02 or gv==0x03 then
        for _,d in ipairs(DIRS) do
            local nx,ny=gx+d.dx,gy+d.dy
            local v=valid(nx,ny) and in_map_region(nx,ny) and tile(nx,ny)
            if v and (walk_tile(v) or basetile(v)==0 or is_door_lane(nx,ny)) and not (v==0x08 or v==0x18 or v==0x28 or v==0x38) then
                dist[key(nx,ny)]=1;queue[#queue+1]={nx,ny}
            end
        end
        head=2
    end
    while head<=#queue and head<=9000 do
        local p=queue[head];head=head+1
        local pd=dist[key(p[1],p[2])]
        for _,d in ipairs(DIRS) do
            local qx,qy=p[1]-d.dx,p[2]-d.dy
            local qk=key(qx,qy)
            if dist[qk]==nil and valid(qx,qy) and field_open(qx,qy,p[1],p[2],true) then
                dist[qk]=pd+1;queue[#queue+1]={qx,qy}
            end
        end
    end
    state.goal_field={key=k,dist=dist}
    return dist
end
-- 05.12. [Nutzer: "Ausweichen viel praeziser", "Kaempfe moeglichst von hinten beginnen", "Gegner, die wirklich im
-- Weg stehen: entschlossen kaempfen mit Erstschlag"] Ausweichen mit der exakten Gegner-VM (lufia_enemy_vm.lua,
-- Testskript 05.12.: Vorhersage 100 %). Liefert alt ('Up'/'Down'/'Left'/'Right'/'wait'/nil), vm_safe (gewaehlter
-- Schritt laut VM ohne Kampf ueber DODGE_VM_H Aktionen -> Wachen mit Standbild-Lagen duerfen ihn nicht sperren)
-- oder 'fallback' (VM nicht nutzbar -> altes Bewegungsmodell).
local function evm_world_now()
    if evm.now and evm.now_frame==emu.framecount() then return evm.now end
    local ok,w=pcall(evm.m.read_world,evm.io)
    if not ok then evm.fs.err=(evm.fs.err or 0)+1;return nil end
    evm.now,evm.now_frame=w,emu.framecount()
    return w
end
local function evm_trigger(x,y,range)
    for i=8,39 do
        if r(0x0622+i)==0 and r(0x0736+i)%128<64 then
            local ex,ey=r(0x06BA+i),r(0x06E2+i)
            -- verschwunden (0,0): Erscheinungsziel 7F:DB4C zaehlt (Teleporter)
            if ex==0 and ey==0 then ex,ey=r(0x1DB4C+2*i),r(0x1DB4D+2*i) end
            if (ex~=0 or ey~=0) and math.max(math.abs(ex-x),math.abs(ey-y))<=range then return true end
        end
    end
    return false
end
local function dodge_vm(x,y,dir,goal,gx,gy,P)
    if not evm_trigger(x,y,CFG.DODGE_VM_TRIGGER) then return nil,true end
    local w=evm_world_now()
    if not w then return 'fallback' end
    local M=evm.m
    local tx,ty=stairs()
    local field=goal_field(goal.x or gx,goal.y or gy)
    local fs=CFG.FIRST_STRIKE
    local hunt_slot=goal.kind=='hunt' and goal.slot or nil
    local h=state.hunt
    local patient=not (h and h.target_moves and h.target_moves>=CFG.FIRST_STRIKE_PATIENCE)
        or (h and h.ipfarm_target and hunt_slot==h.target) or false
    -- Wunschkontakt: mit Erstschlag-Wunsch nur 7F (nach FIRST_STRIKE_PATIENCE Jagdzuegen auch 3F), ungewollte Klassen
    -- mit dem Zielgegner meiden; ohne: jeder Kontakt mit dem Ziel ist willkommen (wie bisher).
    local want_cls=fs and {['7F']=-3,['3F']=patient and 0.8 or -1.0,normal=patient and 1.6 or 0.4,BF=2.4,['80']=3.2} or M.WANT
    local accept=fs and (patient and {['7F']=true} or {['7F']=true,['3F']=true}) or {['7F']=true,['3F']=true,normal=true}
    local opts={H=CFG.DODGE_VM_H,max_nodes=CFG.DODGE_VM_MAX_NODES,
        can=function(ax,ay,bx,by) return not (bx==tx and by==ty) and field_open(ax,ay,bx,by,false) end,
        dist=function(ax,ay) return field[key(ax,ay)] end,
        want=function(s) return s==hunt_slot end,want_cls=want_cls,
        cost=P('COST'),bad_w=fs and math.max(P('BAD_W'),CFG.FIRST_STRIKE_BAD_W) or P('BAD_W'),
        progress_w=P('PROGRESS_W'),wait_cost=P('WAIT_COST'),unsure_cost=CFG.DODGE_VM_UNSURE,
        near_cost=CFG.DODGE_VM_NEAR2,near_cost3=CFG.DODGE_VM_NEAR3}
    local okp,best,by=pcall(timed,'vmplan',M.plan,w,opts)
    if not okp then
        if not state.dodge_vm_error then state.dodge_vm_error=true;record_event('dodge_vm_error',tostring(best):sub(1,160)) end
        return 'fallback'
    end
    local planned=by and by[dir.name]
    state.vm_last={best=best and best.name,bc=best and best.contact,pc=planned and planned.contact,why='plan'}
    if not best or not planned then return nil,false end
    local fsx=evm.fs
    local N=CFG.DODGE_VM_NO_PROGRESS
    -- 2. Rueckgabewert 'engage': Kontakt ist geplant (Anlauf von hinten / Stufe c) -> keine Wache darf den Schritt sperren.
    local ENG='engage'
    local function choose(name,why,rec,safe)
        fsx.vm_dodge=(fsx.vm_dodge or 0)+1
        state.dodges=(state.dodges or 0)+1
        state.vm_dodge_at=state.actions
        record_event('dodge_vm',string.format('goal=%s;from=%s;to=%s;why=%s;cls=%s;slot=%s;tiefe=%s;score=%.2f>%.2f',
            goal.kind,dir.name,name,why,tostring(rec.cls),tostring(rec.slot),tostring(rec.depth),planned.score,rec.score))
        if safe~=nil then return name,safe end
        return name,(rec.contact==0 and not rec.want and not rec.unsure)
    end
    -- Tiefere Suche nach einem Anlauf, der im Ruecken eines der Gegner (slots) endet (Klassen acc).
    local function engage(slots,why,acc)
        local set,any={},false
        local ban=state.engage_ban or {}
        for _,s in ipairs(slots) do if not (ban[s] and state.actions<ban[s]) then set[s]=true;any=true end end
        if not any then return nil end
        local o2={}
        for k,v in pairs(opts) do o2[k]=v end
        o2.H=CFG.DODGE_VM_HUNT_H;o2.only_want=true;o2.accept=acc or accept;o2.dist=nil
        o2.want=function(s) return set[s]==true end
        local ok2,hb=pcall(timed,'vmplan',M.plan,w,o2)
        if ok2 and hb and hb.want then
            fsx.vm_engage=(fsx.vm_engage or 0)+1
            if hb.name==dir.name then
                record_event('engage_vm',string.format('why=%s;dir=%s;cls=%s;slot=%s;tiefe=%d',why,dir.name,hb.cls,tostring(hb.slot),hb.depth))
                return dir.name,hb
            end
            return (choose(hb.name,why,hb,ENG)),hb
        end
        return nil
    end
    local function commit(hb,acc)
        state.vm_commit={slot=hb.slot,acc=acc,n=1,battles=state.battles,floor=state.floor,
            limit=math.min(CFG.DODGE_VM_COMMIT_MAX,(hb.depth or 0)+CFG.DODGE_VM_COMMIT_SLACK),visits={[key(x,y)]=1}}
    end
    local function set_mode(m,why)
        local pr=state.dodge_progress
        if pr and pr.mode~=m then
            pr.mode=m
            record_event('vm_mode',string.format('mode=%s;why=%s;goal=%s;since=%d;slot=%s;cls=%s',m,why,goal.kind,pr.since,
                tostring(planned.slot),tostring(planned.cls)))
        end
    end
    -- Fortschritt zum Ziel: Zaehler fuer die Stufen a/b/c (nur Entscheidungen, bei denen ein Gegner stoert).
    local gk=(goal.kind or '?')..':'..tostring(goal.x or gx)..','..tostring(goal.y or gy)
    local dnow=field[key(x,y)] or math.huge
    local pr=state.dodge_progress
    if not pr or pr.goal~=gk then pr={goal=gk,best=dnow,since=0,c=0};state.dodge_progress=pr end
    if dnow<pr.best then pr.best=dnow;pr.since=0;pr.c=0;pr.b=0;pr.mode=nil end
    -- Serie 05.12. #2 (6x Schleifenschutz): nach Pendeln direkt Stufe c, ohne Ausweichen und Anlauf.
    local forced=state.vm_force_c_until and state.actions<state.vm_force_c_until
    if forced then pr.since=math.max(pr.since,3*N);pr.c=N;state.vm_commit=nil end
    -- Steht ein Gegner still (gleiches Feld ueber DODGE_VM_STILL Entscheidungen)?
    state.vm_still=state.vm_still or {}
    local vs=state.vm_still
    for _,e in ipairs(w.list) do
        if e.flags%128<64 and math.max(math.abs(e.x-x),math.abs(e.y-y))<=4 then
            local s=vs[e.slot]
            if s and s.x==e.x and s.y==e.y then s.n=s.n+1 else vs[e.slot]={x=e.x,y=e.y,n=0} end
        end
    end
    -- b) Begonnenen Anlauf durchziehen, solange die VM ihn noch fuer moeglich haelt.
    local cm=state.vm_commit
    if cm and (cm.battles~=state.battles or cm.floor~=state.floor) then
        cm=nil;state.vm_commit=nil
    end
    if cm then
        local tk=key(x,y)
        cm.visits[tk]=(cm.visits[tk] or 0)+1
        -- Anlauf dauert laenger als geplant oder Maxim tritt auf der Stelle/pendelt: Gegner verhaelt sich anders
        -- als vorhergesagt -> aufgeben und den Gegner eine Weile nicht mehr anlaufen.
        if cm.n>=(cm.limit or CFG.DODGE_VM_COMMIT_MAX) or cm.visits[tk]>=3 then
            record_event('vm_commit_lost',string.format('slot=%d;n=%d;why=%s',cm.slot,cm.n,cm.visits[tk]>=3 and 'pendeln' or 'zu_lang'))
            state.engage_ban=state.engage_ban or {}
            state.engage_ban[cm.slot]=state.actions+CFG.DODGE_VM_ENGAGE_BAN
            cm=nil;state.vm_commit=nil
        end
    end
    if cm and CFG.FIRST_STRIKE then
        local name=engage({cm.slot},'anlauf',cm.acc)
        if name then cm.n=cm.n+1;return name~=dir.name and name or nil,ENG end
        record_event('vm_commit_lost',string.format('slot=%d;n=%d;why=vm',cm.slot,cm.n))
        state.vm_commit=nil
    end
    -- Jagd: tiefere Suche nach einem Erstschlag-Anlauf auf das Jagdziel.
    if hunt_slot and not forced then
        local e=M.find(w,hunt_slot)
        if e and math.abs(e.x-x)+math.abs(e.y-y)<=CFG.DODGE_VM_HUNT_H+1 then
            local name,hb=engage({hunt_slot},'jagd')
            if name then commit(hb,accept);return name~=dir.name and name or nil,ENG end
        end
    end
    local better=best.name~=dir.name and planned.score-best.score>=CFG.DODGE_VM_MARGIN
    local planned_safe=planned.contact==0 and not planned.unsure
    if planned_safe and not better then return nil,true end
    if planned.contact==0 and not better then return nil,false end
    local unavoidable=planned.contact==1 and best.contact==1
    local s=planned.slot and vs[planned.slot]
    local still=planned.contact==1 and s~=nil and s.n>=CFG.DODGE_VM_STILL
    -- Gegen Sofort-Tod immune Art im Trupp (Todeswaffen wirkungslos) - Kloetze ausgenommen (Jagdziele).
    local function slot_immune(slot)
        if not enemy_patterns then return false end
        local actor=r(0x05FA+slot)
        if actor<0x50 or actor>=0x70 then return false end
        for j=0,5 do
            local id=r(0x1F756+10*(actor-0x50)+j)
            local sp=enemy_patterns.species[id]
            if sp and sp.death_immune and not (CFG.HUNT_CORE_IDS_SET or {})[id] then return true end
        end
        return false
    end
    -- 05.12. [Nutzer]: Versperrt der Gegner den einzigen Weg (z. B. Zyklop in der Tuer)? Ziel nicht mehr erreichbar,
    -- wenn sein Feld und die Kontaktfelder daneben gemieden werden.
    local function blocks_path(slot)
        local e=M.find(w,slot)
        if not e then return false end
        local avoid={}
        local cols={e.x}
        if M.probe_wide and M.probe_wide(e) then cols[2]=e.x+1 end
        for _,cx in ipairs(cols) do
            avoid[key(cx,e.y)]=true;avoid[key(cx+1,e.y)]=true;avoid[key(cx-1,e.y)]=true
            avoid[key(cx,e.y+1)]=true;avoid[key(cx,e.y-1)]=true
        end
        avoid[key(x,y)]=nil
        local tgx,tgy=goal.x or gx,goal.y or gy
        local gkey=key(tgx,tgy)
        local chest=goal.kind=='chest'
        local seen={[key(x,y)]=true}
        local q={{x,y}};local head=1
        while head<=#q and head<=4000 do
            local p=q[head];head=head+1
            local pk=key(p[1],p[2])
            if pk==gkey or chest and field[pk]==1 then return false end
            for _,d in ipairs(DIRS) do
                local nx,ny=p[1]+d.dx,p[2]+d.dy
                local nk=key(nx,ny)
                if not seen[nk] and not avoid[nk] and field[nk]~=nil
                    and (nk==gkey or not (nx==tx and ny==ty)) and field_open(p[1],p[2],nx,ny,false) then
                    seen[nk]=true;q[#q+1]={nx,ny}
                end
            end
        end
        return true
    end
    local blocking=planned.contact==1 and planned.slot~=nil and not forced and blocks_path(planned.slot)
    local esc=unavoidable or blocking
    local function blockers()
        local slots={}
        if planned.slot then slots[1]=planned.slot end
        if blocking then return slots end
        for _,e in ipairs(w.list) do
            if e.flags%128<64 and e.slot~=planned.slot and math.max(math.abs(e.x-x),math.abs(e.y-y))<=3
                and not slot_immune(e.slot) then slots[#slots+1]=e.slot end
        end
        return slots
    end
    -- a) Ausweichen ohne Kampf (bis N Aktionen ohne Fortschritt; Pendeln auf demselben Feld zaehlt als festgefahren).
    -- Ein stillstehender Gegner allein ist kein Grund zum Kampf (Serie 3: 87x Stufe b wegen "steht_still").
    if not esc and not forced and pr.since<N then
        state.dodge_at=state.dodge_at or {}
        state.dodge_sig=state.dodge_sig or {}
        local tk=key(x,y)
        local sig={}
        for _,e in ipairs(w.list) do if e.flags%128<64 then sig[#sig+1]=e.slot..':'..e.x..':'..e.y..':'..e.f end end
        sig=table.concat(sig,',')
        local stuck=state.dodge_sig[tk]==sig or (state.dodge_at[tk] or 0)>=P('PER_TILE')
        if not stuck then
            pr.since=pr.since+1
            state.dodge_at[tk]=(state.dodge_at[tk] or 0)+1
            state.dodge_sig[tk]=sig
            set_mode('a','ausweichen')
            return choose(best.name,planned.contact==1 and 'kontakt' or 'besser',best)
        end
        pr.since=math.max(pr.since+1,N)
    end
    -- Nur eine bessere Lage, kein Kampf voraus: nicht weiter eskalieren.
    if planned.contact==0 then return nil,planned_safe end
    pr.since=pr.since+1
    -- a2) Umweg: Kante zum Gegner kurz sperren, damit die Wegsuche aussen herum fuehrt.
    if not esc and not forced and pr.since<N+CFG.DODGE_VM_DETOUR and best.contact==0 then
        state.soft_blocked[edgekey(x,y,dir)]=state.framecount+CFG.SOFT_BLOCK_FRAMES
        set_mode('a2','umweg')
        return choose(best.name,'umweg',best)
    end
    -- a3) Geduld: der Gegner versperrt den Weg nicht -> sicher warten (sonst sicher ausweichen), bis er weiterzieht.
    if not esc and not forced and pr.since<CFG.DODGE_VM_PATIENCE*N and best.contact==0 then
        set_mode('a3','geduld')
        local wt=by and by.wait
        if wt and wt.contact==0 and not wt.unsure then return choose('wait','geduld',wt) end
        return choose(best.name,'geduld',best)
    end
    -- b) Von hinten angreifen (Erstschlag 7F; nach N Versuchen, wenn eingekesselt oder bei stillstehendem Gegner auch 3F).
    pr.b=pr.b or 0
    if CFG.FIRST_STRIKE and not forced and pr.b<2*N then
        pr.b=pr.b+1
        set_mode('b',blocking and 'versperrt' or unavoidable and 'unvermeidbar' or 'geduld_aus')
        local slots=blockers()
        if #slots>0 then
            local acc={['7F']=true}
            local name,hb=engage(slots,'im_weg',acc)
            if not name and (pr.b>=N or unavoidable or still) then
                acc={['7F']=true,['3F']=true}
                name,hb=engage(slots,'im_weg',acc)
            end
            if name then commit(hb,acc);return name~=dir.name and name or nil,ENG end
        end
        -- Noch kein Anlauf moeglich, Ausweichen geht aber: ausweichen und neu versuchen (nicht bei stillstehendem
        -- Gegner, der den Weg versperrt - Zyklop in der Tuer: dann gleich Stufe c).
        if not unavoidable and not (blocking and still) and pr.b<N and best.contact==0 then
            fsx.vm_safety=(fsx.vm_safety or 0)+1
            return choose(best.name,'sicherheit',best)
        end
    end
    -- c) Kaempfen: guenstigste Kontaktklasse waehlen (hoechstens N Umweg-/Warteschritte), sonst hineinlaufen.
    if forced and planned.contact==1 and (state.vm_forced_waits or 0)<CFG.DODGE_VM_FORCED_WAITS then
        local wt=by and by.wait
        if wt and wt.contact==0 and not wt.unsure then
            state.vm_forced_waits=(state.vm_forced_waits or 0)+1
            set_mode('cw','warten_nach_schleife')
            return choose('wait','schleife_warten',wt)
        end
    end
    set_mode('c',unavoidable and 'unvermeidbar' or 'aufgeben')
    fsx.vm_stuck=(fsx.vm_stuck or 0)+1
    state.vm_last.why='kampf'
    if better and pr.c<N then
        pr.c=pr.c+1
        return choose(best.name,'kampf_klasse',best,ENG)
    end
    return nil,ENG
end
local function dodge_decide(x,y,dir,goal,gx,gy)
    local mm=state.motion
    local deep=deep_mode() and CFG.DEEP_DODGE or {}
    local function P(k) if deep[k]~=nil then return deep[k] end return CFG['DODGE_'..k] end
    local vm_on=CFG.DODGE_VM and evm~=nil
    if not CFG.DODGE or (not mm and not vm_on) or TESTRAUM or (state.dodges or 0)>=(vm_on and CFG.DODGE_VM_LIMIT or P('LIMIT')) then return nil end
    if state.dodge_pause_until and state.actions<state.dodge_pause_until then return nil end
    local tx,ty=stairs()
    if x+dir.dx==tx and y+dir.dy==ty then return nil end -- Treppe beendet die Etage
    if vm_on then
        local alt,safe=dodge_vm(x,y,dir,goal,gx,gy,P)
        if alt~='fallback' then return alt,safe end
        if not mm then return nil end
    end
    local enemies,near={},false
    local ph=state.phase
    -- Nur Gegner, die in DODGE_H Zuegen heran koennen: sonst <= DODGE_H+2, Zwei-Schritt-Muster <= DODGE_RANGE.
    local FAST={[0x0C]=true,[0x14]=true,[0x15]=true,[0x1D]=true,[0x27]=true,[0x1B]=true}
    for i=8,39 do
        if r(0x0622+i)==0x00 then
            local ex,ey=r(0x06BA+i),r(0x06E2+i)
            local c=math.max(math.abs(ex-x),math.abs(ey-y))
            local reach=FAST[r(0x070A+i)] and P('RANGE') or math.min(P('RANGE'),P('H')+2)
            if in_map_region(ex,ey) and c<=reach then
                enemies[#enemies+1]={slot=i,x=ex,y=ey,face=r(0x0692+i),pattern=r(0x070A+i),timer=r(0x1E3C6+i),
                    wide=math.floor(r(0x1E216+i)/2)%2==1,
                    active=(ph and ph.seen and ph.seen[i] and (ph.since[i] or 99)<=3) or false,
                    want=goal.kind=='hunt' and goal.slot==i}
                if c<=P('TRIGGER') then near=true end
            end
        end
    end
    if not near then return nil end
    local field=goal_field(goal.x or gx,goal.y or gy)
    local opts={x=x,y=y,face=r(0x0692),enemies=enemies,H=P('H'),
        can=function(ax,ay,bx,by) return not (bx==tx and by==ty) and field_open(ax,ay,bx,by,false) end,
        epass=function(ax,ay,bx,by) return field_open(ax,ay,bx,by,false) end,
        dist=function(ax,ay) return field[key(ax,ay)] end,
        want=function(e) return e.want end,
        cost=P('COST'),bad_w=P('BAD_W'),want_cost=P('WANT_COST'),
        progress_w=P('PROGRESS_W'),wait_cost=P('WAIT_COST')}
    local ok,best,by=pcall(mm.plan,opts)
    if not ok then
        if not state.dodge_error then state.dodge_error=true;record_event('dodge_error',tostring(best):sub(1,120)) end
        return nil
    end
    local planned=by and by[dir.name]
    if not best or not planned then return nil end
    local slots={}
    for _,e in ipairs(enemies) do slots[#slots+1]=string.format('%d:%02X',e.slot,e.pattern) end
    if best.name~=dir.name and planned.contact>=P('MIN_RISK') and planned.score-best.score>=P('MARGIN') then
        state.dodge_at=state.dodge_at or {}
        state.dodge_sig=state.dodge_sig or {}
        local tk=key(x,y)
        -- 02.12. [DE Session 180637]: Rueckzug vor fast reglosem Gegner (0F) pendelte, der Schleifenschutz
        -- hielt an. Gleiche Gegnerlage wie beim letzten Ausweichen hier -> Ausweichen bringt nichts, weitergehen.
        local sig={}
        for _,e in ipairs(enemies) do sig[#sig+1]=e.slot..':'..e.x..':'..e.y..':'..e.face end
        sig=table.concat(sig,',')
        if state.dodge_sig[tk]==sig then return nil end
        if (state.dodge_at[tk] or 0)>=P('PER_TILE') then return nil end
        -- Fortschritt: Bestabstand zum Ziel je Ziel; ohne Verbesserung nur DODGE_NO_PROGRESS Ausweichschritte.
        local gk=(goal.kind or '?')..':'..tostring(goal.x or gx)..','..tostring(goal.y or gy)
        local dnow=field[key(x,y)] or math.huge
        local pr=state.dodge_progress
        if not pr or pr.goal~=gk then pr={goal=gk,best=dnow,since=0};state.dodge_progress=pr end
        if dnow<pr.best then pr.best=dnow;pr.since=0 end
        if pr.since>=P('NO_PROGRESS') then return nil end
        pr.since=pr.since+1
        state.dodge_at[tk]=(state.dodge_at[tk] or 0)+1
        state.dodge_sig[tk]=sig
        state.dodges=(state.dodges or 0)+1
        record_event('dodge',string.format('goal=%s;from=%s;to=%s;risk=%.2f>%.2f;score=%.2f>%.2f;enemies=%s',
            goal.kind,dir.name,best.name,planned.contact,best.contact,planned.score,best.score,table.concat(slots,',')))
        return best.name
    end
    -- Hohe Gefahr ohne bessere Wahl: protokollieren (Auswertung), je Etage begrenzt.
    if planned.contact>=0.30 and (state.dodge_keep or 0)<20 then
        state.dodge_keep=(state.dodge_keep or 0)+1
        record_event('dodge_keep',string.format('goal=%s;dir=%s;risk=%.2f;score=%.2f;enemies=%s',
            goal.kind,dir.name,planned.contact,planned.score,table.concat(slots,',')))
    end
    return nil
end
local cleaned=false
local function cleanup(reason)
    if cleaned then return end
    cleaned=true
    pcall(joypad.set,{},1)
    pcall(prof_report,'end')
    pcall(finalize,reason)
    if recorder.handle then
        pcall(function() recorder.handle:flush();recorder.handle:close() end)
        recorder.handle=nil;recorder.enabled=false
    end
    pcall(monitor.finish,state.final and ('Etage '..tostring(state.final.floor or '?')..' - '..state.final.reason) or reason)
end
if EPISODE then EPISODE.cleanup=cleanup
elseif event and event.onexit then event.onexit(function() cleanup('Lua gestoppt') end,'Lufia Bot+Monitor Abschluss') end
local function run()
-- 26.11.: Zufall je Lauf neu (Treppenpause); os.clock unterscheidet Starts in derselben Sekunde.
pcall(function() math.randomseed(os.time()+math.floor((os.clock() or 0)*1000)) end)
log('Ahnenhoehlen-Bot v1.7.9 + Live-Monitor gestartet. Heilung: '..tostring(CFG.AUTO_HEAL)..'; Truhen: '..tostring(CFG.AUTO_LOOT)..'; Optimal: '..tostring(CFG.AUTO_EQUIP))
log('12.11.: Ringe/Steine '..tostring(CFG.AUTO_EQUIP and CFG.AUTO_ACCESSORIES)..'; MP-Items '..tostring(CFG.AUTO_HEAL and CFG.AUTO_FIELD_SPELLS and CFG.AUTO_MP_ITEMS)..'; Miracle nach Regain.')
log('Heilzauber-Test 11.11.: Feldzauber '..tostring(CFG.AUTO_HEAL and CFG.AUTO_FIELD_SPELLS)..'; Strong vor Items, Rally vor Valor; Kampfpausen mit fruehem Marker-Ende.')
log('Kampfmodus: '..CFG.COMBAT_MODE..' | kontrollierter 10-Oberrand: '..tostring(CFG.TRY_TOP_EDGE_10)..' | risikogewichtete Wege')
log('Nur dieses Skript mit Frame-/Controller-Steuerung starten; Monitor wird automatisch geladen.')
log('Navigation: Schleifenschutz aktiv; Erholungsroute maximal 8 Schritte, jeder Schritt erneut geprueft.')
log('Versorgung: Regain-Wiederbelebung, Kraftwasser, Hi-/Ex-Potion; neue Itempfade im Emulator pruefen.')
local old_sig=signature()
local x0,y0=pos()
local gx0,gy0=stairs()
local function ready()
    local px,py=pos()
    local tx,ty=stairs()
    local ox,oy=spawn()
    return valid(px,py) and valid(tx,ty) and not (tx==0 and ty==0)
        and valid(ox,oy) and not (ox==0 and oy==0)
        and not battle()
end
if not ready() then
    log('Treppenkoordinaten noch nicht gueltig (z.B. 0,0). Warte auf geladene Etage ...')
    for i=1,CFG.INIT_WAIT_FRAMES do
        frame({})
        if ready() then break end
    end
end
assert(ready(), 'Keine voll geladene Ahnenhoehlen-Etage erkannt: bitte im Dungeon starten.')
old_sig=signature()
-- 06.12. [Nutzer, Start F2 Etage 99: "Kartenraster ungueltig", 3759/8064 bekannte Bytes]: der Bossraum auf Etage 99
-- ist keine normale Hoehlenkarte - die Kachelpruefung passt dort nicht. Fuer den Endkampf genuegt: kein Kampf, Feld-
-- steuerung frei, Position BOSS_SETTLE_FRAMES Bilder lang unveraendert.
local boss_floor=CFG.BOSS_LOGIC and IPF.boss_room()
local function boss_field_ready(reason)
    local stable,lx,ly=0,nil,nil
    for _=1,CFG.INIT_WAIT_FRAMES do
        frame({})
        if battle() then return false end
        local x,y=pos()
        if not field_input_blocked() and x==lx and y==ly then stable=stable+1 else stable=0 end
        lx,ly=x,y
        if stable>=30 then return true end
    end
    log('STOP: Feld nach '..CFG.INIT_WAIT_FRAMES..' Bildern nicht bereit ('..reason..')')
    return false
end
if boss_floor then
    log('Etage '..r(0x1E696)..': Bossraum - Kartenpruefung entfaellt, warte nur auf freie Feldsteuerung.')
    assert(boss_field_ready('Skriptstart Bossraum'),'Endkampf gestoppt: Feldsteuerung im Bossraum nicht bereit.')
else
    assert(await_map_ready('Skriptstart',CFG.INIT_WAIT_FRAMES),
        'Kartenraster beim Skriptstart ungueltig oder noch nicht bereit.')
end
scan_doors()
scan_bounds()
if CFG.TARGET_FLOOR_IS_ABSOLUTE then
    local raw_floor=r(0x1E696)
    local start_floor=CFG.START_DUNGEON_FLOOR or (raw_floor>=2 and raw_floor<=100 and raw_floor-1 or nil)
    if start_floor then
        state.start_dungeon_floor=start_floor;state.target_dungeon_floor=CFG.TARGET_FLOOR
        CFG.TARGET_FLOOR=math.max(1,state.target_dungeon_floor-start_floor+1)
        log(string.format('Dungeon-Ziel %d; Startetage %d; Stopp bei beobachteter Etage %d (Header-Zuordnung pruefen).',
            state.target_dungeon_floor,start_floor,CFG.TARGET_FLOOR))
    else
        log('Absolute Startetage unklar; Ziel wird ab Skriptstart gezaehlt. START_DUNGEON_FLOOR kann die Zuordnung vorgeben.')
    end
end
state.floor_raw_seen=r(0x1E696);state.floor_counted_frame=state.framecount
record_start()
record_floor('script_start')
pcall(checklist_report) -- 02.12.: Tiefenmodus auch ab Speicherstand mit kompletter Ausruestung sofort
-- 02.12. Einstellungen dieses Laufs (Vergleich der Messreihen in etagen_statistik).
record_event('settings',string.format('label=%s;%s',(USER_SETTINGS.label:gsub('[;,=]',' ')),table.concat(USER_SETTINGS.applied,';')))
local monitor_ok,monitor_error=pcall(monitor.tick,true)
if not monitor_ok then
    monitor_failed=true
    log('MONITOR deaktiviert: '..tostring(monitor_error))
    pcall(monitor.finish,'Diagnosefehler: '..tostring(monitor_error))
end
x0,y0=pos();gx0,gy0=stairs()
state.spawned_on_stairs=(x0==gx0 and y0==gy0)
local last_open_mask=r(0x1E733)
log(string.format('Start (%d,%d), Treppe (%d,%d); RAM-Treppe wird bei jedem Schritt neu gelesen.',x0,y0,gx0,gy0))

local function boss_save(raw)
    -- Etage fertig laden lassen (Ueberblendung/Dialog), hoechstens BOSS_SAVE_WAIT Bilder.
    for _=1,300 do if not field_input_blocked() or battle() then break end;frame({}) end
    idle(30)
    local path=CFG.BOSS_SAVE_PREFIX..raw..'_'..os.date('%Y%m%d_%H%M%S')..'.State'
    local ok=pcall(savestate.save,path)
    local check=ok and io.open(path,'rb')
    if check then check:close() end
    state.boss_saved[raw]=true
    record_event('boss_save',string.format('etage=%d;ok=%d;datei=%s',raw,check and 1 or 0,path:match('[^\\]+$') or path))
    log((check and 'Endkampf-Speicherstand angelegt: ' or 'Endkampf-Speicherstand FEHLGESCHLAGEN: ')..path)
end
state.boss_saved={}
-- 06.12. [Nutzer]: Endkampf-Uebung ab dem Speicherstand Etage 99 (Serie mit 1 Lauf).
-- 1. Fluchheiler auf getragene Todeswaffen (healing: ab Etage 99 freigegeben), 2. Optimal + Boss-Waffe/-Stein
-- (accessory_plan -> lufia_boss.plan_member), 3. Reste ans Kapselmonster, 4. BOSS_WALK_STEPS Felder hoch,
-- 5. Dialog mit A nach festen Wartezeiten (vor jedem A pruefen, ob der Kampf schon laeuft), 6. Kampf mit
-- Schadenszaehler, 7. Laufende mit Zusammenfassung.
local function boss_word(a) return r(a)+256*r(a+1) end
local function boss_meter_start()
    if not boss_module then return end
    -- Zorn-Abzug -> passende IP der getragenen Teile (Kosten); nur schadende Klassen zaehlen als Schadensquelle.
    local function damaging(id,cost)
        local items=item_records()
        local p=0x0BAD+id*0xBE
        local known=false
        for j=0,5 do
            local it=items and items[boss_word(p+0x66+2*j)%0x200]
            local info=it and it.ip and it.ip~=0 and item_data_module.IP[it.ip]
            if info and info.cost==cost then
                known=true
                if boss_module.damaging_class(info.class) then return true end
            end
        end
        if known then return false end
        return nil
    end
    local meter=boss_module.new_meter({rounds=3,damaging=damaging})
    state.boss_meter=meter
    state.boss_meter_tick=function()
        if not battle() or not state.battle_control then return end
        local enemies={}
        for i=0,5 do
            local p=boss_word(0x0A6E+2*i)
            if p>=0x0BAD and p<=0x1C00 and r(p+0x50)==boss_module.SPECIES then
                enemies[#enemies+1]={slot=i,hp=boss_word(p+0x11),max_hp=boss_word(p+0x25)}
            end
        end
        if #enemies==0 then return end
        local party={}
        for i=0,math.min(r(0x0A7A),4)-1 do
            local id=r(0x0A7B+i);local p=boss_word(0x0A80+2*i)
            if id<=6 and p==0x0BAD+id*0xBE then party[id]={ip=r(p+0xBC),mp=boss_word(p+0x13)} end
        end
        for _,hit in ipairs(meter.tick(state.framecount,state.battle_control.round(),enemies,party)) do
            state.boss_report(hit)
        end
    end
    state.boss_report=function(hit)
        do
            local who=hit.id and (boss_module.NAMES[hit.id] or tostring(hit.id)) or '?'
            record_event('boss_damage',string.format('runde=%d;wer=%s;art=%s;kosten=%d;schaden=%d;kp=%d',
                hit.round,who,hit.kind,hit.cost,hit.dmg,hit.hp))
            log(string.format('ENDKAMPF Runde %d: %s (%s) %d Schaden -> Meister %d KP',hit.round,who,hit.kind,hit.dmg,hit.hp))
        end
    end
end
local function boss_tap(n)
    for _=1,3 do frame({A=true}) end
    idle(n or 6)
end
local function boss_run()
    state.boss_mode=true
    state.last='ENDKAMPF: Vorbereitung'
    record_event('boss_start','etage='..r(0x1E696))
    log('ENDKAMPF: Vorbereitung auf Etage '..r(0x1E696)..' (Fluchheiler, Ausruestung, Kapselmonster).')
    if field_input_blocked() and await_field_control('Endkampf-Start')~='ready' then
        error('Endkampf gestoppt: Feldsteuerung nicht bereit.')
    end
    pcall(item_records)
    -- 1. Fluchheiler
    if state.curse_controller then
        for _=1,4 do
            local outcome,detail=state.curse_controller.run()
            record_event('boss_prep','fluchheiler='..tostring(outcome)..';'..tostring(detail))
            if outcome~='uncursed' then break end
            assert(boss_field_ready('Nach Fluchheiler'),'Endkampf gestoppt: Karte nach Fluchheiler nicht bereit.')
        end
    end
    -- 2. Optimal + Boss-Waffe/-Stein
    if CFG.AUTO_EQUIP and equipment then
        equipment.pending=true;equipment.accessories_disabled=false
        local outcome,detail=equipment.run(state.floor)
        record_event('boss_prep','ausruestung='..tostring(outcome)..';'..tostring(detail))
        if outcome=='fault' then error('Endkampf gestoppt: Ausruestung '..tostring(detail)) end
        if outcome=='optimized' then
            assert(boss_field_ready('Nach Ausruestung'),'Endkampf gestoppt: Karte nach Ausruestung nicht bereit.')
        end
    end
    do
        local parts={}
        for i=0,math.min(r(0x0A7A),4)-1 do
            local id=r(0x0A7B+i);local p=boss_word(0x0A80+2*i)
            parts[#parts+1]=string.format('%s:waffe=%03X,stein=%03X,ang=%d,zorn=%d',boss_module and boss_module.NAMES[id] or id,
                boss_word(p+0x66)%0x200,boss_word(p+0x66+10)%0x200,boss_word(p+0x29),r(p+0xBC))
        end
        record_event('boss_equipment',table.concat(parts,'|'))
        log('ENDKAMPF Ausruestung: '..table.concat(parts,' | '))
    end
    -- 3. Reste ans Kapselmonster (Futterplan aus: alles mit Wirkung sofort)
    if state.capsule_feed and not state.capsule_feed.disabled then
        local cf=state.capsule_feed
        cf.settings.plan=false;cf.settings.max_feeds=60
        for _=1,8 do
            cf.checked_battles=nil
            local outcome,detail=cf.run()
            record_event('boss_prep','kapsel='..tostring(outcome)..';'..tostring(detail))
            if outcome=='fed' or outcome=='peeked' or outcome=='fault' then
                assert(boss_field_ready('Nach Kapselmenue'),'Endkampf gestoppt: Karte nach Kapselmenue nicht bereit.')
            end
            if outcome~='fed' then break end
        end
    end
    -- 4. Hoch laufen, bis der Dialog beginnt (oder BOSS_WALK_STEPS Felder)
    state.last='ENDKAMPF: Laufen'
    local _,y0=pos()
    local steps,frames=0,0
    local limit=CFG.BOSS_WALK_STEPS*40+120
    local last_y=y0
    while steps<CFG.BOSS_WALK_STEPS and frames<limit do
        if battle() or field_input_blocked() then break end
        frame({Up=true});frames=frames+1
        local _,y=pos()
        if y~=last_y then
            if y<last_y then steps=steps+1 end
            last_y=y
        end
    end
    idle(2)
    record_event('boss_walk',string.format('schritte=%d;bilder=%d;y=%d>%d;dialog=%d',steps,frames,y0,last_y,field_input_blocked() and 1 or 0))
    log(string.format('ENDKAMPF: %d Felder hoch gelaufen (y %d -> %d).',steps,y0,last_y))
    if steps<CFG.BOSS_WALK_STEPS and not field_input_blocked() and not battle() then
        error(string.format('Endkampf gestoppt: nur %d von %d Feldern gelaufen, kein Dialog.',steps,CFG.BOSS_WALK_STEPS))
    end
    -- 5. Dialog
    state.last='ENDKAMPF: Dialog'
    local presses=0
    for _,wait in ipairs(CFG.BOSS_DIALOG) do
        for _=1,wait do if battle() then break end;frame({}) end
        if battle() then break end
        boss_tap();presses=presses+1
    end
    for _=1,CFG.BOSS_DIALOG_EXTRA do
        for _=1,60 do if battle() then break end;frame({}) end
        if battle() then break end
        boss_tap();presses=presses+1
    end
    for _=1,600 do if battle() then break end;frame({}) end
    record_event('boss_dialog','a='..presses..';kampf='..(battle() and 1 or 0))
    if not battle() then error('Endkampf gestoppt: Kampf hat nach dem Dialog nicht begonnen ('..presses..'x A).') end
    -- 6. Kampf
    log('ENDKAMPF: Kampf beginnt ('..presses..'x A im Dialog).')
    boss_meter_start()
    remember_encounter();resolve_battle()
    state.boss_meter_tick=nil
    if state.boss_meter and state.boss_report then
        for _,hit in ipairs(state.boss_meter.flush()) do state.boss_report(hit) end
    end
    -- 7. Zusammenfassung
    local m=state.boss_meter
    local text='keine Zaehlung'
    if m then
        local sum=m.summary()
        record_event('boss_summary',sum)
        log('ENDKAMPF Zusammenfassung: '..sum)
        local after=m.after_rounds()
        text=string.format('%s, %d Schaden, nach 3 Runden %s KP',m.killed and 'Sieg (Meister besiegt)' or m.fled and 'nicht geschafft, Boss geflohen' or 'Ende',
            m.total,tostring(after or '?'))
    end
    state.boss_done=true
    pcall(monitor.mark,'Endkampf beendet')
    error('Endkampf beendet: '..text)
end
while state.actions < CFG.MAX_ACTIONS
    and (state.floor<CFG.TARGET_FLOOR or CFG.LOOT_TARGET_FLOOR and state.floor==CFG.TARGET_FLOOR) do
    if state.manual_pause then frame({}) end -- re-observe after manual takeover
    -- 07.12. Bossraum (Karte F1, Etage 99) statt RAM 99 [Lauf 091723: RAM 99 schon auf der normalen Etage 98, Lauf
    -- endete dort vor der Treppe]. Beim Start im Bossraum wartet der Skriptstart; nach der Treppe von Etage 98 hier
    -- auf freie Feldsteuerung warten, Speicherstand 99 anlegen und direkt kaempfen [Nutzer: als waere der Lauf
    -- weitergegangen].
    if IPF.boss_room() and not battle() then
        if not boss_floor then
            assert(boss_field_ready('Ankunft im Bossraum'),'Endkampf gestoppt: Feldsteuerung im Bossraum nicht bereit.')
            if CFG.BOSS_SAVE and state.floor>=2 and not state.boss_saved[99] then boss_save(99) end
        end
        if not CFG.BOSS_LOGIC then
            if state.floor==1 then error('Bosslogik fehlt noch - Start auf Etage 99 beendet die Serie.') end
            pcall(monitor.mark,'Endetage erreicht')
            error('Endetage erreicht - Speicherstand fuer den Endkampf angelegt, naechster Lauf.')
        end
        boss_run()
    end
    if CFG.BOSS_SAVE and state.floor>=2 and not battle() and not IPF.boss_room() then
        local fl=IPF.floor()
        if fl>=CFG.BOSS_SAVE_FROM and fl<CFG.BOSS_SAVE_FLOOR and not state.boss_saved[fl] then boss_save(fl) end
    end
    if battle() then remember_encounter();resolve_battle() end
    if field_input_blocked() then
        local resumed=await_field_control('Dialog/Menue/Laden')
        if resumed=='battle' then remember_encounter();resolve_battle()
        elseif resumed~='ready' then
            record_event('stop_field_wait',resumed)
            error('Feldsteuerung nicht wieder bereit. Dialog/Menue manuell schliessen und neu starten.')
        end
    end
    ensure_not_dead('Wegsuche')
    if r(0x1E733)~=last_open_mask then
        record_event('chest_context_changed',last_open_mask..'>'..r(0x1E733))
        clear_soft_blocks()
        last_open_mask=r(0x1E733)
    end
    local x,y=pos();local gx,gy=stairs()
    -- 03.12. [Nutzer, Lauf 105010 Etage 8: >4600 Schritte im Kreis vor der Treppe; Lauf 231739 Etage 7]:
    -- Fortschritts-Waechter. Fortschritt = neues Feld dieser Etage, Kampf, Truhe, Etagenwechsel. Ohne
    -- Fortschritt: nach STUCK_WATCH_LOOSEN Entscheidungen Ausweichen/Gegnermeidung fuer die Etage aus und
    -- Kantensperren weg; nach STUCK_WATCH_STOP Lauf als festgelaufen beenden (naechste Episode).
    if CFG.STUCK_WATCH and valid(x,y) then
        local mark=state.floor..':'..state.battles..':'..r(0x1E733)
        local sw=state.stuck_watch
        if not sw or sw.mark~=mark then sw={mark=mark,seen={},n=0,stage=0};state.stuck_watch=sw end
        local k=key(x,y)
        if not sw.seen[k] then sw.seen[k]=true;sw.n=0 else sw.n=sw.n+1 end
        if sw.stage==0 and sw.n>=CFG.STUCK_WATCH_LOOSEN then
            sw.stage=1
            record_event('stuck_watch','stage=loosen;n='..sw.n)
            log('WAECHTER: kein Fortschritt - Ausweichen und Gegnermeidung fuer diese Etage aus.')
            state.dodge_pause_until=math.huge
            state.deadly_guard=CFG.DEADLY_GUARD_LIMIT;state.multi_guard=CFG.MULTI_GUARD_LIMIT
            if state.hunt then state.hunt.off=true end
            clear_soft_blocks()
        elseif sw.stage==1 and sw.n>=CFG.STUCK_WATCH_STOP then
            record_event('stuck_watch','stage=stop;n='..sw.n)
            pcall(monitor.mark,'Waechter: festgelaufen')
            error('Festgelaufen: ohne Fortschritt (Waechter); Bot angehalten.')
        end
    end
    if not valid(x,y) or not valid(gx,gy) then
        state.last='Uebergang: warte'
        idle(30)
    else
        -- 17.11.: 7F:E696 wird laut US-Decomp (Lufia2CaveBuildFloor) erst NACH dem fertigen Etagenaufbau
        -- erhoeht [Hypothese, DE ungeprueft] -> zweites Wechselsignal, falls Treppe/Start gleich bleiben
        -- (Lauf 175056). Kurz nach einer gezaehlten Etage nur nachziehen, nie doppelt zaehlen.
        local raw_changed=r(0x1E696)~=state.floor_raw_seen
        if raw_changed and signature()==old_sig and state.framecount-(state.floor_counted_frame or -10000)<600 then
            state.floor_raw_seen=r(0x1E696);raw_changed=false
        end
        if raw_changed and signature()==old_sig then
            record_event('floor_counter_change',string.format('raw=%s>%d;sig=%s',tostring(state.floor_raw_seen),r(0x1E696),old_sig))
        end
        if signature()~=old_sig or raw_changed then
            log('Header-Ziel geaendert: '..old_sig..' -> '..signature())
            old_sig=signature();state.blocked={};state.edgefails={};state.danger_edges={};state.safety_mode=2;state.attack_repeat={};state.failures=0;state.last_move_from=nil;state.last_plan_safety=nil
            -- 19.11. Kampf waehrend des Kartenwartens [DE, Session 190433 Ep. 3, Etage 8: Kontakt direkt
            -- nach Ankunft, Wartezeit lief ohne Eingabe ab -> Stopp mitten im Kampf]: erst kaempfen.
            local map_ok=await_map_ready('Headerwechsel',CFG.INIT_WAIT_FRAMES)
            for _=1,3 do
                if map_ok or not battle() then break end
                record_event('battle_during_map_wait','floor='..(state.floor+1))
                remember_encounter();resolve_battle()
                ensure_not_dead('Kampf beim Etagenwechsel')
                map_ok=await_map_ready('Headerwechsel nach Kampf',CFG.INIT_WAIT_FRAMES)
            end
            assert(map_ok,'Kartenraster bei Headerwechsel nicht bereit.')
            report_left_chests()
            prof_report('floor')
            state.floor=state.floor+1
            state.floor_raw_seen=r(0x1E696);state.floor_counted_frame=state.framecount
            clear_soft_blocks();state.no_path_recoveries=0;state.no_path_settles=0;state.no_path_sidesteps=0
            state.stair_retries=0;state.last_move_attempt=nil;state.swings=0;state.deadly_guard=0;state.deadly_slot_blocks={};state.multi_guard=0;state.multi_slot_blocks={};state.dodges=0;state.dodge_at={};state.dodge_sig={};state.dodge_progress=nil;state.dodge_pause_until=nil;state.vm_commit=nil;state.vm_still=nil;state.engage_ban=nil;state.vm_force_c_until=nil;state.vm_forced_waits=0;state.vm_dodge_at=nil;state.vm_guard_skips=0;state.dodge_keep=0;state.flees_floor=0
            scan_doors()
            scan_bounds()
            record_floor('header_change')
            x,y=pos();gx,gy=stairs()
            state.spawned_on_stairs=(x==gx and y==gy)
            if state.floor>=CFG.TARGET_FLOOR and not CFG.LOOT_TARGET_FLOOR then break end
        end
        -- 28.11. [Nutzer]: Menue kostet Zeit; direkt nach einer Flucht neben einem Gegner beginnt beim
        -- Zurueckkehren auf die Karte derselbe Kampf erneut -> dort nicht im Feld heilen.
        -- 28.11. [DE-Lauf 204429]: das galt auch fuers Kapselmenue (Ninja-Trupp lief hinterher, Kapselmenue
        -- -> Kampf mit 35 % KP). Jetzt allgemein: kein Feldmenue (Heilen/Kapsel), solange ein aktiver
        -- Feldgegner hoechstens 1 Feld entfernt steht.
        local heal_blocked=false
        do
            for i=8,39 do
                if r(0x0622+i)==0x00 and md(x,y,r(0x06BA+i),r(0x06E2+i))<=1 then heal_blocked=true;break end
            end
            if heal_blocked and not state.heal_block_logged then
                state.heal_block_logged=true
                record_event('heal_blocked','reason=enemy_adjacent;x='..x..';y='..y)
                log('Gegner direkt daneben: kein Heil-/Kapselmenue.')
            elseif not heal_blocked then state.heal_block_logged=nil end
        end
        if CFG.AUTO_HEAL and not heal_blocked then
            do
                local df=state.start_dungeon_floor and state.start_dungeon_floor+state.floor-1
                local top=CFG.FULL_HEAL_FROM_FLOOR~=nil and (CFG.FULL_HEAL_FROM_FLOOR<=1 or df~=nil and df>=CFG.FULL_HEAL_FROM_FLOOR)
                    or CFG.CLEAR_UNTIL_FLOOR and df~=nil and df<=CFG.CLEAR_UNTIL_FLOOR or false
                local below=0.95
                for _,step in ipairs(CFG.SPELL_TOPOFF_BELOW or {}) do
                    if df~=nil and df<=step.upto then below=step.below;break end
                end
                for _,t in ipairs(state.full_heal_tables or {}) do t.top_off=top;t.top_off_below=below end
                if below~=state.topoff_below_logged then
                    state.topoff_below_logged=below
                    record_event('spell_topoff_below',string.format('below=%.2f;floor=%s',below,tostring(df)))
                end
                if top~=state.full_heal_logged then
                    state.full_heal_logged=top
                    record_event('full_heal_mode',string.format('on=%d;floor=%s',top and 1 or 0,tostring(df)))
                    log('Vollheilung nach Kaempfen: '..tostring(top)..' (Etage '..tostring(df)..')')
                end
            end
            -- Erreichbares, unbenutztes Heilfeld: KP-Traenke und Heilzauber zurueckstellen,
            -- und MP-Items (dienen nur dem Heilzauber) solange niemand kritisch ist. Wiederbelebung bleibt.
            local defer_to_tile=false
            do
                local hx,hy=heal_tile()
                if hx and heal_tile_needed() then
                    local _,_,low=party_hp()
                    if low>=CFG.HEAL_CRITICAL_THRESHOLD then
                        local hpath=route(x,y,hx,hy)
                        defer_to_tile=hpath~=nil and #hpath<=CFG.HEAL_TILE_MAX_STEPS and (heal_tile_risk_ok(hpath,x,y))
                    end
                end
            end
            for _,controller in ipairs(recovery_controllers) do
                local deferred=defer_to_tile and (controller==state.spell_controller
                    or controller.settings and (controller.settings.mode=='hp' or controller.settings.mode=='mp'))
                if deferred then goto next_recovery end
                local previous_recovery=state.healing
                state.healing=controller
                local outcome,detail=timed('versorgung',controller.run)
                if outcome=='skipped' then state.healing=previous_recovery
                elseif outcome=='fault' and controller.settings and (controller.settings.mode=='stat' or controller.settings.mode=='curse')
                    and await_map_ready('Nach Stat-Item-Fehler',CFG.INIT_WAIT_FRAMES) then
                    -- Stat-Items sind nicht ueberlebenswichtig: Controller bleibt aus, Lauf geht weiter.
                    log('Stat-Item deaktiviert: '..tostring(detail))
                    state.healing=previous_recovery
                    x,y=pos();gx,gy=stairs()
                elseif outcome=='fault' and tostring(detail):find('battle_interrupted',1,true) then
                    -- 26.11. [DE, Lauf 200224 Etage 39]: Kampf mitten im Heilmenue -> vorher Laufende.
                    -- Das Spiel schliesst das Menue selbst; Kampf fuehren, Controller wieder freigeben.
                    controller.disabled=false
                    record_event('recovery_battle_interrupted',tostring(controller.name))
                    log('Versorgung durch Kampf unterbrochen: Kampf wird gefuehrt, danach weiter.')
                    state.healing=previous_recovery
                    assert(map_ready_or_fight('Nach Kampf im Menue',CFG.INIT_WAIT_FRAMES),'Karte nach Kampf im Menue nicht bereit.')
                    goto next_decision
                -- 29.11. [DE, Lauf 155310 Etage 46]: auch "Hauptmenue fehlt" mit Cursor 00/Raster 0x0 (Menue ging
                -- nach X gar nicht auf, Heilzauber-Weg) ist derselbe Fall -> erneut versuchen statt Stopp.
                elseif outcome=='fault' and (tostring(detail):find('not_ready',1,true)
                        or tostring(detail):find('_main_missing cursor=00 grid=0x0',1,true))
                    and (state.recovery_not_ready or 0)<CFG.RECOVERY_NOT_READY_RETRIES then
                    -- 29.11.: Menue ging nicht auf (z. B. Ergebnistext noch offen): Controller freigeben,
                    -- auf die Karte warten und im naechsten Durchlauf erneut versuchen.
                    state.recovery_not_ready=(state.recovery_not_ready or 0)+1
                    controller.disabled=false
                    record_event('recovery_not_ready',string.format('try=%d;%s',state.recovery_not_ready,tostring(detail)))
                    log('Versorgung: Menue nicht bereit, warte und versuche erneut ('..state.recovery_not_ready..').')
                    state.healing=previous_recovery
                    for _=1,60 do frame({}) end
                    assert(map_ready_or_fight('Nach Menue nicht bereit',CFG.INIT_WAIT_FRAMES),'Karte nach Menuefehler nicht bereit.')
                    goto next_decision
                elseif outcome=='fault' then
                    error('Versorgung kontrolliert gestoppt: '..tostring(detail)..'. Details im Recorder/Monitor.')
                elseif outcome=='healed' or outcome=='revived' or outcome=='restored' or outcome=='boosted' or outcome=='cured' or outcome=='uncursed' then
                    state.recovery_not_ready=0
                    -- 26.11.: nach geloestem Fluch Optimal erneut, damit ggf. Besseres angelegt wird.
                    if outcome=='uncursed' and state.equipment then state.equipment.pending=true end
                    clear_soft_blocks()
                    assert(map_ready_or_fight('Nach Versorgung',CFG.INIT_WAIT_FRAMES),'Karte nach Versorgungsmenue nicht bereit.')
                    x,y=pos();gx,gy=stairs()
                    -- Refilled MP: let the spell controller heal before any potion is spent.
                    if outcome=='restored' then goto next_decision end
                end
                ::next_recovery::
            end
        end
        if state.capsule_feed and not heal_blocked then
            -- 25.11.: nach jedem Kampf (und einmal zu Beginn) kurz ins Kapselmenue: Wunsch lesen, ggf. fuettern.
            local outcome,detail=timed('kapsel',state.capsule_feed.run)
            if outcome=='fed' or outcome=='peeked' or outcome=='fault' then
                if outcome=='fault' then log('Kapsel-Fuettern fuer diesen Lauf aus: '..tostring(detail)) end
                clear_soft_blocks()
                assert(map_ready_or_fight('Nach Kapselmenue',CFG.INIT_WAIT_FRAMES),'Karte nach Kapselmenue nicht bereit.')
                x,y=pos();gx,gy=stairs()
            end
        end
        if formation and not heal_blocked then
            local outcome,detail=timed('formation',formation.run)
            if outcome=='interrupted' then goto next_decision
            elseif outcome=='done' or outcome=='fault' then
                if outcome=='fault' then log('Formation fuer diesen Lauf aus: '..tostring(detail)) end
                clear_soft_blocks()
                assert(map_ready_or_fight('Nach Formation',CFG.INIT_WAIT_FRAMES),'Karte nach Formationsmenue nicht bereit.')
                x,y=pos();gx,gy=stairs()
            end
        end
        if CFG.AUTO_EQUIP then
            local outcome,detail=timed('ausruestung',equipment.run,state.floor)
            if outcome=='fault' then
                error('Optimal kontrolliert gestoppt: '..tostring(detail)..'. Details im Monitor.')
            elseif outcome=='interrupted' then
                goto next_decision
            elseif outcome=='optimized' then
                clear_soft_blocks()
                assert(map_ready_or_fight('Nach Optimal',CFG.INIT_WAIT_FRAMES),'Karte nach Ausruestung nicht bereit.')
                x,y=pos();gx,gy=stairs()
            end
        end
        -- Bereits beobachtete blockierte 10-Kanten bleiben dauerhaft blockiert.
        local path,reason=route(x,y,gx,gy)
        if not path and next(state.soft_blocked) and state.no_path_recoveries<CFG.NO_PATH_RECOVERY_LIMIT then
            state.no_path_recoveries=state.no_path_recoveries+1
            record_event('wait_temporary_blocks','attempt='..state.no_path_recoveries)
            log('Kein Pfad wegen temporaerer Blockaden: Controller frei, begrenzt warten.')
            idle(CFG.SOFT_BLOCK_FRAMES)
            if field_input_blocked() then
                local resumed=await_field_control('Interaktion nach Bewegungssperre')
                if resumed~='ready' then error('Interaktion nicht beendet; kontrollierter Stopp.') end
            end
            assert(map_ready_or_fight('Neue Wegpruefung',CFG.INIT_WAIT_FRAMES),'Karte nach Unterbrechung nicht bereit.')
            clear_soft_blocks()
            x,y=pos();gx,gy=stairs()
            path,reason=route(x,y,gx,gy)
        end
        if not path then
            -- 29.11.: einmal je Etage die live gelesene Karte sichern (offline nachstellbar).
            if state.nopath_dump_floor~=state.floor then
                state.nopath_dump_floor=state.floor
                record_dump('nopath_field_grid',0x4000,8192)
                record_dump('nopath_cave_header',0x1E6A0,256)
                record_dump('nopath_actors',0x05F0,512)
            end
            -- 29.11. Rueckfall ohne gemerkte Sperren/Gegnerabstand (begrenzt je Etage).
            if (state.plain_floor~=state.floor) then state.plain_floor=state.floor;state.plain_steps=0 end
            if state.plain_steps<(CFG.NO_PATH_PLAIN_STEPS or 40) then
                local pp=route(x,y,gx,gy,{plain=true})
                if pp and #pp>0 then
                    state.plain_steps=state.plain_steps+1
                    record_event('no_path_plain_route',string.format('steps=%d;from=%d:%d;use=%d',#pp,x,y,state.plain_steps))
                    log('Kein Pfad mit gemerkten Sperren; Weg nur nach Karte ('..#pp..' Schritte).')
                    path,reason=pp,nil
                end
            end
        end
        if not path then
            local occupied=next(state.soft_blocked)~=nil
            -- 15.11. (a) Belegte Bodenkante (Gegner/Figur im Weg): Gegner ziehen nur, wenn Maxim
            -- geht [DE beobachtet, Lauf 115901]. Daher ein Schritt zur Seite und zurueck statt Warten.
            -- Ein Kontakt dabei ist ein normaler Kampf (Kampfmodus attack).
            if occupied and CFG.SWING_WAIT and not state.swing_off and (state.swings or 0)<CFG.SWING_LIMIT then
                local moved,visible=false,false
                for _=1,CFG.SWING_TRIES do
                    state.swings=(state.swings or 0)+1;state.actions=state.actions+1
                    local m,v=swing_once()
                    visible=visible or v
                    if v then state.swing_probe=(state.swing_probe or 0)+1 end
                    if m then moved=true;state.swing_moved=(state.swing_moved or 0)+1;break end
                    if battle() then break end
                end
                record_event('no_path_swing',string.format('moved=%d;visible=%d;swings=%d;probe=%d/%d',
                    moved and 1 or 0,visible and 1 or 0,state.swings,state.swing_moved or 0,state.swing_probe or 0))
                if battle() then remember_encounter();resolve_battle();goto next_decision end
                if (state.swing_probe or 0)>=CFG.SWING_PROBE and (state.swing_moved or 0)==0 then
                    state.swing_off=true
                    record_event('swing_disabled','probe='..state.swing_probe)
                    log('Schwingen bewegt hier keine Gegner: abgeschaltet, weiter mit Ausweichschritten.')
                end
                if moved then
                    log('Kein Pfad, Kante belegt: Schwung ins Leere, Gegner hat sich bewegt.')
                    clear_soft_blocks();state.no_path_recoveries=0
                    goto next_decision
                end
            end
            if occupied and state.no_path_sidesteps<CFG.NO_PATH_SIDESTEP_LIMIT then
                state.no_path_sidesteps=state.no_path_sidesteps+1
                local n=state.no_path_sidesteps
                local chosen,result,back_result
                for k=0,3 do
                    local dir=DIRS[(n+k)%4+1]
                    local nx,ny=x+dir.dx,y+dir.dy
                    if not (nx==gx and ny==gy) and recovery_step_allowed(x,y,dir,{kind='sidestep',x=-1,y=-1}) then
                        chosen=dir;break
                    end
                end
                if chosen then
                    result=do_move(chosen,gx,gy)
                    state.actions=state.actions+1
                    if result=='moved' then
                        local back
                        for _,d in ipairs(DIRS) do if d.dx==-chosen.dx and d.dy==-chosen.dy then back=d end end
                        local sx,sy=pos()
                        if back and recovery_step_allowed(sx,sy,back,{kind='sidestep',x=x,y=y}) then
                            back_result=do_move(back,gx,gy)
                            state.actions=state.actions+1
                        end
                    end
                end
                record_event('no_path_sidestep',string.format('attempt=%d;dir=%s;result=%s;back=%s',
                    n,chosen and chosen.name or 'none',tostring(result),tostring(back_result)))
                log(string.format('Kein Pfad, Kante belegt: Ausweichschritt %d (%s -> %s/%s).',
                    n,chosen and chosen.name or 'keiner',tostring(result),tostring(back_result)))
                if result~='battle' and back_result~='battle' then clear_soft_blocks() end
                state.no_path_recoveries=0
                goto next_decision
            end
            -- (b) Ohne Belegung (Laeufe 151011/175056: direkt nach dem Treppen-Ladebildschirm):
            -- Etagenkopf kann noch alt oder die Karte unfertig sein. Begrenzt nachladen.
            if state.no_path_settles<CFG.NO_PATH_SETTLE_LIMIT then
                state.no_path_settles=state.no_path_settles+1
                record_event('no_path_settle',string.format('attempt=%d;sig=%s;occupied=%s',
                    state.no_path_settles,old_sig,tostring(occupied)))
                log('Kein Pfad: Etagenkopf/Karte neu einlesen (Versuch '..state.no_path_settles..').')
                for _=1,CFG.NO_PATH_SETTLE_FRAMES do
                    frame({})
                    if battle() or signature()~=old_sig or r(0x1E696)~=state.floor_raw_seen then break end
                end
                -- Neue Signatur: der Etagenwechsel-Zweig oben uebernimmt im naechsten Durchlauf.
                if not battle() and signature()==old_sig and r(0x1E696)==state.floor_raw_seen then
                    if await_map_ready('Kein Pfad',CFG.INIT_WAIT_FRAMES) then scan_doors();scan_bounds() end
                    clear_soft_blocks()
                end
                goto next_decision
            end
            log('STOP: '..reason..string.format(' | pos=(%d,%d) stair=(%d,%d)',x,y,gx,gy))
            if next(state.danger_edges) then log('ENGSTELLE: Kampf oder bewusstes Weglocken erforderlich; wiederholte Kampfkante bleibt gesperrt.') end
            record_event('stop_no_path',reason)
            error('Pfad nicht gefunden; keine zufaelligen Bewegungen ausgefuehrt.')
        end
        -- Verstecktes Heilfeld: angekommen -> Wirkung protokollieren, sonst bei Bedarf ansteuern.
        local heal_choice
        do
            local hx,hy,key=heal_tile()
            if hx and x==hx and y==hy then
                idle(CFG.HEAL_TILE_SETTLE_FRAMES or 30)
                local hp,mx=party_hp()
                state.heal_tiles_used[key]=true
                local before=state.heal_tile_hp_before
                local details=string.format('x=%d;y=%d;hp=%d>%d/%d;requests=%02X',hx,hy,before or -1,hp,mx,r(0x05B7))
                record_event(not before and 'heal_tile_passed' or hp>before and 'heal_tile_used' or 'heal_tile_no_effect',details)
                log('HEILFELD '..details)
                state.heal_tile_hp_before=nil
                goto next_decision
            elseif hx then
                local need=heal_tile_needed()
                if need then
                    local hpath=route(x,y,hx,hy)
                    local risk_ok,risk_why=true,nil
                    if hpath and #hpath>0 then risk_ok,risk_why=heal_tile_risk_ok(hpath,x,y) end
                    if not risk_ok and state.heal_tile_skip_logged~=key..':'..tostring(risk_why) then
                        state.heal_tile_skip_logged=key..':'..tostring(risk_why)
                        record_event('heal_tile_skipped',string.format('x=%d;y=%d;why=%s;floor=%d',hx,hy,tostring(risk_why),r(0x1E696)))
                    end
                    if risk_ok and hpath and #hpath>0 and #hpath<=CFG.HEAL_TILE_MAX_STEPS then
                        heal_choice={x=hx,y=hy,key=key,reason=need}
                        path=hpath
                        state.heal_tile_hp_before=(party_hp())
                        if state.heal_tile_announced~=key then
                            state.heal_tile_announced=key
                            local details=string.format('x=%d;y=%d;steps=%d;reason=%s;tile=%02X',hx,hy,#hpath,need,tile(hx,hy))
                            record_event('heal_tile_target',details);log('HEILFELD Ziel '..details)
                        end
                    end
                end
            end
        end
        local loot_choice,loot_handled,hunt_choice
        local scarce=false
        -- 24.11. [Nutzer]: Start auf der Treppe -> der Treppenweg ist leer (#path==0) und Truhen/Jagd
        -- wurden nie geprueft; der Bot ging sofort wieder hinunter (Laeufe 202202/210046, Etage 6:
        -- 0 Schritte, 0 Truhen). Jetzt auch dann planen; verlaesst er die Treppe, endet der Sonderfall.
        if state.spawned_on_stairs and (x~=gx or y~=gy) then state.spawned_on_stairs=false end
        local explore=#path>0 or state.spawned_on_stairs
        if CFG.LOW_RESOURCE_RUSH and explore then
            scarce=low_resources(timed('lesen',monitor_module.core.decode,r))
            if scarce~=(state.scarce or false) then
                state.scarce=scarce
                local hp,mx,low=party_hp()
                record_event('low_resources',string.format('on=%d;hp=%d/%d;low=%.2f',scarce and 1 or 0,hp,mx,low))
                log(scarce and 'KNAPP: keine Heilmittel, Gruppe angeschlagen -> keine normale Jagd, nur Truhen ohne Gegner im Weg und Kloetze.'
                    or 'Ressourcen wieder ausreichend: Truhen/Jagd erlaubt.')
            end
        end
        if CFG.AUTO_LOOT and explore and not heal_choice then
            local o=timed('lesen',monitor_module.core.decode,r)
            o.loot_floor=CFG.START_DUNGEON_FLOOR and CFG.START_DUNGEON_FLOOR+state.floor-1
                or (o.floor_raw>1 and o.floor_raw-1 or state.floor)
            local enemies=timed('gegnerkarte',enemy_map)
            local analysis=timed('truhen_wege',monitor_module.core.analyze_routes,o,loot_edge,enemies,{enemy_cost=12,near_cost=1})
            if analysis and not nav_state().plan then timed('weg_messung',pcall,nav_plan,o,analysis) end
            local ranks
            loot_choice,ranks=timed('truhen_wahl',loot_module.choose,o,analysis,state.loot,loot_values)
            state.loot.ranks=ranks
            -- 02.12. Schatzraum einmal je Etage protokollieren (Rechteck, Truhen, davon gemieden).
            do
                local rooms=state.loot.treasure_rooms
                local fk=old_sig..':'..state.floor
                if rooms and #rooms>0 and state.treasure_logged~=fk then
                    state.treasure_logged=fk
                    local parts,skipped={},0
                    for _,b in ipairs(rooms) do parts[#parts+1]=string.format('%d-%d/%d-%d:%d',b.x1,b.x2,b.y1,b.y2,b.n) end
                    for _,w in pairs(state.loot.why or {}) do if w=='treasure_room' then skipped=skipped+1 end end
                    local sx1,sy1=stairs()
                    record_event('treasure_room',string.format('rooms=%s;skipped=%d;stairs_inside=%d',table.concat(parts,','),
                        skipped,in_boxes(rooms,sx1,sy1) and 1 or 0))
                    log('SCHATZRAUM erkannt ('..table.concat(parts,',')..'): nur Unverzichtbares holen, sonst meiden.')
                end
            end
            if TESTRAUM then loot_choice=nil end
            state.loot.last_chests=o.chests;state.loot.last_floor=state.floor
            phase_update()
            hunt_choice=timed('jagd',choose_hunt,o,analysis,loot_choice,x,y,o.loot_floor,old_sig..':'..state.floor,
                monitor_module.core.field_encounters)
            if hunt_choice and CFG.HUNT_STALK and not hunt_choice.adjacent then
                local sl=hunt_choice.slot
                if state.stalk_slot~=sl then
                    state.stalk_slot=sl;state.stalk_n=0;state.stalk_tries=0;state.stalk_f0=emu.framecount();state.stalk_prev=nil
                end
                local since=state.phase and state.phase.seen[sl] and state.phase.since[sl]
                if since==0 and state.stalk_prev~=0 then state.stalk_tries=(state.stalk_tries or 0)+1 end
                state.stalk_prev=since
                local over=(state.stalk_tries or 0)>CFG.HUNT_STALK_MAX_TRIES
                    or emu.framecount()-(state.stalk_f0 or emu.framecount())>CFG.HUNT_STALK_MAX_FRAMES
                if over and not state.stalk_gave_up then
                    state.stalk_gave_up=sl
                    record_event('stalk_giveup',string.format('slot=%d;tries=%d;frames=%d',sl,state.stalk_tries or 0,
                        emu.framecount()-(state.stalk_f0 or 0)))
                end
                local mode,sp
                state.stalk_predict=nil
                if not over then mode,sp=stalk_plan(analysis,x,y,sl) end
                if mode and mode~='go' then state.stalk_n=(state.stalk_n or 0)+1 end
                if mode then
                    hunt_choice.stalk=mode
                    if sp then
                        hunt_choice.path=sp
                        if mode=='go' then
                            local cx,cy=x,y
                            for _,st in ipairs(sp) do cx,cy=cx+st.dx,cy+st.dy end
                            hunt_choice.tx,hunt_choice.ty=cx,cy;hunt_choice.behind=true
                        end
                    end
                    if state.stalk_logged~=mode..':'..hunt_choice.slot then
                        state.stalk_logged=mode..':'..hunt_choice.slot
                        record_event('stalk',string.format('mode=%s;slot=%d;since=%s;steps=%d;wait=%s',mode,hunt_choice.slot,
                            tostring(state.phase and state.phase.seen[hunt_choice.slot] and state.phase.since[hunt_choice.slot]),sp and #sp or 0,
                            tostring(state.stalk_wait))..';vorhersage='..tostring(state.stalk_predict))
                    end
                end
            end
            -- 19.11. Knapp-Regel nur fuer das Riskante [Nutzer: Kloetze ungefaehrlich, viel EXP;
            -- Truhen sind ohne Heilmittel die einzige Nachschubquelle]. Lauf 142606 Etage 11-13:
            -- die alte Fassung sperrte alle Truhen und zwei Kloetze.
            if scarce and not TESTRAUM then
                if hunt_choice and not hunt_choice.core then hunt_choice=nil end
                local rt=loot_choice and loot_choice.route
                if rt and (rt.enemies_on or rt.on or 0)>0 then loot_choice=nil end
            end
            if hunt_choice then
                loot_choice=nil
                if state.hunt.announced~=hunt_choice.slot then
                    state.hunt.announced=hunt_choice.slot
                    local details=string.format('slot=%d;x=%d;y=%d;steps=%d;behind=%s;facing=%d;core=%s;ids=%s;adjacent=%d;on_way=%s',
                        hunt_choice.slot,hunt_choice.x,hunt_choice.y,#hunt_choice.path,
                        tostring(hunt_choice.behind),r(0x0692+hunt_choice.slot),
                        tostring(hunt_choice.core),tostring(hunt_choice.ids),hunt_choice.adjacent and 1 or 0,
                        tostring(hunt_choice.extra))
                    record_event('hunt_target',details);log('JAGD '..details)
                    local nv=nav_state();nv.hunt_switch=nv.hunt_switch+1
                end
                path=hunt_choice.path
            end
            if loot_choice then
                local c=loot_choice.chest
                local old_selected=state.loot.selected
                state.loot.selected=c.index
                if old_selected~=c.index then
                    local details=string.format('index=%d;%s;value=%.1f;detour=%d;score=%.1f',
                        c.index,c.name,loot_choice.value,loot_choice.route.detour,loot_choice.score)
                    local pk=state.loot.pickup
                    if pk and pk.index==c.index then
                        details=details..string.format(';pickup_via=%d;extra=%d',pk.via,pk.extra)
                    end
                    if (state.loot.early_bonus or 0)>0 then
                        details=details..string.format(';early_bonus=%d',state.loot.early_bonus)
                    end
                    record_event('loot_target',details);log('TRUHE '..details)
                    local nv=nav_state();nv.loot_switch=nv.loot_switch+1
                end
                if #loot_choice.route.path>0 then
                    path=loot_choice.route.path
                    monitor.set_plan({action='Truhe '..c.index..': '..path[1].name,steps=#path,
                        score=loot_choice.score,safety=2,unknown=false,x=x,y=y,signature=o.signature})
                else
                    loot_handled=true;state.actions=state.actions+1
                    record_event('chest_attempt','index='..c.index..';raw='..c.raw)
                    local outcome,detail=timed('truhe_oeffnen',loot_module.open,{read8=r,frame=frame,
                        observe=function() return monitor_module.core.decode(r) end,
                        epoch=function() return state.input_epoch end},c)
                    state.loot.target=nil;state.loot.selected=nil
                    state.loot.failed[c.index]=true -- one bounded interaction per chest per floor
                    if outcome=='opened' then
                        nav_state().opened[c.index]=true
                        equipment.note_loot(c,detail.received)
                        if c.blue and detail.received and c.kind~='spell' then
                            state.blue_items=state.blue_items or {};state.blue_items[c.id]=true
                        end
                        local points=0
                        if detail.received and not state.loot.credited[c.index] then
                            points=loot_choice.value;state.loot.credited[c.index]=true
                            state.loot.points=state.loot.points+points
                        end
                        local details=string.format('index=%d;%s;received=%s;points=%.1f;mask=%d;blue=%d',
                            c.index,c.name,tostring(detail.received),points,detail.mask or o.open_mask,c.blue and 1 or 0)
                        record_event('chest_opened',details);log('TRUHE offen: '..details)
                        clear_soft_blocks()
                        assert(map_ready_or_fight('Nach Truhe',CFG.INIT_WAIT_FRAMES),'Karte nach Truhe nicht bereit.')
                    elseif outcome=='battle' then remember_encounter();resolve_battle()
                    elseif outcome=='paused' or outcome=='skipped' then record_event('chest_interrupted',outcome..':'..tostring(detail))
                    elseif outcome=='opening_not_observed' then
                        record_event('chest_skipped',outcome);log('TRUHE nicht bestaetigt; weiter zur Treppe.')
                    else
                        record_event('chest_fault',outcome);pcall(monitor.mark,'Truhe Fehler')
                        error('Truheninteraktion kontrolliert gestoppt: '..outcome)
                    end
                end
            else
                -- 20.11. Ziel fallen gelassen: Grund protokollieren (Lauf 191152 Etage 17).
                local prev=state.loot.selected
                if prev then
                    local why=state.loot.why and state.loot.why[prev] or (hunt_choice and 'hunt') or (scarce and 'scarce') or 'unknown'
                    local hp,mx=party_hp()
                    local details=string.format('index=%d;why=%s;hp=%d/%d',prev,why,hp,mx)
                    record_event('loot_dropped',details);log('TRUHE verworfen: '..details)
                end
                state.loot.selected=nil
            end
        end
        if not loot_handled and not loot_choice and not heal_choice and not hunt_choice and state.floor>=CFG.TARGET_FLOOR and CFG.LOOT_TARGET_FLOOR then
            state.goal_complete=true
            record_event('target_floor_collected','observed_floor='..state.floor)
            break
        end
        if loot_handled then
            idle(1) -- fresh field/party/chest observation before another plan
        elseif #path==0 then
            local outcome
            if state.spawned_on_stairs then outcome=retrigger_stair(old_sig,x,y)
            else
                outcome=await_floor(old_sig,x,y,CFG.STAIR_INITIAL_WAIT_FRAMES)
                if outcome=='unknown' then outcome=retrigger_stair(old_sig,x,y) end
            end
            if outcome=='battle' then remember_encounter();resolve_battle()
            elseif outcome=='floor' then
                local ns=signature()
                log('Neue Etage erkannt: '..ns)
                record_event('floor_change',ns)
                report_left_chests()
                prof_report('floor')
                state.floor=state.floor+1
                state.floor_raw_seen=r(0x1E696);state.floor_counted_frame=state.framecount
                clear_soft_blocks();state.no_path_recoveries=0;state.no_path_settles=0;state.no_path_sidesteps=0
                state.stair_retries=0;state.last_move_attempt=nil;state.swings=0;state.deadly_guard=0;state.deadly_slot_blocks={};state.multi_guard=0;state.multi_slot_blocks={};state.dodges=0;state.dodge_at={};state.dodge_sig={};state.dodge_progress=nil;state.dodge_pause_until=nil;state.vm_commit=nil;state.vm_still=nil;state.engage_ban=nil;state.vm_force_c_until=nil;state.vm_forced_waits=0;state.vm_dodge_at=nil;state.vm_guard_skips=0;state.dodge_keep=0;state.flees_floor=0
                old_sig=ns
                state.blocked={};state.edgefails={};state.danger_edges={};state.safety_mode=2;state.attack_repeat={};state.failures=0;state.last_move_from=nil;state.last_plan_safety=nil
                scan_doors()
                scan_bounds()
                record_floor('stairs')
                local px,py=pos();local tx,ty=stairs()
                state.spawned_on_stairs=(px==tx and py==ty)
            elseif outcome=='replan' or outcome=='paused' then
                state.last_move_attempt=nil
                state.last='Treppenwarten unterbrochen; Zustand neu pruefen'
                idle(1)
            else
                -- Auf dem Trigger oder im Ladebildschirm. Nicht blind weiterlaufen.
                error('Auf Treppe, aber kein abgeschlossener Wechsel in Wartefrist.')
            end
        else
            -- 29.11. Testraum: kein Gegner erreichbar -> auf der Stelle schlagen (Gegner ziehen); nie zur
            -- Treppe. Steht einer daneben oder dauert es zu lange: Stand neu laden.
            if TESTRAUM and not hunt_choice then
                state.tr_idle=(state.tr_idle or 0)+1
                local adj=false
                for i=8,39 do
                    if r(0x0622+i)==0x00 and md(x,y,r(0x06BA+i),r(0x06E2+i))<=1 then adj=true end
                end
                if adj or state.tr_idle>(TESTRAUM.idle_limit or 25) then
                    record_event('testraum_no_target','idle='..state.tr_idle..';adjacent='..(adj and 1 or 0))
                    TESTRAUM.reload('kein_ziel')
                    testraum_reset()
                else
                    swing_once()
                end
                goto next_decision
            end
            if hunt_choice and hunt_choice.stalk=='swing' and not heal_choice and not loot_choice then
                swing_once()
                if battle() then resolve_battle();ensure_not_dead('Kampfende');state.failures=0 end
                goto next_decision
            end
            -- 29.11. [DE Testraum 232133]: Abstandhalten ist gewolltes Hin und Her; der Schleifenschutz pausierte
            -- dann die Jagd. Lauer-Schritte (Abstand/Wartefeld) daher direkt, ein Schritt je Entscheidung.
            if hunt_choice and hunt_choice.stalk=='move' and hunt_choice.path and hunt_choice.path[1]
                and not heal_choice and not loot_choice then
                local sd=hunt_choice.path[1]
                local res=do_move(sd,gx,gy)
                state.actions=state.actions+1
                if res=='moved' or res=='battle' then state.act_n=(state.act_n or 0)+1 end
                -- 30.11. [DE Testraum F3]: Gegnerzuege stehen erst einige Bilder nach unserem Schritt im RAM;
                -- zu frueh gelesen verrutschte die Phase um eine Aktion. Wie nach dem Schlag kurz warten.
                if res=='moved' and not battle() then idle(CFG.GRASS_WAIT_FRAMES) end
                record_event('move',sd.name)
                if res=='battle' or battle() then resolve_battle();ensure_not_dead('Kampfende');state.failures=0 end
                goto next_decision
            end
            local goal=heal_choice and {kind='heal',x=heal_choice.x,y=heal_choice.y,key=heal_choice.key}
                or loot_choice and {kind='chest',index=loot_choice.chest.index,
                x=loot_choice.chest.x,y=loot_choice.chest.y,raw=loot_choice.chest.raw}
                or hunt_choice and {kind='hunt',slot=hunt_choice.slot,x=hunt_choice.x,y=hunt_choice.y,
                behind=hunt_choice.behind,core=hunt_choice.core,clear=hunt_choice.clear,
                tx=hunt_choice.tx,ty=hunt_choice.ty}
                or {kind='stairs',x=gx,y=gy,unknown20=state.last_plan_unknown,safety=state.safety_mode}
            local context=old_sig..':'..state.floor..':'..r(0x1E696)..':'..r(0x1E733)
                ..':'..state.battles..':'..state.input_epoch
            local pr_vm=state.dodge_progress
            local vm_busy=CFG.DODGE_VM and evm~=nil and pr_vm~=nil and (pr_vm.since or 0)>0
                and (pr_vm.b or 0)<2*CFG.DODGE_VM_NO_PROGRESS
                and (pr_vm.since or 0)<(CFG.DODGE_VM_PATIENCE+3)*CFG.DODGE_VM_NO_PROGRESS
                and state.vm_dodge_at~=nil and state.actions-state.vm_dodge_at<=CFG.DODGE_VM_GUARD_GAP
                and not (state.vm_force_c_until and state.actions<state.vm_force_c_until)
                and (state.vm_guard_skips or 0)<CFG.DODGE_VM_GUARD_SKIPS_MAX
            if vm_busy then state.navigation.reset(context);state.vm_guard_skips=(state.vm_guard_skips or 0)+1 end
            local guarded_goal,guarded_path,signal=timed('navigation',state.navigation.plan,x,y,context,goal,path,
                function(g)
                    if g.kind=='stairs' then return g.x==gx and g.y==gy end
                    if g.kind=='heal' then
                        local hx,hy,key=heal_tile()
                        return hx==g.x and hy==g.y and key==g.key and heal_tile_needed()~=nil
                    end
                    if g.kind=='hunt' then
                        return r(0x0622+g.slot)==0x00 and r(0x06BA+g.slot)==g.x and r(0x06E2+g.slot)==g.y
                    end
                    local ranked=state.loot.ranks[g.index]
                    return ranked and ranked.score>=(state.loot.min_score or loot_values.min_score) and not ranked.chest.open
                        and ranked.chest.raw==g.raw and ranked.chest.x==g.x and ranked.chest.y==g.y
                end,recovery_step_allowed)
            if signal then
                local details=string.format('kind=%s;period=%s;attempt=%d;steps=%s;goal=%s:%s',
                    signal.kind,tostring(signal.period),signal.recoveries,tostring(signal.steps),
                    goal.kind,tostring(goal.index or 'stairs'))
                record_event('navigation_'..signal.kind,details)
                if goal.kind=='hunt' and state.hunt then
                    -- 05.12. [Nutzer, Paraklotz auf 58 liegen gelassen]: nur kurz pausieren, dann weiterjagen
                    -- (nach HUNT_PAUSES_MAX Pausen fuer die Etage aus).
                    local h=state.hunt
                    h.pauses=(h.pauses or 0)+1
                    if h.pauses>=CFG.HUNT_PAUSES_MAX then h.off=true
                    else h.off_until=state.actions+CFG.HUNT_PAUSE_AFTER_LOOP end
                    record_event('hunt_paused',string.format('navigation_%s;n=%d;off=%d',signal.kind,h.pauses,h.off and 1 or 0))
                end
                if signal.kind=='exhausted' then
                    pcall(monitor.mark,'Navigation Schleife')
                    error('Bewegungsschleife trotz begrenzter Erholung; Bot kontrolliert angehalten.')
                elseif signal.kind=='recovery' then log('SCHLEIFENSCHUTZ '..details) end
                -- 02.12. Pendeln erkannt: Ausweichen nach Vorhersage eine Weile aussetzen.
                -- 05.12.: nicht bei aktiver VM - deren Stufen a/b/c loesen das Pendeln selbst (sonst liefe Maxim
                -- 30 Aktionen blind in Gegner).
                if not (CFG.DODGE_VM and evm~=nil) then
                    state.dodge_pause_until=state.actions+CFG.DODGE_PAUSE_AFTER_LOOP
                else
                    -- Serie 05.12. #2: Pendeln mit VM -> Anlauf vergessen, Gegner sperren, Stufe c erzwingen;
                    -- beim zweiten Versuch wie frueher Ausweichen ganz aussetzen (sicherer Ausweg vor dem Abbruch).
                    local cm=state.vm_commit
                    if cm then state.engage_ban=state.engage_ban or {};state.engage_ban[cm.slot]=state.actions+CFG.DODGE_VM_ENGAGE_BAN end
                    state.vm_commit=nil
                    state.vm_force_c_until=state.actions+CFG.DODGE_VM_FORCE_C
                    state.vm_forced_waits=0
                    if (signal.recoveries or 0)>=2 then state.dodge_pause_until=state.actions+CFG.DODGE_PAUSE_AFTER_LOOP end
                end
            end
            goal,path=guarded_goal,guarded_path
            if goal.kind=='chest' then
                loot_choice=state.loot.ranks[goal.index]
                state.loot.target=goal.index;state.loot.selected=goal.index
            else
                loot_choice=nil;state.loot.target=nil;state.loot.selected=nil
            end
            local target_label=goal.kind=='chest' and ('Truhe #'..goal.index)
                or goal.kind=='heal' and 'Heilfeld' or goal.kind=='hunt' and 'Gegner' or 'Treppe'
            monitor.set_plan({action=target_label..': '..path[1].name,steps=#path,
                score=loot_choice and loot_choice.score or #path,safety=goal.safety or 2,
                unknown=goal.unknown20 or false,x=x,y=y,signature=old_sig})
            local dir=path[1]
            if CFG.LOG_EVERY_ACTION then
                log(string.format('Pos=(%d,%d) Ziel=%s(%d,%d) Pfad=%d | %s -> %02X',
                  x,y,target_label,goal.x,goal.y,#path,dir.name,tile(x+dir.dx,y+dir.dy) or 0))
            end
            -- 02.12. [Nutzer]: Bewegungsmuster vorhersagen - ausweichen bzw. von hinten anlaufen (CFG.DODGE).
            local vm_safe=false   -- 05.12. VM: gewaehlter Schritt ohne vorhergesagten Kampf ('engage': Kontakt geplant)
            -- 05.12. [Nutzer]: Toedlich-/Zwei-Trupp-Wache sind bei aktiver VM Altlasten (CFG.VM_REPLACES_GUARDS).
            local vm_guards_off=CFG.VM_REPLACES_GUARDS and CFG.DODGE and CFG.DODGE_VM and evm~=nil and not TESTRAUM
            do
                -- 05.12. Gegner-VM nur beobachtend (CFG.EVM_LOG); Fehler duerfen den Lauf nie stoeren.
                if evm and CFG.EVM_LOG then local okv,errv=pcall(timed,'evm',evm_observe,x,y);if not okv then log('Gegner-VM: '..tostring(errv)) end end
                local alt
                alt,vm_safe=dodge_decide(x,y,dir,goal,gx,gy)
                if alt=='wait' then
                    state.actions=state.actions+1
                    swing_once()
                    if battle() then
                        record_event('dodge_contact','wait')
                        resolve_battle();ensure_not_dead('Kampfende');state.failures=0
                    end
                    goto next_decision
                elseif alt and DIR_BY_NAME[alt] then
                    dir=DIR_BY_NAME[alt]
                    if CFG.LOG_EVERY_ACTION then log('AUSWEICHEN nach Vorhersage: '..alt) end
                end
            end
            -- 22.11. Toedlicher Trupp neben dem naechsten Feld: nicht hineinlaufen (ausser bei Jagd,
            -- die gefaehrliche Trupps ohnehin auslaesst).
            if CFG.DEADLY_GUARD and goal.kind~='hunt' and state.enemy_danger and not vm_safe and not vm_guards_off
                and (state.deadly_guard or 0)<CFG.DEADLY_GUARD_LIMIT then
                local nx,ny=x+dir.dx,y+dir.dy
                local hit,hloss,hx,hy
                for i=8,39 do
                    if r(0x0622+i)==0x00 then
                        local ex,ey=r(0x06BA+i),r(0x06E2+i)
                        if in_map_region(ex,ey) and md(nx,ny,ex,ey)<=1 then
                            local loss,_,deadly=state.enemy_danger(i)
                            state.deadly_slot_blocks=state.deadly_slot_blocks or {}
                            local nblk=state.deadly_slot_blocks[i] or 0
                            if deadly and nblk>=CFG.DEADLY_GUARD_PER_GROUP then
                                if nblk==CFG.DEADLY_GUARD_PER_GROUP then
                                    state.deadly_slot_blocks[i]=nblk+1
                                    record_event('deadly_accept',string.format('slot=%d;loss=%.2f;blocks=%d',i,loss or -1,nblk))
                                    log('TOEDLICHER TRUPP (Slot '..i..') versperrt den Weg: kein Ausweichen mehr, weitergehen/kaempfen.')
                                end
                            elseif deadly then hit,hloss,hx,hy=i,loss,ex,ey
                                state.deadly_slot_blocks[i]=nblk+1;break end
                        end
                    end
                end
                if hit then
                    state.deadly_guard=(state.deadly_guard or 0)+1;state.actions=state.actions+1
                    state.soft_blocked[edgekey(x,y,dir)]=state.framecount+CFG.SOFT_BLOCK_FRAMES
                    local swung=false
                    -- 26.11.: nicht schwingen, wenn der Trupp direkt neben Maxim steht - der Schwung traf ihn
                    -- sonst und loeste genau den Kampf aus (Laeufe 093619/182202).
                    if CFG.SWING_WAIT and not state.swing_off and md(x,y,hx,hy)>1 then swung=(swing_once()) end
                    record_event('deadly_avoid',string.format('slot=%d;loss=%.2f;goal=%s;dir=%s;n=%d;swing_moved=%d',
                        hit,hloss or -1,goal.kind,dir.name,state.deadly_guard,swung and 1 or 0))
                    if state.deadly_guard==1 or state.deadly_guard==CFG.DEADLY_GUARD_LIMIT then
                        log('TOEDLICHER TRUPP neben dem Weg (Slot '..hit..'): ausweichen statt angreifen ('
                            ..state.deadly_guard..'/'..CFG.DEADLY_GUARD_LIMIT..').')
                    end
                    if battle() then
                        record_event('deadly_contact','slot='..hit)
                        resolve_battle();ensure_not_dead('Kampfende');state.failures=0
                    end
                    goto next_decision
                end
            end
            -- 02.12. [Nutzer]: nie zwei Trupps auf einmal (CFG.MULTI_GUARD). Nicht beim Schritt auf die Treppe.
            if CFG.MULTI_GUARD and (state.multi_guard or 0)<CFG.MULTI_GUARD_LIMIT and not vm_safe and not vm_guards_off then
                local nx,ny=x+dir.dx,y+dir.dy
                local tx,ty=stairs()
                local a,b=nil,nil
                if not (nx==tx and ny==ty) then a,b=two_groups_at(nx,ny,CFG.MULTI_GUARD_RANGE) end
                state.multi_slot_blocks=state.multi_slot_blocks or {}
                if a and (state.multi_slot_blocks[a.slot] or 0)<CFG.MULTI_GUARD_PER_GROUP then
                    state.multi_guard=(state.multi_guard or 0)+1;state.actions=state.actions+1
                    state.multi_slot_blocks[a.slot]=(state.multi_slot_blocks[a.slot] or 0)+1
                    state.soft_blocked[edgekey(x,y,dir)]=state.framecount+CFG.SOFT_BLOCK_FRAMES
                    -- Schwingen laesst die Trupps ziehen - nur, wenn keiner direkt neben Maxim steht.
                    local swung=false
                    if CFG.SWING_WAIT and not state.swing_off and not other_group_near(nil,x,y,1) then swung=(swing_once()) end
                    record_event('multi_avoid',string.format('slot=%d;d=%d;second=%d;d2=%d;goal=%s;dir=%s;n=%d;swing_moved=%d',
                        a.slot,a.d,b.slot,b.d,goal.kind,dir.name,state.multi_guard,swung and 1 or 0))
                    if state.multi_guard==1 or state.multi_guard==CFG.MULTI_GUARD_LIMIT then
                        log('ZWEI TRUPPS am naechsten Feld (Slots '..a.slot..'/'..b.slot..'): nicht hineingehen ('
                            ..state.multi_guard..'/'..CFG.MULTI_GUARD_LIMIT..').')
                    end
                    if battle() then
                        record_event('multi_contact','slot='..a.slot)
                        resolve_battle();ensure_not_dead('Kampfende');state.failures=0
                    end
                    goto next_decision
                end
            end
            -- 26.11. [Nutzer]: Vom gleichen Spielstand liefen zwei Laeufe Kampf fuer Kampf identisch
            -- (180510/191845). Vor dem Schritt auf die Treppe 1-10 Frames Zufallspause: der Spielzufall
            -- laeuft weiter, die naechsten Etagen unterscheiden sich, kostet kaum Zeit.
            if CFG.STAIR_RANDOM_PAUSE and x+dir.dx==gx and y+dir.dy==gy then
                local n=math.random(1,CFG.STAIR_RANDOM_PAUSE)
                record_event('stair_pause','frames='..n)
                idle(n)
            end
            -- 29.11. Testraum: letzter Schritt in den Zielgegner. Ziel merken; bei den Schlag-Strategien
            -- erst mit R+Richtung zum Gegner drehen (Nutzer: kostet keinen Zug; hier gemessen) und mit B
            -- zuschlagen statt hineinzulaufen.
            -- 30.11.: Ziel bei jedem Jagdschritt merken (vorweggenommene Zuege: letzter Schritt passt nicht immer
            -- genau auf goal.tx); die Schlag-Strategie bleibt an den letzten Schritt gebunden.
            local last_step=x+dir.dx==(goal.tx or goal.x) and y+dir.dy==(goal.ty or goal.y)
            if TESTRAUM and goal.kind=='hunt' then
                local slot=goal.slot
                local ids={}
                local actor=r(0x05FA+slot)
                if actor>=0x50 and actor<0x70 then
                    for j=0,5 do
                        local id=r(0x1F756+10*(actor-0x50)+j)
                        if id~=0 and id~=0xFF then ids[#ids+1]=id end
                    end
                end
                state.tr_target={slot=slot,pattern=r(0x070A+slot),facing=r(0x0692+slot),ids=table.concat(ids,'/'),
                    dir=dir.name,behind=goal.behind,steps=state.hunt and state.hunt.target_moves}
                state.tr_how='schritt'
                local st=TESTRAUM.strategy or 'direkt'
                if last_step and (st=='schlagen' or st=='hinten_schlagen') and (state.tr_miss or 0)<3 then
                    local code=DIR_CODE[dir.name]
                    if r(0x0692)~=code then
                        local was=r(0x0692)
                        local e0=record_enemies()
                        hold({R=true},3)
                        local b={R=true};b[dir.name]=true
                        hold(b,6)
                        hold({R=true},2);idle(6)
                        local nx,ny=pos()
                        state.tr_turn=string.format('%d>%d;moved=%d;enemies_moved=%d',was,r(0x0692),
                            (nx~=x or ny~=y) and 1 or 0,record_enemies()~=e0 and 1 or 0)
                        record_event('testraum_turn',state.tr_turn)
                        if battle() then state.tr_how='drehen_kontakt';resolve_battle();goto next_decision end
                        if nx~=x or ny~=y or r(0x0692)~=code then goto next_decision end
                    end
                    state.tr_pre=contact_facing();state.tr_how='schlag'
                    hold({B=true},CFG.GRASS_B_FRAMES)
                    for _=1,CFG.GRASS_WAIT_FRAMES+40 do
                        if battle() then break end
                        idle(1)
                    end
                    if battle() then resolve_battle()
                    else
                        state.tr_miss=(state.tr_miss or 0)+1
                        record_event('testraum_miss','slot='..slot..';n='..state.tr_miss)
                    end
                    goto next_decision
                end
            end
            local pre_facing=contact_facing()
            if TESTRAUM then state.tr_pre=pre_facing end
            local result=do_move(dir,gx,gy)
            if result=='moved' or result=='battle' then state.act_n=(state.act_n or 0)+1 end
            state.actions=state.actions+1
            if goal.kind=='hunt' and state.hunt then
                state.hunt.moves=state.hunt.moves+1;state.hunt.target_moves=state.hunt.target_moves+1
                local hx,hy=pos()
                local close_core=goal.core and goal.x and md(hx,hy,goal.x,goal.y)<=CFG.HUNT_CORE_NEVER_GIVE_UP
                if not close_core and state.hunt.target_moves>=(goal.core and CFG.HUNT_CORE_MAX_MOVES_TARGET
                    or goal.clear and CFG.CLEAR_HUNT_MAX_MOVES_TARGET or CFG.HUNT_MAX_MOVES_TARGET) then
                    state.hunt.given_up=state.hunt.given_up or {}
                    state.hunt.given_up[goal.slot]=true
                    record_event('hunt_given_up','slot='..goal.slot)
                end
            end
            if result=='battle' then
                -- Erstschlag-Messung: Blickrichtungen VOR dem Kontakt, Zugrichtung, Zielart.
                record_event('contact_facing',string.format('goal=%s;dir=%s;behind=%s%s',
                    goal.kind,dir.name,tostring(goal.behind or false),pre_facing))
                remember_encounter()
                resolve_battle();ensure_not_dead('Kampfende');state.failures=0
            elseif result=='paused' then
                state.last_move_attempt=nil
                clear_soft_blocks()
                record_event('move_paused','field_not_ready')
                idle(1)
            elseif result=='moved' then
                if loot_choice then state.loot.moves=state.loot.moves+1 end
                state.failures=0
                state.no_path_recoveries=0
                state.last_move_from={x=x,y=y}
                local nx,ny=pos()
                record_event('move',dir.name)
                if state.tempo_track then pcall(state.tempo_track) end
                local nv=nav_state();nv.total=nv.total+1
                local gk=goal and goal.kind or 'other'
                nv.steps[gk]=(nv.steps[gk] or 0)+1
                state.last_move_attempt=nil
                if md(nx,ny,x,y)>4 or signature()~=old_sig then
                    log('Moeglicher Stockwerkswechsel '..x..','..y..' -> '..nx..','..ny)
                    -- Koordinatensprung kann Raumwechsel oder Treppe sein.
                    idle(55)
                end
            else
                state.last_move_attempt=nil
                state.failures=state.failures+1
                if result=='blocked' then
                    local ek=edgekey(x,y,dir)
                    local n=(state.edgefails[ek] or 0)+1
                    state.edgefails[ek]=n
                    -- Eine Wand nicht ewig probieren; bei einer moeglichen Tuer
                    -- laenger testen, bevor man den Weg endgueltig ausschliesst.
                    local v=tile(x+dir.dx,y+dir.dy)
                    local maxfailed=(basetile(v)==0x20 or is_door_connector(x,y) or is_door_connector(x+dir.dx,y+dir.dy)) and 2 or 1
                    local structural=(basetile(v)==0x10 or basetile(v)==0x20 or basetile(v)==0x30)
                    -- Kantenwaende: 10/20/30 sind Boden; eine Blockade ist meist eine Figur.
                    -- Erst nach 3 Fehlschlaegen auf derselben Kante dauerhaft sperren.
                    if CFG.EDGE_WALLS then structural=n>=3;maxfailed=3 end
                    if not structural then
                        state.soft_blocked[ek]=state.framecount+CFG.SOFT_BLOCK_FRAMES
                        record_event('temporary_edge_blocked',x..':'..y..':'..dir.name)
                        log('Bodenkante nur voruebergehend gesperrt: '..x..','..y..' '..dir.name)
                    elseif n>=maxfailed then
                        state.blocked[ek]=true
                        log(string.format('Kante gesperrt nach %d Pruefung(en): %d,%d %s (Wert %02X)',
                            n,x,y,dir.name,v or 0))
                    else
                        log(string.format('Kante noch nicht gesperrt: %d,%d %s (%d/%d)',
                            x,y,dir.name,n,maxfailed))
                    end
                end
                if state.failures>=CFG.MAX_NO_PROGRESS then
                    error('Zu viele Aktionen ohne Fortschritt; Bot angehalten.')
                end
            end
        end
    end
    ::next_decision::
end
if state.goal_complete or state.floor>=CFG.TARGET_FLOOR and not CFG.LOOT_TARGET_FLOOR then
    local dungeon_floor=state.start_dungeon_floor and state.start_dungeon_floor+state.floor-1 or nil
    log('ZIEL ERREICHT: '..(dungeon_floor and 'Dungeon-Etage '..dungeon_floor or 'beobachtete Etage '..state.floor)
        ..(state.goal_complete and ' nach Truhenauswahl.' or ' bei Ankunft.'))
    record_event('success','observed_floor='..state.floor..';dungeon_floor='..tostring(dungeon_floor)
        ..';loot_target_floor='..tostring(CFG.LOOT_TARGET_FLOOR))
else
    log('SICHERHEITSSTOPP: Aktionen='..state.actions..' Etage='..state.floor..'.')
    record_event('stop_limit','actions='..state.actions)
end
end
local ok,err=xpcall(run,debug.traceback)
if not ok then
    pcall(record_event,'stop_error',tostring(err))
    log(tostring(err))
end
cleanup(ok and 'Bot beendet' or tostring(err))
-- 18.11. Episodenbetrieb: Fenster schliessen, die naechste Episode oeffnet ein neues.
if EPISODE and monitor and monitor.form then pcall(forms.destroy,monitor.form);monitor.form=nil;monitor.closed=true end
-- 17.11.: BizHawk schliesst Skriptfenster beim Skriptende. Ergebnis sichtbar lassen, bis das
-- Monitorfenster geschlossen oder das Skript gestoppt wird. Keine Spieleingaben.
if CFG.KEEP_RESULT_WINDOW and monitor and monitor.form and not monitor.closed and state.final then
    log('Ergebnisfenster bleibt offen. Zum Beenden Monitorfenster schliessen oder Skript stoppen.')
    local label=string.format('ENDE: Etage %s - %s',tostring(state.final.floor or '?'),state.final.reason)
    while not monitor.closed do
        pcall(joypad.set,{},1)
        if gui and gui.text then pcall(gui.text,10,40,label) end
        emu.frameadvance()
    end
end
if not ok then error(err) end
