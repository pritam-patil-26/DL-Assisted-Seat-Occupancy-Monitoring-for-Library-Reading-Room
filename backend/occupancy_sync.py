"""
Non-blocking background writer that syncs `OccupancyStats` from the detection
loop to MySQL via the existing `OccupancyRepository`.

Key properties:
  - `submit(stats)` never blocks on network/database I/O.
  - Keeps only the latest pending snapshot so a slow database never builds lag.
  - Updates `current_occupancy` on count changes or heartbeat intervals.
  - Appends `occupancy_history` on count changes (respecting a cooldown) or at
    periodic intervals to avoid duplicate spam.
  - Gracefully handles temporary MySQL disconnections and resumes automatically.
"""
import logging
import threading
import time
from typing import Callable, Optional, Tuple

logger = logging.getLogger(__name__)


def _stats_signature(stats) -> Tuple[int, int, int, int, bool]:
    return (
        int(stats.total_seats),
        int(stats.people_in_frame),
        int(stats.occupied_seats),
        int(stats.available_seats),
        bool(stats.over_capacity),
    )


class OccupancySyncWriter:
    def __init__(
        self,
        repository,
        current_interval: float = 2.0,
        history_interval: float = 30.0,
        min_history_cooldown: float = 5.0,
        retry_delay: float = 2.0,
        error_log_interval: float = 10.0,
        initial_total_seats: Optional[int] = None,
        initial_grace_period: Optional[float] = None,
        clock: Callable[[], float] = time.monotonic,
    ):
        if current_interval < 0 or history_interval < 0 or min_history_cooldown < 0:
            raise ValueError("Sync intervals cannot be negative")
        if retry_delay < 0 or error_log_interval < 0:
            raise ValueError("Retry and error log intervals cannot be negative")

        self.repository = repository
        self.current_interval = float(current_interval)
        self.history_interval = float(history_interval)
        self.min_history_cooldown = float(min_history_cooldown)
        self.retry_delay = float(retry_delay)
        self.error_log_interval = float(error_log_interval)
        self.initial_total_seats = initial_total_seats
        self.initial_grace_period = initial_grace_period
        self._clock = clock

        self._lock = threading.Lock()
        self._wakeup = threading.Event()
        self._stop_event = threading.Event()
        self._thread: Optional[threading.Thread] = None

        self._pending_stats = None
        self._config_ensured = False

        self._last_written_sig: Optional[Tuple[int, int, int, int, bool]] = None
        self._last_history_sig: Optional[Tuple[int, int, int, int, bool]] = None
        self._last_current_write: float = float("-inf")
        self._last_history_write: float = float("-inf")

        self._last_error_log: float = float("-inf")
        self._next_retry_at: float = float("-inf")
        self._in_error_state = False

        # Observability counters (safe to read in tests/logs)
        self.submitted_count = 0
        self.writes_succeeded = 0
        self.history_writes = 0
        self.failed_writes = 0
        self.last_error: Optional[str] = None

    @property
    def is_running(self) -> bool:
        return self._thread is not None and self._thread.is_alive()

    def start(self) -> None:
        if self.is_running:
            return
        self._stop_event.clear()
        self._wakeup.clear()
        self._thread = threading.Thread(
            target=self._run,
            name="OccupancySyncWriter",
            daemon=True,
        )
        self._thread.start()
        logger.info(
            "Background MySQL sync started (current_interval=%.1fs, history_interval=%.1fs, cooldown=%.1fs).",
            self.current_interval,
            self.history_interval,
            self.min_history_cooldown,
        )

    def submit(self, stats) -> None:
        """Queue the latest `OccupancyStats` snapshot without blocking the caller."""
        with self._lock:
            self._pending_stats = stats
            self.submitted_count += 1
        self._wakeup.set()

    def stop(self, timeout: float = 3.0) -> None:
        """Signal the background thread to stop and wait briefly for a final flush."""
        self._stop_event.set()
        self._wakeup.set()
        thread = self._thread
        if thread is not None and thread.is_alive():
            thread.join(timeout=timeout)
        self._thread = None
        logger.info(
            "Background MySQL sync stopped (submitted=%d, writes=%d, history=%d, failures=%d).",
            self.submitted_count,
            self.writes_succeeded,
            self.history_writes,
            self.failed_writes,
        )

    def _should_write(self, stats, now: float) -> Tuple[bool, bool]:
        """Return `(write_current, record_history)` decision for `stats` at time `now`."""
        sig = _stats_signature(stats)
        changed = sig != self._last_written_sig
        current_due = (now - self._last_current_write) >= self.current_interval

        history_changed = sig != self._last_history_sig
        history_cooldown_ok = (now - self._last_history_write) >= self.min_history_cooldown
        history_heartbeat_due = (now - self._last_history_write) >= self.history_interval

        record_history = (
            self._last_history_sig is None
            or (history_changed and history_cooldown_ok)
            or history_heartbeat_due
        )
        write_current = changed or current_due or record_history
        return write_current, record_history

    def _ensure_config_if_needed(self) -> None:
        if self._config_ensured:
            return
        kwargs = {}
        if self.initial_total_seats is not None:
            kwargs["total_seats"] = int(self.initial_total_seats)
        if self.initial_grace_period is not None:
            kwargs["grace_period_seconds"] = float(self.initial_grace_period)
        self.repository.ensure_library_config(**kwargs)
        self._config_ensured = True

    def _process_once(self, force_flush: bool = False) -> bool:
        """Attempt to flush the latest pending stats once. Returns True if a write succeeded."""
        now = self._clock()
        if not force_flush and now < self._next_retry_at:
            return False

        with self._lock:
            stats = self._pending_stats
        if stats is None:
            return False

        write_current, record_history = self._should_write(stats, now)
        if not write_current:
            with self._lock:
                if self._pending_stats is stats:
                    self._pending_stats = None
            return False

        try:
            self._ensure_config_if_needed()
            self.repository.save_stats(stats, record_history=record_history)
        except Exception as exc:
            self.failed_writes += 1
            self.last_error = str(exc)
            self._in_error_state = True
            self._next_retry_at = now + self.retry_delay
            if (now - self._last_error_log) >= self.error_log_interval:
                logger.warning(
                    "MySQL sync failed (detection continues normally; will retry): %s", exc
                )
                self._last_error_log = now
            return False

        # Success
        sig = _stats_signature(stats)
        self._last_written_sig = sig
        self._last_current_write = now
        self.writes_succeeded += 1
        if record_history:
            self._last_history_sig = sig
            self._last_history_write = now
            self.history_writes += 1

        if self._in_error_state:
            logger.info("MySQL sync recovered after temporary disconnection.")
            self._in_error_state = False
            self.last_error = None
        self._next_retry_at = float("-inf")

        with self._lock:
            if self._pending_stats is stats:
                self._pending_stats = None
        return True

    def _run(self) -> None:
        while not self._stop_event.is_set():
            self._wakeup.wait(timeout=0.5)
            self._wakeup.clear()
            self._process_once()

        # Best-effort final flush on shutdown (skip if already in backoff error state).
        if not self._in_error_state:
            self._process_once(force_flush=True)

    def __enter__(self):
        self.start()
        return self

    def __exit__(self, *exc):
        self.stop()
