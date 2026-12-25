"""
YOLO11 person detection (Ultralytics, pretrained COCO weights).

Only the COCO class 0 ("person") is kept. Every detection is real model output.
"""
import logging
from dataclasses import dataclass
from pathlib import Path
from typing import List, Optional, Tuple

import numpy as np

logger = logging.getLogger(__name__)


@dataclass
class Detection:
    """One detected person in one frame. `track_id` is None unless a tracker set it."""
    x1: float
    y1: float
    x2: float
    y2: float
    confidence: float
    track_id: Optional[int] = None

    @property
    def center(self) -> Tuple[float, float]:
        return ((self.x1 + self.x2) / 2, (self.y1 + self.y2) / 2)


def _to_numpy(value) -> np.ndarray:
    """Ultralytics returns torch tensors; convert to numpy (also accepts plain arrays)."""
    if hasattr(value, "cpu"):
        value = value.cpu().numpy()
    return np.asarray(value)


def resolve_device(device: str = "auto") -> str:
    """'auto' -> 'cuda:0' if an NVIDIA GPU is usable, otherwise 'cpu'."""
    if device != "auto":
        return device
    try:
        import torch
        return "cuda:0" if torch.cuda.is_available() else "cpu"
    except ImportError:
        return "cpu"


def load_yolo_model(model_path):
    """
    Load YOLO11 weights. If the file does not exist and its name is an official
    Ultralytics weight (e.g. yolo11n.pt), Ultralytics downloads it (needs internet).
    """
    try:
        from ultralytics import YOLO
    except ImportError as exc:
        raise ImportError(
            "The 'ultralytics' package is not installed. Run: pip install -r requirements.txt"
        ) from exc

    model_path = Path(model_path)
    if not model_path.exists():
        logger.info("%s not found - Ultralytics will try to download it.", model_path)
        model_path.parent.mkdir(parents=True, exist_ok=True)
    return YOLO(str(model_path))


def results_to_detections(result, person_class_id: int = 0, min_confidence: float = 0.0) -> List[Detection]:
    """
    Convert one Ultralytics `Results` object into a list of `Detection`s (persons only).
    Works for both predict() results and track() results (track() adds `boxes.id`).
    """
    boxes = getattr(result, "boxes", None)
    if boxes is None:
        return []
    xyxy = _to_numpy(boxes.xyxy)
    if xyxy.size == 0:
        return []
    xyxy = xyxy.reshape(-1, 4)
    conf = _to_numpy(boxes.conf).reshape(-1)
    cls = _to_numpy(boxes.cls).reshape(-1).astype(int)
    ids = None if getattr(boxes, "id", None) is None else _to_numpy(boxes.id).reshape(-1).astype(int)

    detections = []
    for i in range(xyxy.shape[0]):
        if cls[i] != person_class_id or conf[i] < min_confidence:
            continue
        x1, y1, x2, y2 = (float(v) for v in xyxy[i])
        detections.append(Detection(x1, y1, x2, y2, float(conf[i]),
                                    None if ids is None else int(ids[i])))
    return detections


class PersonDetector:
    """Detects people in a single frame (no tracking, no IDs)."""

    def __init__(self, model_path, confidence: float = 0.35, iou: float = 0.5,
                 image_size: int = 640, device: str = "auto", person_class_id: int = 0):
        self.model_path = model_path
        self.confidence = confidence
        self.iou = iou
        self.image_size = image_size
        self.device = resolve_device(device)
        self.person_class_id = person_class_id
        self.model = load_yolo_model(model_path)
        logger.info("YOLO11 loaded from %s on device '%s'", model_path, self.device)

    def detect(self, frame: np.ndarray) -> List[Detection]:
        results = self.model.predict(
            frame,
            classes=[self.person_class_id],   # only "person"
            conf=self.confidence,
            iou=self.iou,
            imgsz=self.image_size,
            device=self.device,
            verbose=False,
        )
        return results_to_detections(results[0], self.person_class_id, self.confidence)
