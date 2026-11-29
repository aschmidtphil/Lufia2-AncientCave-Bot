"""Event-based episode rewards for the Ancient Cave bot (18.11.2026).

Reward items requested by the user: enemies defeated, chest opened, blue chest
opened, party healed, new floor; penalties for HP lost and death.

Design decisions [Strategie]:
- HP loss and healing are both measured as *fractions of max HP* from the party
  observation that Lua attaches to each event, and use the same weight with
  opposite sign. Taking damage and healing it again therefore nets zero, so a
  policy cannot farm reward by getting hurt and healing (loop exploit).
- Level-ups change max HP; using fractions keeps them from looking like heals.
- Observations after a party wipe are ignored (the game restores the party at the
  cave entrance, which must not count as healing). Detected by ``stop_*`` events
  and by any member's max HP dropping (19.11. session: entrance party is level 1,
  e.g. 286 -> 38 max HP; the old rule paid +5 "healed" there).
- Enemy count per battle = N from ``enemies=N>M`` (7E:154E) in the ``battle_end``
  details. [DE 19.11., episode 3: N equals the independently decoded battle
  records at battle_start in 55/55 battles.] M (7E:15FE) is NOT a remaining count
  in DE: it equalled N at every battle end. If N is implausible, the battle counts
  as one defeated enemy and ``enemy_count_fallback`` records that.
- A battle ended by escape (details start with ``escape``) pays nothing.
"""
from __future__ import annotations

import re
from dataclasses import dataclass, field

ENEMIES_RE = re.compile(r"enemies=(\d+)>(\d+)")


@dataclass(frozen=True)
class RewardWeights:
    new_floor: float = 10.0
    enemy_defeated: float = 0.3     # 19.11.: lowered from 1.0 (enemies ~ floors before), user agreed
    chest_opened: float = 1.0
    blue_chest_bonus: float = 3.0   # on top of chest_opened
    hp_lost: float = -5.0           # per full party HP (mean member fraction)
    healed: float = 5.0             # same magnitude as hp_lost, see module doc
    member_down: float = -2.0       # member dropped to 0 HP
    death: float = -50.0            # party wiped
    frame_cost: float = 0.0         # optional time pressure per emulated frame
    max_enemies_per_battle: int = 8  # plausibility guard for the US address

    def __post_init__(self):
        if self.hp_lost > 0 or self.death > 0 or self.member_down > 0 or self.frame_cost < 0:
            raise ValueError("Penalties must be <= 0 and frame_cost >= 0.")
        if self.healed > -self.hp_lost:
            raise ValueError("healed must not exceed |hp_lost| (damage/heal loop exploit).")


@dataclass
class StepReward:
    reward: float
    terms: dict[str, float] = field(default_factory=dict)


class EpisodeRewardTracker:
    def __init__(self, weights: RewardWeights | None = None):
        self.w = weights or RewardWeights()
        self.active = False

    # -- episode boundaries -------------------------------------------------
    def start(self, msg: dict) -> None:
        self.active = True
        self.ended = False
        self.max_floor = 1
        self.last_frame = msg.get("frame")
        self.hp: dict[int, float] = {}
        self.max_hp: dict[int, int] = {}
        self.hp_frozen = False
        self.total = 0.0
        self.totals: dict[str, float] = {}
        self.counts: dict[str, int] = {}
        self._update_hp(msg.get("obs"), {})

    def event(self, msg: dict) -> StepReward:
        self._require_active()
        terms: dict[str, float] = {}
        self._frames(msg.get("frame"), terms)
        kind = msg.get("kind", "")
        details = msg.get("details") or ""
        obs = msg.get("obs")
        floor = msg.get("floor")
        if isinstance(floor, int) and floor > self.max_floor:
            self._add(terms, "new_floor", (floor - self.max_floor) * self.w.new_floor, floor - self.max_floor)
            self.max_floor = floor
        if kind == "chest_opened" and "received=true" in details:
            self._add(terms, "chest_opened", self.w.chest_opened)
            if "blue=1" in details:
                self._add(terms, "blue_chest", self.w.blue_chest_bonus)
        if kind == "battle_end" and not details.startswith("escape") and self._party_alive(obs):
            n, fallback = self._enemies(details)
            self._add(terms, "enemy_defeated", n * self.w.enemy_defeated, n)
            if fallback:
                self.counts["enemy_count_fallback"] = self.counts.get("enemy_count_fallback", 0) + 1
        if kind.startswith("stop_"):
            self.hp_frozen = True
        self._update_hp(obs, terms)
        return self._finish(terms)

    def end(self, msg: dict) -> StepReward:
        self._require_active()
        terms: dict[str, float] = {}
        self._frames(msg.get("frame"), terms)
        floor = msg.get("observed")
        if isinstance(floor, int) and floor > self.max_floor:
            self._add(terms, "new_floor", (floor - self.max_floor) * self.w.new_floor, floor - self.max_floor)
            self.max_floor = floor
        if msg.get("wiped"):
            self._add(terms, "death", self.w.death)
        # No HP update here: after a wipe the game restores HP at the entrance.
        result = self._finish(terms)
        self.active = False
        return result

    # -- helpers -------------------------------------------------------------
    def _require_active(self):
        if not self.active:
            raise RuntimeError("episode_start missing")

    def _add(self, terms, name, value, count=1):
        terms[name] = terms.get(name, 0.0) + value
        self.counts[name] = self.counts.get(name, 0) + count

    def _frames(self, frame, terms):
        if isinstance(frame, int) and isinstance(self.last_frame, int) and frame >= self.last_frame:
            if self.w.frame_cost:
                terms["frames"] = -(frame - self.last_frame) * self.w.frame_cost
        if isinstance(frame, int):
            self.last_frame = frame

    def _finish(self, terms) -> StepReward:
        reward = sum(terms.values())
        self.total += reward
        for k, v in terms.items():
            self.totals[k] = self.totals.get(k, 0.0) + v
        return StepReward(reward, terms)

    @staticmethod
    def _party(obs):
        if not isinstance(obs, dict) or not obs.get("party_valid"):
            return None
        out = {}
        for c in obs.get("party") or []:
            if c.get("valid") and isinstance(c.get("max_hp"), int) and c["max_hp"] > 0:
                out[c["id"]] = (c["hp"], c["max_hp"])
        return out or None

    def _party_alive(self, obs) -> bool:
        party = self._party(obs)
        return party is None or any(hp > 0 for hp, _ in party.values())

    def _enemies(self, details):
        m = ENEMIES_RE.search(details)
        if m:
            start = int(m.group(1))
            if 1 <= start <= self.w.max_enemies_per_battle:
                return start, False
        return 1, True

    def _update_hp(self, obs, terms):
        party = self._party(obs)
        if party is None or self.hp_frozen:
            return
        if any(max_hp < self.max_hp.get(cid, 0) for cid, (_, max_hp) in party.items()):
            self.hp_frozen = True  # party reset at the entrance (after a wipe)
            return
        size = max(len(party), 1)
        lost = healed = 0.0
        for cid, (hp, max_hp) in party.items():
            frac = min(hp / max_hp, 1.0)
            old = self.hp.get(cid)
            if old is not None:
                d = frac - old
                if d < 0:
                    lost += -d
                elif d > 0:
                    healed += d
                if old > 0 and hp == 0:
                    self._add(terms, "member_down", self.w.member_down)
            self.hp[cid] = frac
            self.max_hp[cid] = max_hp
        if lost:
            self._add(terms, "hp_lost", lost / size * self.w.hp_lost)
        if healed:
            self._add(terms, "healed", healed / size * self.w.healed)
