"""
Central configuration for the Library Seat Occupancy Monitoring project.

Change values here (or override some of them from the command line, see
`python main.py --help`). Nothing else in the project needs to be edited to
switch between webcam, prerecorded video and an RTSP CCTV camera.
"""
import os
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent

# --------------------------------------------------------------------------
# 1. VIDEO SOURCE
# --------------------------------------------------------------------------
# "video"  -> prerecorded file (default, no hardware needed)
# "webcam" -> laptop / USB camera
# "rtsp"   -> CCTV / IP camera
SOURCE_TYPE = "webcam"

WEBCAM_INDEX = 0                                           # 0 = first camera
VIDEO_PATH = BASE_DIR / "sample_videos" / "library_test.mp4"
# Prefer setting the RTSP_URL environment variable so the camera password is
# not stored in the source code.
RTSP_URL = os.getenv("RTSP_URL", "rtsp://username:password@192.168.1.100:554/stream1")

LOOP_VIDEO = False                  # restart a prerecorded video when it ends

# Reconnection (webcam / RTSP only)
RECONNECT_DELAY_SECONDS = 5.0       # wait between reconnect attempts
MAX_RECONNECT_ATTEMPTS = 10         # give up after this many attempts
MAX_CONSECUTIVE_READ_FAILURES = 30  # bad frames in a row before reconnecting

# --------------------------------------------------------------------------
# 2. FRAME PROCESSING
# --------------------------------------------------------------------------
FRAME_WIDTH = 960      # frames wider than this are shrunk (aspect kept). 0 = never resize
FRAME_SKIP = 2         # process every Nth frame (1 = every frame). Higher = faster

# --------------------------------------------------------------------------
# 3. YOLO11 DETECTION
# --------------------------------------------------------------------------
MODEL_PATH = BASE_DIR / "models" / "yolo11n.pt"   # yolo11n (fastest) ... yolo11x (most accurate)
PERSON_CLASS_ID = 0                               # COCO class 0 = "person"
CONFIDENCE_THRESHOLD = 0.35                       # ignore detections below this score
IOU_THRESHOLD = 0.5                               # overlap threshold for removing duplicate boxes
IMAGE_SIZE = 640                                  # inference size
DEVICE = "cpu"                                    # "auto", "cpu", "cuda" or "cuda:0"

# --------------------------------------------------------------------------
# 4. BoT-SORT TRACKING
# --------------------------------------------------------------------------
TRACKER_CONFIG = BASE_DIR / "tracking" / "botsort_library.yaml"

# --------------------------------------------------------------------------
# 5. OCCUPANCY
# --------------------------------------------------------------------------
TOTAL_SEATS = 200               # total seating capacity of the reading room
GRACE_PERIOD_SECONDS = 5.0      # keep counting a person this long after they vanish

# --------------------------------------------------------------------------
# 6. OUTPUT / DISPLAY
# --------------------------------------------------------------------------
SHOW_DISPLAY = True
SAVE_OUTPUT = True
OUTPUT_DIR = BASE_DIR / "output"
OUTPUT_VIDEO_NAME = "detection_output.mp4"
WINDOW_NAME = "Library Seat Occupancy Monitoring"
CONSOLE_LOG_INTERVAL = 30       # print statistics every N processed frames


def validate() -> None:
    """Raise ValueError if a setting is obviously wrong."""
    if SOURCE_TYPE not in ("video", "webcam", "rtsp"):
        raise ValueError(f"SOURCE_TYPE must be 'video', 'webcam' or 'rtsp', got {SOURCE_TYPE!r}")
    if TOTAL_SEATS <= 0:
        raise ValueError("TOTAL_SEATS must be greater than 0")
    if FRAME_SKIP < 1:
        raise ValueError("FRAME_SKIP must be 1 or more")
    if not 0.0 < CONFIDENCE_THRESHOLD < 1.0:
        raise ValueError("CONFIDENCE_THRESHOLD must be between 0 and 1")
    if GRACE_PERIOD_SECONDS < 0:
        raise ValueError("GRACE_PERIOD_SECONDS cannot be negative")
