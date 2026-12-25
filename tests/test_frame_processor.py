"""Tests for frame validation, skipping, resizing and counting."""
import unittest

import numpy as np

from video_processing.frame_processor import FrameProcessor


def frame(w=1280, h=720, ch=3):
    return np.zeros((h, w, ch), np.uint8)


class TestFrameProcessor(unittest.TestCase):
    def test_resize_keeps_aspect_ratio(self):
        out = FrameProcessor(target_width=640).process(frame(1280, 720))
        self.assertEqual(out.shape, (360, 640, 3))

    def test_small_frame_not_enlarged(self):
        out = FrameProcessor(target_width=960).process(frame(640, 480))
        self.assertEqual(out.shape, (480, 640, 3))

    def test_zero_width_disables_resize(self):
        self.assertEqual(FrameProcessor(target_width=0).process(frame(1280, 720)).shape, (720, 1280, 3))

    def test_frame_skipping(self):
        p = FrameProcessor(target_width=0, frame_skip=3)
        results = [p.process(frame(64, 48)) is not None for _ in range(9)]
        self.assertEqual(results, [True, False, False, True, False, False, True, False, False])
        self.assertEqual((p.frame_count, p.processed_count, p.skipped_count), (9, 3, 6))

    def test_invalid_frames_are_counted_and_ignored(self):
        p = FrameProcessor()
        for bad in (None, np.zeros((0, 0, 3), np.uint8), np.zeros((10, 10), np.uint8), "not a frame"):
            self.assertIsNone(p.process(bad))
        self.assertEqual(p.invalid_count, 4)
        self.assertEqual(p.processed_count, 0)

    def test_bgra_converted_to_bgr(self):
        out = FrameProcessor(target_width=0).process(frame(64, 48, ch=4))
        self.assertEqual(out.shape, (48, 64, 3))

    def test_bad_settings_rejected(self):
        with self.assertRaises(ValueError):
            FrameProcessor(frame_skip=0)
        with self.assertRaises(ValueError):
            FrameProcessor(target_width=-1)


if __name__ == "__main__":
    unittest.main()
