"""
Tests for the code AROUND the neural network: converting Ultralytics results into
Detection objects, filtering the person class, and removing duplicate track IDs.

NOTE: these tests use small hand-made result objects in the same layout Ultralytics
returns. They check our parsing logic only - they are NOT a test of YOLO11 itself.
The real-model tests are in test_model_integration.py.
"""
import types
import unittest

import numpy as np

from detection.person_detector import Detection, results_to_detections
from tracking.person_tracker import deduplicate_by_track_id


def fake_result(xyxy, conf, cls, ids=None):
    boxes = types.SimpleNamespace(
        xyxy=np.array(xyxy, dtype=float).reshape(-1, 4),
        conf=np.array(conf, dtype=float),
        cls=np.array(cls, dtype=float),
        id=None if ids is None else np.array(ids, dtype=float),
    )
    return types.SimpleNamespace(boxes=boxes)


class TestParsing(unittest.TestCase):
    def test_only_person_class_kept(self):
        r = fake_result([[0, 0, 10, 20], [5, 5, 50, 60], [1, 1, 2, 2]], [0.9, 0.8, 0.7], [0, 2, 0])
        dets = results_to_detections(r, person_class_id=0)
        self.assertEqual(len(dets), 2)                      # the car (class 2) is dropped
        self.assertEqual([round(d.confidence, 1) for d in dets], [0.9, 0.7])

    def test_confidence_filter(self):
        r = fake_result([[0, 0, 10, 20], [5, 5, 50, 60]], [0.9, 0.2], [0, 0])
        self.assertEqual(len(results_to_detections(r, 0, min_confidence=0.35)), 1)

    def test_track_ids_are_read(self):
        r = fake_result([[0, 0, 10, 20], [5, 5, 50, 60]], [0.9, 0.8], [0, 0], ids=[4, 7])
        self.assertEqual([d.track_id for d in results_to_detections(r)], [4, 7])

    def test_no_ids_means_none(self):
        r = fake_result([[0, 0, 10, 20]], [0.9], [0])
        self.assertIsNone(results_to_detections(r)[0].track_id)

    def test_empty_results(self):
        self.assertEqual(results_to_detections(fake_result([], [], [])), [])
        self.assertEqual(results_to_detections(types.SimpleNamespace(boxes=None)), [])

    def test_center(self):
        self.assertEqual(Detection(0, 0, 10, 20, 0.9).center, (5.0, 10.0))


class TestDeduplicate(unittest.TestCase):
    def test_same_id_keeps_most_confident(self):
        dets = [Detection(0, 0, 1, 1, 0.5, 3), Detection(0, 0, 1, 1, 0.9, 3), Detection(5, 5, 9, 9, 0.6, 4)]
        out = deduplicate_by_track_id(dets)
        self.assertEqual(sorted(d.track_id for d in out), [3, 4])
        self.assertEqual([d.confidence for d in out if d.track_id == 3], [0.9])

    def test_untracked_detections_all_kept(self):
        dets = [Detection(0, 0, 1, 1, 0.5), Detection(2, 2, 3, 3, 0.6), Detection(5, 5, 9, 9, 0.6, 1)]
        self.assertEqual(len(deduplicate_by_track_id(dets)), 3)


if __name__ == "__main__":
    unittest.main()
