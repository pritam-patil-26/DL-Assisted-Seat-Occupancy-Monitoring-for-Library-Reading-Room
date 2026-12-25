"""
Library Seat Occupancy Monitoring - main application (first 40%: detection + tracking + occupancy)

Pipeline:
  video source -> frame extraction -> frame processing -> YOLO11 person detection
  -> BoT-SORT tracking -> people count -> occupancy calculation -> display / save

Examples:
  python main.py                                   # uses settings in config.py
  python main.py --source-type webcam
  python main.py --source-type video --video sample_videos/library_test.mp4
  python main.py --source-type rtsp --rtsp "rtsp://user:pass@192.168.1.10:554/stream1"
  python main.py --no-display --max-frames 100     # headless quick test

Keys in the video window:  q or ESC = quit   p = pause/resume   s = save snapshot
"""
import argparse
import logging
import sys
import time
from pathlib import Path

import cv2

import config
from occupancy.occupancy_calculator import OccupancyCalculator
from video_acquisition.camera import CameraError, VideoSource
from video_processing.frame_processor import FrameProcessor
from video_processing.output_writer import OutputWriter
from video_processing.overlay import draw_detections, draw_occupancy_panel

logger = logging.getLogger("main")


def parse_args(argv=None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Library seat occupancy monitoring (YOLO11 + BoT-SORT)")
    p.add_argument("--source-type", choices=["video", "webcam", "rtsp"], default=config.SOURCE_TYPE)
    p.add_argument("--video", default=str(config.VIDEO_PATH), help="video file path (source-type video)")
    p.add_argument("--webcam-index", type=int, default=config.WEBCAM_INDEX)
    p.add_argument("--rtsp", default=config.RTSP_URL, help="RTSP URL (source-type rtsp)")
    p.add_argument("--capacity", type=int, default=config.TOTAL_SEATS, help="total seating capacity")
    p.add_argument("--grace", type=float, default=config.GRACE_PERIOD_SECONDS, help="grace period in seconds")
    p.add_argument("--model", default=str(config.MODEL_PATH), help="YOLO11 weights file")
    p.add_argument("--conf", type=float, default=config.CONFIDENCE_THRESHOLD, help="confidence threshold")
    p.add_argument("--device", default=config.DEVICE, help="auto, cpu, cuda, cuda:0")
    p.add_argument("--frame-skip", type=int, default=config.FRAME_SKIP)
    p.add_argument("--width", type=int, default=config.FRAME_WIDTH, help="max frame width (0 = no resize)")
    p.add_argument("--mode", choices=["track", "detect"], default="track",
                   help="track = YOLO11 + BoT-SORT (default); detect = YOLO11 only")
    p.add_argument("--loop", action="store_true", default=config.LOOP_VIDEO, help="loop a prerecorded video")
    p.add_argument("--no-display", action="store_true", help="do not open a video window")
    p.add_argument("--no-save", action="store_true", help="do not save the output video")
    p.add_argument("--output", default=str(config.OUTPUT_DIR / config.OUTPUT_VIDEO_NAME))
    p.add_argument("--max-frames", type=int, default=0, help="stop after N processed frames (0 = no limit)")
    p.add_argument("--sync-db", action="store_true",
                   help="sync occupancy updates to MySQL in a non-blocking background thread")
    return p.parse_args(argv)


def build_source(args) -> VideoSource:
    if args.source_type == "video":
        source = args.video
    elif args.source_type == "webcam":
        source = args.webcam_index
    else:
        source = args.rtsp
    return VideoSource(
        args.source_type, source,
        reconnect_delay=config.RECONNECT_DELAY_SECONDS,
        max_reconnect_attempts=config.MAX_RECONNECT_ATTEMPTS,
        max_consecutive_failures=config.MAX_CONSECUTIVE_READ_FAILURES,
        loop_video=args.loop,
    )


def build_engine(args):
    """Create the real YOLO11 detector or YOLO11 + BoT-SORT tracker."""
    if args.mode == "track":
        from tracking.person_tracker import PersonTracker
        engine = PersonTracker(args.model, config.TRACKER_CONFIG, args.conf, config.IOU_THRESHOLD,
                               config.IMAGE_SIZE, args.device, config.PERSON_CLASS_ID)
        return engine, engine.track
    from detection.person_detector import PersonDetector
    engine = PersonDetector(args.model, args.conf, config.IOU_THRESHOLD,
                            config.IMAGE_SIZE, args.device, config.PERSON_CLASS_ID)
    return engine, engine.detect


def build_sync_writer(args):
    """Create the background MySQL sync writer when --sync-db is enabled."""
    from backend.api_config import load_api_config
    from backend.occupancy_sync import OccupancySyncWriter
    from database.occupancy_repository import OccupancyRepository

    api_cfg = load_api_config()
    repo = OccupancyRepository(library_name=api_cfg.library_name)
    return OccupancySyncWriter(
        repository=repo,
        current_interval=api_cfg.sync_current_interval,
        history_interval=api_cfg.sync_history_interval,
        min_history_cooldown=api_cfg.sync_min_history_cooldown,
        initial_total_seats=args.capacity,
        initial_grace_period=args.grace,
    )


def run(args, infer=None, sync_writer=None) -> int:
    """
    Run the pipeline. Returns 0 on success, 1 on error.

    `infer` is only for automated tests: a function(frame) -> list of Detection that
    replaces the neural network so the loop can be tested without ultralytics.
    Normal use leaves it as None, which loads the real YOLO11 (+ BoT-SORT) model.
    """
    source = build_source(args)
    processor = FrameProcessor(args.width, args.frame_skip)
    calculator = OccupancyCalculator(args.capacity, args.grace)

    if infer is None:
        try:
            _, infer = build_engine(args)
        except Exception as exc:
            logger.error("Could not load the YOLO11 model: %s", exc)
            return 1

    try:
        if not source.connect():
            logger.error("Could not open the video source. Check config.py / command line options.")
            return 1
    except CameraError as exc:
        logger.error("%s", exc)
        return 1

    source_fps = source.fps
    writer = None if args.no_save else OutputWriter(args.output, source_fps / max(1, args.frame_skip))
    own_sync_writer = False
    if getattr(args, "sync_db", False) and sync_writer is None:
        try:
            sync_writer = build_sync_writer(args)
            own_sync_writer = True
        except Exception as exc:
            logger.warning("Could not initialize MySQL sync (continuing without DB sync): %s", exc)
    if sync_writer is not None:
        sync_writer.start()
    display = not args.no_display
    paused = False
    fps = None
    last_tick = time.perf_counter()
    max_people = 0
    stats = None
    started = time.perf_counter()

    logger.info("Started. Source=%s, mode=%s, capacity=%d, grace=%.1fs. Press q/ESC in the window to stop.",
                args.source_type, args.mode, args.capacity, args.grace)
    try:
        while True:
            if paused:
                key = cv2.waitKey(100) & 0xFF if display else -1
                if key in (ord("p"), ord("q"), 27):
                    paused = False
                    if key in (ord("q"), 27):
                        break
                continue

            ok, raw = source.read()
            if not ok:
                if source.finished:
                    break
                continue                      # temporary camera problem, try again

            frame = processor.process(raw)
            if frame is None:                 # skipped or invalid frame
                continue

            detections = infer(frame)         # YOLO11 (+ BoT-SORT) on the real frame

            # time axis for the grace period: video time for files, wall-clock for live cameras
            timestamp = time.monotonic() if source.is_live else source.frames_read / source_fps
            if args.mode == "track":
                ids = [d.track_id for d in detections if d.track_id is not None]
                untracked = sum(1 for d in detections if d.track_id is None)
                stats = calculator.update(ids, timestamp, untracked)
            else:
                stats = calculator.update_from_count(len(detections))
            max_people = max(max_people, stats.people_in_frame)
            if sync_writer is not None:
                sync_writer.submit(stats)

            now = time.perf_counter()
            inst = 1.0 / max(now - last_tick, 1e-6)
            fps = inst if fps is None else 0.9 * fps + 0.1 * inst
            last_tick = now

            draw_detections(frame, detections, show_ids=(args.mode == "track"))
            draw_occupancy_panel(frame, stats, stats.people_in_frame, fps)

            if writer is not None:
                writer.write(frame)

            if processor.processed_count % config.CONSOLE_LOG_INTERVAL == 1 or args.max_frames:
                logger.info("frame %d | in frame: %d | occupied: %d/%d | available: %d | %.1f%% | %.1f FPS",
                            processor.frame_count, stats.people_in_frame, stats.occupied_seats,
                            stats.total_seats, stats.available_seats, stats.occupancy_percentage, fps)

            if display:
                try:
                    cv2.imshow(config.WINDOW_NAME, frame)
                    key = cv2.waitKey(1) & 0xFF
                except cv2.error:
                    logger.warning("Cannot open a display window here (headless OpenCV?). Continuing without it.")
                    display = False
                    key = -1
                if key in (ord("q"), 27):
                    logger.info("Stop key pressed.")
                    break
                if key == ord("p"):
                    paused = True
                if key == ord("s"):
                    snap = Path(config.OUTPUT_DIR) / f"snapshot_{int(time.time())}.jpg"
                    snap.parent.mkdir(parents=True, exist_ok=True)
                    cv2.imwrite(str(snap), frame)
                    logger.info("Saved %s", snap)

            if args.max_frames and processor.processed_count >= args.max_frames:
                logger.info("Reached --max-frames limit.")
                break
    except KeyboardInterrupt:
        logger.info("Interrupted by user (Ctrl+C).")
    finally:
        source.release()
        if sync_writer is not None and (own_sync_writer or sync_writer.is_running):
            sync_writer.stop()
        if writer is not None:
            writer.release()
        if display:
            cv2.destroyAllWindows()

    elapsed = time.perf_counter() - started
    print("\n=========== SUMMARY ===========")
    print(f"Frames read        : {processor.frame_count}")
    print(f"Frames processed   : {processor.processed_count}  (skipped {processor.skipped_count}, invalid {processor.invalid_count})")
    print(f"Run time           : {elapsed:.1f} s")
    print(f"Max people in frame: {max_people}")
    if stats is not None:
        print(f"Last estimate      : occupied {stats.occupied_seats}/{stats.total_seats}, "
              f"available {stats.available_seats}, occupancy {stats.occupancy_percentage:.1f}%")
    if writer is not None and writer.frames_written:
        print(f"Output video       : {writer.path}  ({writer.frames_written} frames)")
    print("===============================")
    return 0


def main(argv=None) -> int:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s", datefmt="%H:%M:%S")
    args = parse_args(argv)
    try:
        if args.capacity <= 0:
            raise ValueError("--capacity must be greater than 0")
        if args.frame_skip < 1:
            raise ValueError("--frame-skip must be 1 or more")
    except ValueError as exc:
        logger.error("%s", exc)
        return 1
    return run(args)


if __name__ == "__main__":
    sys.exit(main())
