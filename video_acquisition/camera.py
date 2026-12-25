"""
Video acquisition: webcam, prerecorded video file, or RTSP CCTV/IP camera.

`VideoSource.read()` always returns a pair `(ok, frame)`:

    ok == True   -> `frame` is a valid BGR image
    ok == False  -> no frame this time.  Check `source.finished`:
                      finished == False -> temporary problem, just call read() again
                      finished == True  -> the video ended (or the camera could not be
                                           reconnected), stop the loop
"""
import logging
import os
import time
from pathlib import Path
from typing import Callable, Optional, Tuple, Union

import cv2
import numpy as np

logger = logging.getLogger(__name__)

SOURCE_WEBCAM = "webcam"
SOURCE_VIDEO = "video"
SOURCE_RTSP = "rtsp"
VALID_SOURCE_TYPES = (SOURCE_WEBCAM, SOURCE_VIDEO, SOURCE_RTSP)
_STREAM_PREFIXES = ("rtsp://", "rtsps://", "http://", "https://")


class CameraError(RuntimeError):
    """Raised when a video source cannot be used (bad path, bad URL, ...)."""


class VideoSource:
    def __init__(
        self,
        source_type: str,
        source: Union[str, int, Path],
        reconnect_delay: float = 5.0,
        max_reconnect_attempts: int = 10,
        max_consecutive_failures: int = 30,
        loop_video: bool = False,
        capture_factory: Optional[Callable] = None,
        sleep_func: Callable[[float], None] = time.sleep,
    ):
        """
        source_type    : "webcam", "video" or "rtsp"
        source         : webcam index, video file path, or RTSP URL
        capture_factory: only for tests - a function(target) returning a cv2.VideoCapture-like object
        """
        if source_type not in VALID_SOURCE_TYPES:
            raise CameraError(f"Unknown source type {source_type!r}. Use one of {VALID_SOURCE_TYPES}")
        if source_type == SOURCE_RTSP and not str(source).lower().startswith(_STREAM_PREFIXES):
            raise CameraError(f"RTSP source must start with rtsp://  (got {source!r})")
        if source_type == SOURCE_WEBCAM:
            try:
                source = int(source)
            except (TypeError, ValueError):
                raise CameraError(f"Webcam source must be a camera index such as 0 (got {source!r})")

        self.source_type = source_type
        self.source = source
        self.reconnect_delay = reconnect_delay
        self.max_reconnect_attempts = max_reconnect_attempts
        self.max_consecutive_failures = max_consecutive_failures
        self.loop_video = loop_video
        self._capture_factory = capture_factory or self._default_capture_factory
        self._sleep = sleep_func

        self._cap = None
        self._consecutive_failures = 0
        self.finished = False
        self.frames_read = 0       # valid frames delivered so far
        self.reconnect_count = 0   # how many times we reconnected

    # ------------------------------------------------------------------ open
    @property
    def is_live(self) -> bool:
        """True for webcam / RTSP (real-time sources), False for a video file."""
        return self.source_type != SOURCE_VIDEO

    def _target(self):
        if self.source_type == SOURCE_VIDEO:
            return str(self.source)
        return self.source  # int for webcam, URL string for RTSP

    def _default_capture_factory(self, target):
        if self.source_type == SOURCE_RTSP:
            # TCP is more reliable than UDP on most networks (fewer broken frames).
            os.environ.setdefault("OPENCV_FFMPEG_CAPTURE_OPTIONS", "rtsp_transport;tcp")
            return cv2.VideoCapture(target, cv2.CAP_FFMPEG)
        return cv2.VideoCapture(target)

    def open(self) -> bool:
        """Try to open the source once. Returns True on success."""
        self.release()
        if self.source_type == SOURCE_VIDEO and not Path(self.source).is_file():
            raise CameraError(f"Video file not found: {self.source}")

        cap = self._capture_factory(self._target())
        if cap is not None and cap.isOpened():
            self._cap = cap
            self._consecutive_failures = 0
            try:  # keep latency low on live streams; not all backends support this
                cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
            except Exception:
                pass
            logger.info("Opened %s source: %s", self.source_type, self._describe())
            return True
        if cap is not None:
            cap.release()
        return False

    def connect(self) -> bool:
        """
        Open the source. Live sources are retried up to `max_reconnect_attempts`
        times; a video file is tried once.
        """
        attempts = self.max_reconnect_attempts if self.is_live else 1
        for attempt in range(1, attempts + 1):
            if self.open():
                self.finished = False
                return True
            if attempt < attempts:
                logger.warning("Could not open %s (attempt %d/%d). Retrying in %.1fs...",
                               self._describe(), attempt, attempts, self.reconnect_delay)
                self._sleep(self.reconnect_delay)
        logger.error("Could not open video source: %s", self._describe())
        self.finished = True
        return False

    def _reconnect(self) -> bool:
        self.reconnect_count += 1
        logger.warning("Connection lost. Reconnecting to %s ...", self._describe())
        self.release()
        return self.connect()

    # ------------------------------------------------------------------ read
    def read(self) -> Tuple[bool, Optional[np.ndarray]]:
        if self.finished:
            return False, None
        if self._cap is None and not self._reconnect():
            return False, None

        try:
            ok, frame = self._cap.read()
        except cv2.error as exc:
            logger.warning("OpenCV error while reading: %s", exc)
            ok, frame = False, None

        if ok and frame is not None and frame.size > 0:
            self._consecutive_failures = 0
            self.frames_read += 1
            return True, frame

        # ---- no valid frame
        if self.source_type == SOURCE_VIDEO:
            if self.loop_video:
                self._cap.set(cv2.CAP_PROP_POS_FRAMES, 0)
                ok, frame = self._cap.read()
                if ok and frame is not None and frame.size > 0:
                    self.frames_read += 1
                    return True, frame
            self.finished = True
            logger.info("End of video reached after %d frames.", self.frames_read)
            return False, None

        self._consecutive_failures += 1
        if self._consecutive_failures >= self.max_consecutive_failures:
            self._reconnect()   # sets self.finished if every attempt fails
        return False, None

    # ------------------------------------------------------------ properties
    @property
    def fps(self) -> float:
        """Frames per second reported by the source (30 if it does not say)."""
        if self._cap is None:
            return 30.0
        value = self._cap.get(cv2.CAP_PROP_FPS)
        if value is None or value != value or value < 1 or value > 240:   # nan / 0 / nonsense
            return 30.0
        return float(value)

    @property
    def frame_size(self) -> Tuple[int, int]:
        """(width, height) reported by the source, or (0, 0) if unknown."""
        if self._cap is None:
            return (0, 0)
        return (int(self._cap.get(cv2.CAP_PROP_FRAME_WIDTH)), int(self._cap.get(cv2.CAP_PROP_FRAME_HEIGHT)))

    @property
    def total_frames(self) -> int:
        """Number of frames in a video file (0 for live sources / unknown)."""
        if self._cap is None or self.is_live:
            return 0
        return max(0, int(self._cap.get(cv2.CAP_PROP_FRAME_COUNT)))

    # --------------------------------------------------------------- cleanup
    def release(self) -> None:
        if self._cap is not None:
            try:
                self._cap.release()
            finally:
                self._cap = None

    def _describe(self) -> str:
        if self.source_type == SOURCE_RTSP:
            return _hide_password(str(self.source))
        return str(self.source)

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.release()


def _hide_password(url: str) -> str:
    """rtsp://user:secret@host/x  ->  rtsp://user:****@host/x  (safe for logs)."""
    if "@" in url and "://" in url:
        scheme, rest = url.split("://", 1)
        creds, host = rest.rsplit("@", 1)
        if ":" in creds:
            creds = creds.split(":", 1)[0] + ":****"
        return f"{scheme}://{creds}@{host}"
    return url
