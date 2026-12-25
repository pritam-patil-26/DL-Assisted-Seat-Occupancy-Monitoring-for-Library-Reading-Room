"""Tests for the occupancy calculation (formula, limits and grace period)."""
import unittest

from occupancy.occupancy_calculator import OccupancyCalculator


class TestFormula(unittest.TestCase):
    def test_example_from_synopsis(self):
        s = OccupancyCalculator.compute_stats(200, 147)
        self.assertEqual(s.total_seats, 200)
        self.assertEqual(s.occupied_seats, 147)
        self.assertEqual(s.available_seats, 53)
        self.assertEqual(s.occupancy_percentage, 73.5)
        self.assertFalse(s.over_capacity)

    def test_empty_room(self):
        s = OccupancyCalculator.compute_stats(200, 0)
        self.assertEqual((s.occupied_seats, s.available_seats, s.occupancy_percentage), (0, 200, 0.0))

    def test_exactly_full(self):
        s = OccupancyCalculator.compute_stats(200, 200)
        self.assertEqual((s.occupied_seats, s.available_seats, s.occupancy_percentage), (200, 0, 100.0))
        self.assertFalse(s.over_capacity)

    def test_over_capacity_is_capped(self):
        s = OccupancyCalculator.compute_stats(200, 250)
        self.assertEqual(s.occupied_seats, 200)        # never above capacity
        self.assertEqual(s.available_seats, 0)         # never negative
        self.assertEqual(s.occupancy_percentage, 100.0)
        self.assertTrue(s.over_capacity)
        self.assertEqual(s.people_present, 250)        # real count is still reported

    def test_negative_people_treated_as_zero(self):
        s = OccupancyCalculator.compute_stats(200, -5)
        self.assertEqual((s.occupied_seats, s.available_seats), (0, 200))

    def test_capacity_is_configurable(self):
        s = OccupancyCalculator.compute_stats(50, 10)
        self.assertEqual((s.available_seats, s.occupancy_percentage), (40, 20.0))

    def test_invalid_capacity_rejected(self):
        for bad in (0, -10):
            with self.assertRaises(ValueError):
                OccupancyCalculator(total_seats=bad)
        with self.assertRaises(ValueError):
            OccupancyCalculator(total_seats=200, grace_period_seconds=-1)
        with self.assertRaises(ValueError):
            OccupancyCalculator.compute_stats(0, 3)

    def test_default_capacity_is_200(self):
        self.assertEqual(OccupancyCalculator().total_seats, 200)

    def test_as_dict(self):
        d = OccupancyCalculator.compute_stats(200, 147).as_dict()
        self.assertEqual(d["available_seats"], 53)


class TestGracePeriod(unittest.TestCase):
    def setUp(self):
        self.calc = OccupancyCalculator(total_seats=200, grace_period_seconds=5.0)

    def test_person_kept_during_grace_period(self):
        self.calc.update([1, 2, 3], timestamp=0.0)
        s = self.calc.update([1, 2], timestamp=3.0)        # ID 3 missing for 3 s
        self.assertEqual(s.people_in_frame, 2)
        self.assertEqual(s.occupied_seats, 3)              # still counted

    def test_person_removed_after_grace_period(self):
        self.calc.update([1, 2, 3], timestamp=0.0)
        s = self.calc.update([1, 2], timestamp=6.0)        # ID 3 missing for 6 s
        self.assertEqual(s.occupied_seats, 2)

    def test_exactly_at_grace_limit_still_counted(self):
        self.calc.update([1], timestamp=0.0)
        self.assertEqual(self.calc.update([], timestamp=5.0).occupied_seats, 1)
        self.assertEqual(self.calc.update([], timestamp=5.1).occupied_seats, 0)

    def test_returning_person_not_counted_twice(self):
        self.calc.update([1, 2], timestamp=0.0)
        self.calc.update([1], timestamp=2.0)
        s = self.calc.update([1, 2], timestamp=3.0)        # same ID 2 is back
        self.assertEqual(s.occupied_seats, 2)

    def test_same_id_twice_in_one_frame_counted_once(self):
        s = self.calc.update([7, 7, 7], timestamp=0.0)
        self.assertEqual(s.occupied_seats, 1)
        self.assertEqual(s.people_in_frame, 1)

    def test_untracked_detections_added_for_current_frame_only(self):
        s = self.calc.update([1], timestamp=0.0, untracked_count=2)
        self.assertEqual(s.occupied_seats, 3)
        s = self.calc.update([1], timestamp=1.0, untracked_count=0)
        self.assertEqual(s.occupied_seats, 1)

    def test_zero_grace_period_counts_only_current_frame(self):
        calc = OccupancyCalculator(200, grace_period_seconds=0)
        calc.update([1, 2], timestamp=0.0)
        self.assertEqual(calc.update([1], timestamp=0.5).occupied_seats, 1)

    def test_timeline_restart_clears_memory(self):
        self.calc.update([1, 2, 3], timestamp=100.0)
        s = self.calc.update([9], timestamp=0.5)           # e.g. looped video restarted
        self.assertEqual(s.occupied_seats, 1)

    def test_many_ids_never_exceed_capacity(self):
        calc = OccupancyCalculator(total_seats=5, grace_period_seconds=5)
        s = calc.update(range(10), timestamp=0.0)
        self.assertEqual((s.occupied_seats, s.available_seats, s.over_capacity), (5, 0, True))

    def test_update_from_count(self):
        s = self.calc.update_from_count(147)
        self.assertEqual((s.occupied_seats, s.available_seats, s.occupancy_percentage), (147, 53, 73.5))

    def test_reset(self):
        self.calc.update([1, 2], timestamp=0.0)
        self.calc.reset()
        self.assertEqual(self.calc.update([], timestamp=0.1).occupied_seats, 0)


if __name__ == "__main__":
    unittest.main()
