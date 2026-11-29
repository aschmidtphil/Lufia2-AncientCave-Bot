import unittest
from training.rewards import EpisodeReward, RewardConfig, StepFacts


class RewardTests(unittest.TestCase):
    def test_requires_reset(self):
        with self.assertRaises(RuntimeError):EpisodeReward().step(StepFacts(1,0))

    def test_progress_paid_only_once(self):
        r=EpisodeReward(RewardConfig(target_transitions=3));r.reset()
        a=r.step(StepFacts(10,1));b=r.step(StepFacts(20,1))
        self.assertEqual(a.terms['new_floors'],1)
        self.assertEqual(b.terms['new_floors'],0)

    def test_goal_is_terminal(self):
        r=EpisodeReward();r.reset(100)
        outcome=r.step(StepFacts(200,1))
        self.assertTrue(outcome.terminated);self.assertFalse(outcome.truncated)
        self.assertAlmostEqual(outcome.reward,10.99)
        with self.assertRaises(RuntimeError):r.step(StepFacts(201,1))

    def test_death_not_timeout(self):
        r=EpisodeReward();r.reset()
        result=r.step(StepFacts(100,0,party_wiped=True))
        self.assertTrue(result.terminated);self.assertIn('death',result.terms)
        self.assertNotIn('goal',result.terms)

    def test_time_limit_is_truncated(self):
        r=EpisodeReward(RewardConfig(max_frames=100));r.reset()
        result=r.step(StepFacts(100,0))
        self.assertFalse(result.terminated);self.assertTrue(result.truncated)
        self.assertTrue(result.valid_for_training)

    def test_technical_fault_must_be_discarded(self):
        r=EpisodeReward();r.reset()
        result=r.step(StepFacts(10,0,technical_fault=True))
        self.assertFalse(result.valid_for_training)
        self.assertTrue(result.truncated);self.assertEqual(result.reward,0)

    def test_backwards_frame_is_not_game_penalty(self):
        r=EpisodeReward();r.reset(100)
        with self.assertRaises(ValueError):r.step(StepFacts(99,0))

    def test_confirmed_item_cost(self):
        r=EpisodeReward(RewardConfig(healing_item_cost=0.02));r.reset()
        result=r.step(StepFacts(10,0,healing_items_consumed=1))
        self.assertEqual(result.terms['consumables'],-0.02)

    def test_reset_clears_progress(self):
        r=EpisodeReward();r.reset();r.step(StepFacts(10,1));r.reset(20)
        self.assertEqual(r.step(StepFacts(30,1)).terms['new_floors'],1)

    def test_invalid_config(self):
        with self.assertRaises(ValueError):RewardConfig(target_transitions=0)


if __name__=='__main__':unittest.main()
