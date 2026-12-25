"""
REAL-MODEL tests: YOLO11 person detection, BoT-SORT tracking and the complete main.py run.

They need:   pip install -r requirements.txt   (ultralytics + torch)
             models/yolo11n.pt  (downloaded automatically on first use if internet is available)
             a real video with people at sample_videos/library_test.mp4
If any of these is missing the tests are SKIPPED (not passed) with the reason shown.
"""
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import cv2

import config

ROOT = Path(__file__).resolve().parent.parent
VIDEO = config.VIDEO_PATH

try:
    import ultralytics  # noqa: F401
    HAVE_ULTRALYTICS = True
except ImportError:
    HAVE_ULTRALYTICS = False

SKIP_REASON = None
if not HAVE_ULTRALYTICS:
    SKIP_REASON = "ultralytics is not installed"
elif not Path(VIDEO).is_file():
    SKIP_REASON = f"no test video at {VIDEO}"


def first_frames(n):
    cap = cv2.VideoCapture(str(VIDEO))
    frames = []
    while len(frames) < n:
        ok, f = cap.read()
        if not ok:
            break
        frames.append(f)
    cap.release()
    return frames


@unittest.skipIf(SKIP_REASON, SKIP_REASON)
class TestRealModel(unittest.TestCase):
    def test_yolo11_detection_runs_on_real_frames(self):
        from detection.person_detector import PersonDetector
        det = PersonDetector(config.MODEL_PATH, config.CONFIDENCE_THRESHOLD, config.IOU_THRESHOLD,
                             config.IMAGE_SIZE, "cpu")
        frames = first_frames(5)
        self.assertTrue(frames)
        for f in frames:
            h, w = f.shape[:2]
            for d in det.detect(f):
                self.assertGreaterEqual(d.confidence, config.CONFIDENCE_THRESHOLD)
                self.assertTrue(0 <= d.x1 < d.x2 <= w + 1 and 0 <= d.y1 < d.y2 <= h + 1)
                self.assertIsNone(d.track_id)

    def test_botsort_tracking_assigns_ids(self):
        from tracking.person_tracker import PersonTracker
        trk = PersonTracker(config.MODEL_PATH, config.TRACKER_CONFIG, config.CONFIDENCE_THRESHOLD,
                            config.IOU_THRESHOLD, config.IMAGE_SIZE, "cpu")
        all_ids = []
        for f in first_frames(30):
            dets = trk.track(f)
            ids = [d.track_id for d in dets if d.track_id is not None]
            self.assertEqual(len(ids), len(set(ids)), "same ID twice in one frame")
            all_ids.append(ids)
        self.assertTrue(any(all_ids), "no person was tracked - is there a person in the test video?")

    def test_main_end_to_end(self):
        out = os.path.join(tempfile.mkdtemp(), "e2e.mp4")
        proc = subprocess.run(
            [sys.executable, "main.py", "--source-type", "video", "--no-display", "--device", "cpu", "--max-frames", "20",
             "--output", out], cwd=ROOT, capture_output=True, text=True, timeout=900)
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertTrue(os.path.getsize(out) > 0)
        self.assertIn("SUMMARY", proc.stdout)


if __name__ == "__main__":
    unittest.main()
