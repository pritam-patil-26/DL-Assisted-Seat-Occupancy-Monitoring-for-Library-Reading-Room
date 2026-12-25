"""
Occupancy estimation from the number of people present.

    Occupied  = people present (never more than the total seats)
    Available = Total seats - Occupied  (never below 0)
    Occupancy % = Occupied / Total seats * 100

This is a head-count estimate. It does NOT know which chair is taken.

Grace period: a tracked person who disappears (hidden behind a pillar, tracker
lost them for a moment) is still counted until `grace_period_seconds` have passed
without seeing their ID. This stops the number flickering up and down.
"""
from dataclasses import asdict, dataclass
from typing import Dict, Iterable


@dataclass(frozen=True)
class OccupancyStats:
    total_seats: int
    people_in_frame: int       # people visible in the current frame
    people_present: int        # estimated people present (after grace period, before capping)
    occupied_seats: int        # people_present limited to total_seats
    available_seats: int
    occupancy_percentage: float
    over_capacity: bool        # True if more people were counted than there are seats

    def as_dict(self) -> dict:
        return asdict(self)


class OccupancyCalculator:
    def __init__(self, total_seats: int = 200, grace_period_seconds: float = 5.0):
        if not isinstance(total_seats, int) or isinstance(total_seats, bool) or total_seats <= 0:
            raise ValueError("total_seats must be a positive whole number")
        if grace_period_seconds < 0:
            raise ValueError("grace_period_seconds cannot be negative")
        self.total_seats = total_seats
        self.grace_period_seconds = float(grace_period_seconds)
        self._last_seen: Dict[int, float] = {}
        self._latest_timestamp = float("-inf")

    @staticmethod
    def compute_stats(total_seats: int, people_present: int, people_in_frame: int = None) -> OccupancyStats:
        """Pure formula, no memory. Used by every other method."""
        if total_seats <= 0:
            raise ValueError("total_seats must be greater than 0")
        people_present = max(0, int(people_present))
        if people_in_frame is None:
            people_in_frame = people_present
        occupied = min(people_present, total_seats)
        available = max(total_seats - occupied, 0)
        percentage = round(occupied / total_seats * 100, 1)
        return OccupancyStats(total_seats, max(0, int(people_in_frame)), people_present,
                              occupied, available, percentage, people_present > total_seats)

    def update(self, track_ids: Iterable[int], timestamp: float, untracked_count: int = 0) -> OccupancyStats:
        """
        Call once per processed frame.

        track_ids       : BoT-SORT IDs visible in this frame (duplicates are counted once)
        timestamp       : time in seconds (video time or wall-clock; must increase)
        untracked_count : detections that have no ID yet (counted for this frame only)
        """
        if timestamp < self._latest_timestamp:   # time went backwards, e.g. looped video
            self._last_seen.clear()
        self._latest_timestamp = timestamp

        ids = set(track_ids)                      # same person twice in a frame -> once
        for track_id in ids:
            self._last_seen[track_id] = timestamp

        expired = [i for i, seen in self._last_seen.items() if timestamp - seen > self.grace_period_seconds]
        for track_id in expired:
            del self._last_seen[track_id]

        untracked_count = max(0, int(untracked_count))
        present = len(self._last_seen) + untracked_count
        return self.compute_stats(self.total_seats, present, len(ids) + untracked_count)

    def update_from_count(self, people_count: int) -> OccupancyStats:
        """For detection-only mode (no IDs, so no grace period): use the raw per-frame count."""
        return self.compute_stats(self.total_seats, people_count, people_count)

    def reset(self) -> None:
        self._last_seen.clear()
        self._latest_timestamp = float("-inf")
