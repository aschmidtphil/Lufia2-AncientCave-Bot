"""Reward accounting for future emulator episodes; no training environment yet.

Inputs must be verified episode facts, not unvalidated RAM readings. Floor count
means completed transitions SINCE RESET, never the legacy script's success label.
"""
from dataclasses import dataclass, field


@dataclass(frozen=True)
class RewardConfig:
    target_transitions: int = 1
    floor_bonus: float = 1.0
    goal_bonus: float = 10.0
    death_penalty: float = -10.0
    frame_cost: float = 0.0001
    healing_item_cost: float = 0.0  # enable only after verified consumption events exist
    max_frames: int = 36_000

    def __post_init__(self):
        if self.target_transitions < 1 or self.max_frames < 1:
            raise ValueError("Target and frame budget must be positive.")
        if self.frame_cost < 0 or self.healing_item_cost < 0:
            raise ValueError("Costs must be nonnegative.")
        if self.floor_bonus < 0 or self.goal_bonus <= 0 or self.death_penalty >= 0:
            raise ValueError("Progress/goal rewards must be positive; death negative.")


@dataclass(frozen=True)
class StepFacts:
    frame: int
    completed_transitions: int
    party_wiped: bool = False
    healing_items_consumed: int = 0  # cumulative, confirmed use; not net inventory delta
    technical_fault: bool = False


@dataclass(frozen=True)
class RewardResult:
    reward: float
    terminated: bool
    truncated: bool
    valid_for_training: bool
    delta_frames: int
    terms: dict[str, float] = field(default_factory=dict)


class EpisodeReward:
    """Stateful, one-shot accounting. Call reset before a new episode.

    Technical faults produce an INVALID transition. A learner must discard this
    transition and reset; treating its zero reward as ordinary training is wrong.
    Variable-duration actions need a deliberate discounting convention in the
    learner; reporting delta_frames alone does not implement that convention.
    """

    def __init__(self, config: RewardConfig | None = None):
        self.config = config or RewardConfig()
        self._last = None
        self._ended = False

    def reset(self, frame: int = 0) -> None:
        if frame < 0:
            raise ValueError("Frame must be nonnegative.")
        self._start = frame
        self._last = StepFacts(frame=frame, completed_transitions=0)
        self._ended = False

    def step(self, facts: StepFacts) -> RewardResult:
        if self._last is None or self._ended:
            raise RuntimeError("reset() required before this step.")
        old = self._last
        if facts.technical_fault:
            self._ended = True
            return RewardResult(0.0, False, True, False, max(0, facts.frame-old.frame), {})
        if (facts.frame < old.frame or facts.completed_transitions < old.completed_transitions
                or facts.healing_items_consumed < old.healing_items_consumed):
            raise ValueError("Nonmonotonic episode facts: synchronization/reset error.")
        cfg = self.config
        elapsed = facts.frame-old.frame
        progress = min(facts.completed_transitions,cfg.target_transitions)-min(old.completed_transitions,cfg.target_transitions)
        terms = {
            "frames": -elapsed*cfg.frame_cost,
            "consumables": -(facts.healing_items_consumed-old.healing_items_consumed)*cfg.healing_item_cost,
            "new_floors": progress*cfg.floor_bonus,
        }
        terminated = facts.party_wiped or facts.completed_transitions>=cfg.target_transitions
        if facts.party_wiped:
            terms["death"] = cfg.death_penalty
        elif terminated:
            terms["goal"] = cfg.goal_bonus
        truncated = not terminated and facts.frame-self._start>=cfg.max_frames
        self._last = facts
        self._ended = terminated or truncated
        return RewardResult(sum(terms.values()),terminated,truncated,True,elapsed,terms)
