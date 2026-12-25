"""Saves the annotated frames to a video file."""
import logging
from pathlib import Path
from typing import Optional

import cv2

logger = logging.getLogger(__name__)


class OutputWriter:
    """Opens the video file lazily, using the size of the first frame it receives."""

    def __init__(self, path, fps: float):
        self.path = Path(path)
        self.fps = max(1.0, float(fps))
        self._writer: Optional[cv2.VideoWriter] = None
        self.frames_written = 0

    def write(self, frame) -> None:
        if self._writer is None:
            self.path.parent.mkdir(parents=True, exist_ok=True)
            h, w = frame.shape[:2]
            self._writer = cv2.VideoWriter(str(self.path), cv2.VideoWriter_fourcc(*"mp4v"), self.fps, (w, h))
            if not self._writer.isOpened():
                self._writer = None
                raise IOError(f"Could not create output video: {self.path}")
            logger.info("Saving output video to %s", self.path)
        self._writer.write(frame)
        self.frames_written += 1

    def release(self) -> None:
        if self._writer is not None:
            self._writer.release()
            self._writer = None
