"""Tests for VideoSource (video file reading, errors, reconnection) - no camera needed."""
import unittest

from tests.helpers import FakeCapture, make_synthetic_video
from video_acquisition.camera import CameraError, VideoSource, _hide_password


class TestVideoFile(unittest.TestCase):
    def test_reads_all_frames_then_finishes(self):
        path = make_synthetic_video(frames=30)
        src = VideoSource("video", path)
        self.assertTrue(src.connect())
        count = 0
        while True:
            ok, frame = src.read()
            if not ok:
                break
            self.assertEqual(frame.shape, (240, 320, 3))
            count += 1
        self.assertEqual(count, 30)
        self.assertTrue(src.finished)
        self.assertEqual(src.frames_read, 30)
        self.assertEqual(src.total_frames, 30)
        self.assertAlmostEqual(src.fps, 10.0, delta=0.5)
        self.assertEqual(src.frame_size, (320, 240))
        src.release()

    def test_loop_video(self):
        path = make_synthetic_video(frames=5)
        src = VideoSource("video", path, loop_video=True)
        src.connect()
        got = sum(1 for _ in range(12) if src.read()[0])
        self.assertEqual(got, 12)
        self.assertFalse(src.finished)

    def test_missing_file_raises_clear_error(self):
        src = VideoSource("video", "does_not_exist.mp4")
        with self.assertRaises(CameraError):
            src.connect()


class TestSourceValidation(unittest.TestCase):
    def test_bad_type(self):
        with self.assertRaises(CameraError):
            VideoSource("usb", 0)

    def test_rtsp_requires_url(self):
        with self.assertRaises(CameraError):
            VideoSource("rtsp", "192.168.1.5/stream")

    def test_webcam_needs_integer_index(self):
        with self.assertRaises(CameraError):
            VideoSource("webcam", "front")
        self.assertEqual(VideoSource("webcam", "1").source, 1)

    def test_password_hidden_in_logs(self):
        self.assertEqual(_hide_password("rtsp://admin:secret@10.0.0.5:554/s1"), "rtsp://admin:****@10.0.0.5:554/s1")


class TestReconnection(unittest.TestCase):
    def test_retries_until_camera_available(self):
        attempts = []

        def factory(target):
            attempts.append(target)
            return FakeCapture(opened=len(attempts) >= 3)   # fails twice, then works

        sleeps = []
        src = VideoSource("rtsp", "rtsp://x/y", max_reconnect_attempts=5, capture_factory=factory,
                          sleep_func=sleeps.append, reconnect_delay=2)
        self.assertTrue(src.connect())
        self.assertEqual(len(attempts), 3)
        self.assertEqual(sleeps, [2, 2])

    def test_gives_up_after_max_attempts(self):
        src = VideoSource("rtsp", "rtsp://x/y", max_reconnect_attempts=3,
                          capture_factory=lambda t: FakeCapture(opened=False), sleep_func=lambda s: None)
        self.assertFalse(src.connect())
        self.assertTrue(src.finished)
        self.assertEqual(src.read(), (False, None))

    def test_reconnects_after_stream_drops(self):
        caps = []

        def factory(target):
            cap = FakeCapture(opened=True, frames=2)        # each connection delivers 2 frames then dies
            caps.append(cap)
            return cap

        src = VideoSource("rtsp", "rtsp://x/y", max_consecutive_failures=3,
                          capture_factory=factory, sleep_func=lambda s: None)
        src.connect()
        good = 0
        for _ in range(12):
            ok, _ = src.read()
            good += ok
        self.assertGreaterEqual(src.reconnect_count, 1)
        self.assertGreater(good, 2)                         # frames kept flowing after the reconnect
        self.assertTrue(caps[0].released)
        self.assertFalse(src.finished)


if __name__ == "__main__":
    unittest.main()
