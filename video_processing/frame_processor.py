"""
Frame processing: validate, skip and resize frames before they reach YOLO11.

How a frame travels:
    VideoSource.read()  ->  raw BGR frame (numpy array, height x width x 3)
    FrameProcessor.process(frame)  ->  checked + (maybe) resized frame, or None
    detector / tracker  ->  receives that same array and runs the neural network
"""
import logging
from typing import Optional

import cv2
import numpy as np

logger = logging.getLogger(__name__)


class FrameProcessor:
    def __init__(self, target_width: int = 960, frame_skip: int = 1):
        """
        target_width: frames wider than this are shrunk (aspect ratio kept); 0 = never resize
        frame_skip  : process every Nth frame (1 = every frame)
        """
        if frame_skip < 1:
            raise ValueError("frame_skip must be 1 or more")
        if target_width < 0:
            raise ValueError("target_width cannot be negative")
        self.target_width = target_width
        self.frame_skip = frame_skip

        self.frame_count = 0       # every frame handed to process()
        self.processed_count = 0   # frames returned for detection
        self.skipped_count = 0     # frames dropped because of frame_skip
        self.invalid_count = 0     # empty / broken frames

    @staticmethod
    def is_valid(frame) -> bool:
        """A usable frame is a non-empty uint8 image with 3 (BGR) or 4 (BGRA) channels."""
        return (
            isinstance(frame, np.ndarray)
            and frame.size > 0
            and frame.ndim == 3
            and frame.shape[2] in (3, 4)
            and frame.shape[0] > 1
            and frame.shape[1] > 1
        )

    def process(self, frame) -> Optional[np.ndarray]:
        """
        Returns the frame ready for detection, or None if it must not be processed
        (invalid frame, or dropped by frame skipping). Check the counters to see which.
        """
        self.frame_count += 1

        if not self.is_valid(frame):
            self.invalid_count += 1
            logger.warning("Invalid frame #%d ignored.", self.frame_count)
            return None

        # frame 1 is always processed, then every `frame_skip`-th frame after it
        if (self.frame_count - 1) % self.frame_skip != 0:
            self.skipped_count += 1
            return None

        if frame.shape[2] == 4:
            frame = cv2.cvtColor(frame, cv2.COLOR_BGRA2BGR)

        frame = self._resize(frame)
        self.processed_count += 1
        return frame

    def _resize(self, frame: np.ndarray) -> np.ndarray:
        height, width = frame.shape[:2]
        if self.target_width == 0 or width <= self.target_width:
            return frame
        scale = self.target_width / width
        new_size = (self.target_width, max(1, int(round(height * scale))))
        return cv2.resize(frame, new_size, interpolation=cv2.INTER_AREA)

    def reset(self) -> None:
        self.frame_count = self.processed_count = self.skipped_count = self.invalid_count = 0
