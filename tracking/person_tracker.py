"""
Person tracking with BoT-SORT, using the tracker built into Ultralytics.

Detection and tracking in one call: `model.track()` runs YOLO11 on the frame and
then feeds the person boxes to BoT-SORT, which matches them with the people from
earlier frames (Kalman-filter motion prediction + IoU matching + camera-motion
compensation) and returns the same ID for the same person. `persist=True` keeps
the tracker's memory between calls - without it every frame would start from zero.
"""
import logging
from typing import Dict, List

import numpy as np

from detection.person_detector import (Detection, load_yolo_model, resolve_device,
                                       results_to_detections)

logger = logging.getLogger(__name__)


def deduplicate_by_track_id(detections: List[Detection]) -> List[Detection]:
    """
    Keep one box per track ID (the most confident one) so a person can never be
    counted twice in the same frame. Detections without an ID are all kept.
    """
    best: Dict[int, Detection] = {}
    untracked: List[Detection] = []
    for det in detections:
        if det.track_id is None:
            untracked.append(det)
        elif det.track_id not in best or det.confidence > best[det.track_id].confidence:
            best[det.track_id] = det
    return list(best.values()) + untracked


class PersonTracker:
    def __init__(self, model_path, tracker_config, confidence: float = 0.35, iou: float = 0.5,
                 image_size: int = 640, device: str = "auto", person_class_id: int = 0):
        self.tracker_config = str(tracker_config)
        self.confidence = confidence
        self.iou = iou
        self.image_size = image_size
        self.device = resolve_device(device)
        self.person_class_id = person_class_id
        self.model = load_yolo_model(model_path)
        logger.info("YOLO11 + BoT-SORT ready (tracker config: %s, device: %s)", self.tracker_config, self.device)

    def track(self, frame: np.ndarray) -> List[Detection]:
        """Detect people in `frame` and return them with BoT-SORT track IDs."""
        results = self.model.track(
            frame,
            persist=True,                   # remember people between frames
            tracker=self.tracker_config,    # BoT-SORT settings (tracking/botsort_library.yaml)
            classes=[self.person_class_id],
            conf=self.confidence,
            iou=self.iou,
            imgsz=self.image_size,
            device=self.device,
            verbose=False,
        )
        detections = results_to_detections(results[0], self.person_class_id, self.confidence)
        return deduplicate_by_track_id(detections)
