"""Drawing helpers: bounding boxes, track IDs and the occupancy information panel."""
from typing import Iterable, Optional

import cv2
import numpy as np

_FONT = cv2.FONT_HERSHEY_SIMPLEX


def _id_color(track_id: Optional[int]):
    """Same ID -> same colour on every frame (BGR)."""
    if track_id is None:
        return (0, 200, 255)
    palette = [(0, 255, 0), (255, 128, 0), (255, 0, 255), (0, 255, 255), (255, 255, 0),
               (128, 0, 255), (0, 128, 255), (255, 0, 128), (128, 255, 0), (0, 255, 128)]
    return palette[int(track_id) % len(palette)]


def draw_detections(frame: np.ndarray, detections: Iterable, show_ids: bool = True) -> np.ndarray:
    """Draw a box + label ("ID 7  0.88" or just "0.88") for every detection. Modifies `frame`."""
    for det in detections:
        x1, y1, x2, y2 = (int(round(v)) for v in (det.x1, det.y1, det.x2, det.y2))
        color = _id_color(det.track_id if show_ids else None)
        cv2.rectangle(frame, (x1, y1), (x2, y2), color, 2)

        if show_ids and det.track_id is not None:
            label = f"ID {det.track_id}  {det.confidence:.2f}"
        else:
            label = f"person {det.confidence:.2f}"
        (tw, th), baseline = cv2.getTextSize(label, _FONT, 0.5, 1)
        top = max(y1 - th - baseline - 4, 0)
        cv2.rectangle(frame, (x1, top), (x1 + tw + 6, top + th + baseline + 4), color, -1)
        cv2.putText(frame, label, (x1 + 3, top + th + 1), _FONT, 0.5, (0, 0, 0), 1, cv2.LINE_AA)
    return frame


def draw_occupancy_panel(frame: np.ndarray, stats, people_in_frame: int, fps: Optional[float] = None) -> np.ndarray:
    """Semi-transparent information panel in the top-left corner. Modifies `frame`."""
    lines = [
        ("People in frame", f"{people_in_frame}"),
        ("Total seats", f"{stats.total_seats}"),
        ("Occupied (est.)", f"{stats.occupied_seats}"),
        ("Available (est.)", f"{stats.available_seats}"),
        ("Occupancy", f"{stats.occupancy_percentage:.1f}%"),
    ]
    panel_w, line_h, pad = 290, 24, 10
    panel_h = pad * 2 + 26 + line_h * len(lines) + 22
    h, w = frame.shape[:2]
    panel_w = min(panel_w, w)
    panel_h = min(panel_h, h)

    roi = frame[0:panel_h, 0:panel_w]
    dark = np.zeros_like(roi)
    cv2.addWeighted(dark, 0.6, roi, 0.4, 0, roi)

    y = pad + 16
    cv2.putText(frame, "LIBRARY OCCUPANCY", (pad, y), _FONT, 0.6, (255, 255, 255), 2, cv2.LINE_AA)
    y += 10
    for name, value in lines:
        y += line_h
        cv2.putText(frame, f"{name}:", (pad, y), _FONT, 0.55, (210, 210, 210), 1, cv2.LINE_AA)
        cv2.putText(frame, value, (pad + 175, y), _FONT, 0.6, (255, 255, 255), 2, cv2.LINE_AA)

    # occupancy bar (green -> orange -> red)
    pct = stats.occupancy_percentage
    bar_color = (0, 200, 0) if pct < 60 else (0, 165, 255) if pct < 85 else (0, 0, 230)
    bx1, bx2, by = pad, panel_w - pad, y + 12
    cv2.rectangle(frame, (bx1, by), (bx2, by + 10), (90, 90, 90), -1)
    cv2.rectangle(frame, (bx1, by), (bx1 + int((bx2 - bx1) * min(pct, 100) / 100), by + 10), bar_color, -1)

    if fps is not None:
        cv2.putText(frame, f"FPS {fps:.1f}", (w - 110, 25), _FONT, 0.6, (0, 255, 255), 2, cv2.LINE_AA)
    if getattr(stats, "over_capacity", False):
        cv2.putText(frame, "OVER CAPACITY", (pad, by + 32), _FONT, 0.55, (0, 0, 255), 2, cv2.LINE_AA)
    return frame
