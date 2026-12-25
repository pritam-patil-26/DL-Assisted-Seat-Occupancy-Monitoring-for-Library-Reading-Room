"""Shared test helpers."""
import os
import tempfile

import cv2
import numpy as np


def make_synthetic_video(path=None, frames=30, fps=10, size=(320, 240)):
    """
    Creates a small video with a moving white rectangle.
    It contains NO real people - it is only for testing video reading, frame
    processing and the main loop. Real detection needs a real video with people.
    """
    if path is None:
        path = os.path.join(tempfile.mkdtemp(), "synthetic.mp4")
    w, h = size
    writer = cv2.VideoWriter(str(path), cv2.VideoWriter_fourcc(*"mp4v"), fps, size)
    for i in range(frames):
        img = np.full((h, w, 3), 40, np.uint8)
        x = 10 + i * 5
        cv2.rectangle(img, (x, 60), (x + 40, 160), (255, 255, 255), -1)
        writer.write(img)
    writer.release()
    return str(path)


class FakeCapture:
    """Imitates cv2.VideoCapture so reconnect logic can be tested without a camera."""

    def __init__(self, opened=True, frames=3, fail_after=None):
        self._opened = opened
        self._frames_left = frames
        self.released = False

    def isOpened(self):
        return self._opened

    def read(self):
        if self._frames_left > 0:
            self._frames_left -= 1
            return True, np.zeros((48, 64, 3), np.uint8)
        return False, None

    def get(self, prop):
        return 0.0

    def set(self, prop, value):
        return True

    def release(self):
        self.released = True
