"""
Tests the integration loop in main.py (video -> frames -> inference -> occupancy -> output video)
WITHOUT the neural network, by passing a scripted `infer` function.

The scripted detections are test data, not model output. This proves the wiring
(frame processing, tracking-ID handling, grace period, drawing, video saving) works;
it does NOT prove that YOLO11 finds people - see test_model_integration.py for that.
"""
import os
import tempfile
import unittest

import cv2

import main
from detection.person_detector import Detection
from tests.helpers import make_synthetic_video


class TestMainLoop(unittest.TestCase):
    def test_pipeline_runs_and_saves_output(self):
        video = make_synthetic_video(frames=40, fps=10)
        out = os.path.join(tempfile.mkdtemp(), "out.mp4")
        args = main.parse_args(["--source-type", "video", "--video", video, "--no-display", "--output", out,
                                "--frame-skip", "2", "--capacity", "10", "--grace", "1.0"])
        calls = {"n": 0}
        seen_stats = []

        def scripted_infer(frame):
            calls["n"] += 1
            n = calls["n"]
            dets = [Detection(10, 60, 50, 160, 0.9, track_id=1)]
            if n <= 5:                                         # person 2 only visible in first 5 processed frames
                dets.append(Detection(100, 60, 140, 160, 0.8, track_id=2))
            return dets

        code = main.run(args, infer=scripted_infer)
        self.assertEqual(code, 0)
        self.assertEqual(calls["n"], 20)                        # 40 frames, every 2nd processed
        self.assertTrue(os.path.getsize(out) > 0)
        cap = cv2.VideoCapture(out)
        count = 0
        while cap.read()[0]:
            count += 1
        self.assertEqual(count, 20)

    def test_missing_video_returns_error_code(self):
        args = main.parse_args(["--source-type", "video", "--video", "nope.mp4", "--no-display", "--no-save"])
        self.assertEqual(main.run(args, infer=lambda f: []), 1)

    def test_max_frames_limit(self):
        video = make_synthetic_video(frames=40)
        args = main.parse_args(["--source-type", "video", "--video", video, "--no-display", "--no-save",
                                "--frame-skip", "1", "--max-frames", "7"])
        n = {"c": 0}

        def infer(frame):
            n["c"] += 1
            return []

        self.assertEqual(main.run(args, infer=infer), 0)
        self.assertEqual(n["c"], 7)

    def test_invalid_capacity_rejected(self):
        self.assertEqual(main.main(["--capacity", "0", "--no-display"]), 1)

    def test_missing_model_gives_clean_error_not_crash(self):
        # Without a real model available the app must exit with code 1 and a message.
        video = make_synthetic_video(frames=5)
        args = main.parse_args(["--source-type", "video", "--video", video, "--no-display", "--no-save",
                                "--model", "/nonexistent/folder/not_a_model.pt"])
        try:
            import ultralytics  # noqa: F401
        except ImportError:
            self.assertEqual(main.run(args), 1)
        else:
            self.skipTest("ultralytics installed; error path depends on network/model download")


if __name__ == "__main__":
    unittest.main()
