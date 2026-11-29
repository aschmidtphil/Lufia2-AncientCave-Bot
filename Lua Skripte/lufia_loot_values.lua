-- Editable preferences and collection limits. These are not learned RL rewards.
return {
    items={[0x002]=30,[0x003]=45,[0x004]=65,[0x005]=25,[0x006]=35,[0x007]=55,
        [0x008]=120,[0x009]=140,[0x00E]=40,[0x00F]=30,[0x010]=40,
        [0x011]=70,[0x012]=60,[0x013]=75,[0x014]=65,[0x015]=70,[0x016]=50,
        [0x01F]=70,[0x037]=2, -- stock, revival, permanent boosts, smoke, Frypan
        -- 25.11. [Nutzer + Truecidation-Guide]: Zauberfrucht = 8/32 Kapselstriche in jeder Klasse.
        [0x035]=150},
    categories={weapon=30,armor=35,shield=30,helmet=25,accessory=25},
    -- 13.11. Automatische Ausruestungsbewertung aus ROM-Werten (lufia_item_data.lua).
    -- Wert = base + (cap-base) * (1 - exp(-Verbesserung/softness)); Verbesserung = Stats + IP
    -- gegenueber dem Besten, was der beste Traeger in der Party traegt oder besitzt.
    -- Beispiele (softness 80): +6 -> 13, +32 -> 43, +63 -> 68, +97 -> 86, +135 -> 99.
    -- Kein Traeger in der Party / keine Verbesserung / weiteres Exemplar -> duplicate.
    -- Die Kategorien oben gelten nur, falls die ROM-Daten fehlen.
    equipment_valuation={enabled=true,base=5,cap=120,softness=80,min_gain=1,duplicate=2,
        stat_weights={atp=1.0,str=1.0,dfp=1.0,agl=0.5,int=0.5,gut=0.25,mgr=0.5,caster_int=1.0},
        -- Zorn-Attacken: Wert je Klasse (vor Kostenfaktor). ip_weight=0 schaltet IP ab.
        ip_weight=1.0,
        ip_class_values={hp_half=90,heal_party_full=80,revive=60,heal_party=55,hp_quarter=55,
            attack_all_strong=55,attack_all=45,mp_restore=40,hp_sixth=40,attack_single_strong=35,
            heal_single=30,instant_death=30,hp_eighth=30,attack_single=20,buff=10,debuff=8,
            status_cure=5},
        -- Feste Werte fuer einzelne Items: first = erstes Exemplar mit Traeger in der Party,
        -- duplicate = jedes weitere oder ohne Traeger.
        overrides={[0x054]={first=100,duplicate=2}}, -- Dekarschwert (Nutzerwunsch)
    },
    injured_heal_bonus=60,fallen_revive_bonus=100,
    spells={[0x19]=90,[0x1A]=110,[0x1B]=125,[0x1D]=160,[0x1E]=140},
    -- Missing field recovery spells remain goals even during late descent.
    priority_spells={[0x19]=3,[0x1A]=8,[0x1D]=10,[0x1E]=30}, -- MP costs, US records
    priority_spell_bonus=220,priority_spell_detour=160,
    blue_bonus=120,unknown_item=8,unknown_spell=15,known_spell_factor=0.15,
    -- Through dungeon floor 40, collecting useful chests is the default.
    -- A large extra distance, several enemies or poor health can still rule it out.
    collect_until_floor=40,collection_bonus=120,min_value=5,
    detour_cost=0.65,enemy_cost=18,near_cost=1,min_score=1,max_detour=120,
    max_enemy_tiles=2,max_near_tiles=16,max_near_enemies=4,
    min_party_fraction=0.50,min_member_fraction=0.30,
    combat_party_fraction=0.70,combat_member_fraction=0.50,
    -- 24.11. [Nutzer]: Nachschub-Truhen in der Notlage gezielt holen, auch mit einem Gegner im Weg.
    recovery_detour=120,recovery_near_tiles=16,recovery_near_enemies=4,recovery_max_contacts=1,
    max_target_moves=300,
    -- 14.11. Fruehphase (Nutzerwunsch): bis until_floor fast jede Truhe, auch an Gegnern
    -- vorbei. bonus_start/bonus_step: Truhenbonus 100 auf Etage 1, je Etage 5 weniger
    -- (Etage 15: 30, ab Etage 21: 0). Gesundheitsgrenzen oben gelten weiter.
    early={until_floor=15,max_detour=250,max_enemy_tiles=4,max_near_tiles=40,max_near_enemies=8,
        detour_cost=0.35,enemy_cost=6,near_cost=0.5,bonus_start=100,bonus_step=5},
    -- 22.11. [Nutzer]: nach der Fruehphase nur diese Verbrauchsitems (dazu blaue Truhen, Zauber,
    -- verbessernde Ausruestung; siehe lufia_loot.wanted_late). Kraftwasser (2, 30 KP) bewusst nicht.
    -- Krafttrank/-sirup (3/4) und MP-Items (5-7) [Annahme, vom Nutzer nicht ausgeschlossen];
    -- Heiltrank/Regain (8) und Heilsirup/Miracle (9) [Nutzer: wertvoll, belebt, KP+MP voll].
    late_items={[3]=true,[4]=true,[5]=true,[6]=true,[7]=true,[8]=true,[9]=true,[0x35]=true,[0x2D]=true},
    -- 29.11. [Nutzer]: "Gotteshand" (ID 0x2D, DE-ROM-Name; ROM-Wert 1) hohe Prioritaet - sonst taucht sie
    -- zwischen Etage 20 und 40 immer wieder auf und blockiert einen Truhenplatz.
    priority_items={[0x2D]=250},
    -- Truhe am Weg zuerst, wenn sie den Weg zum Ziel um hoechstens so viele Schritte verlaengert.
    pickup_max_extra=6,
    -- 28.11. [Nutzer, Messung Lauf 113656: Truhen+Treppe-Schritte bis 2x der guten Reihenfolge]:
    -- Reihenfolge der zulaessigen Truhen als Rundtour (naechster Nachbar + 2-opt, Ende Treppe) statt
    -- immer der einzeln besten. Neu geplant nur, wenn sich die Menge der zulaessigen Truhen aendert.
    tour=true,
    later={max_detour=60,max_enemy_tiles=0,max_near_tiles=6,
        detour_cost=1.5,enemy_cost=35,near_cost=3,collection_bonus=0},
    -- Optional checklist: fill in the actual desired IDs to switch to fast descent
    -- once ALL listed items/spells are owned. An empty checklist never completes.
    required_items={},required_spells={},
    -- 28.11. [Nutzer]: erste Checkliste. Erfuellt -> Truhen nur noch nebenbei ("Zuegig absteigen");
    -- spaeter soll dann der Treppensprinter-Modus folgen. Heilzauber: Stronger/Champion, Belebung:
    -- Rally/Valor [Annahme: Strong zaehlt nicht]; Kapsel = aktives Monster, Klasse 4.
    checklist={items={dekarschwert=0x054},any_spell={heilzauber={0x1A,0x1B},belebezauber={0x1D,0x1E}},
        capsule_form=4},
}
