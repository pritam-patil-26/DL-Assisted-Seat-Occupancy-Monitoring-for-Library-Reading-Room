"""
Tests for Module 5: Flask REST API, API-key auth, input validation, error handling,
background `OccupancySyncWriter`, and `main.py` sync integration.

Uses Flask's `test_client` with a fake in-memory repository for unit tests so no
webcam is needed. Also includes real MySQL API tests when standalone MySQL 8.0 is
reachable (skipped cleanly otherwise).
"""
from datetime import datetime
from decimal import Decimal
import unittest
from unittest.mock import patch

import main
from backend.api_config import ApiConfig, load_api_config
from backend.app import create_app
from backend.occupancy_sync import OccupancySyncWriter
from database.db_config import load_db_config
from database.db_connection import DatabaseError, connection_scope, test_connection
from database.occupancy_repository import OccupancyRepository
from detection.person_detector import Detection
from occupancy.occupancy_calculator import OccupancyStats
from tests.helpers import make_synthetic_video

TEST_API_KEY = "unit-test-api-key-not-a-secret"


class FakeRepository:
    def __init__(self):
        self.fail_with = None
        self.config_row = {
            "id": 1,
            "library_name": "Main Reading Room",
            "total_seats": 200,
            "grace_period_seconds": Decimal("5.00"),
            "updated_at": datetime(2026, 12, 23, 19, 30, 0),
        }
        self.current_row = {
            "library_id": 1,
            "library_name": "Main Reading Room",
            "total_seats": 200,
            "grace_period_seconds": Decimal("5.00"),
            "people_in_frame": 12,
            "occupied_seats": 15,
            "available_seats": 185,
            "occupancy_percentage": Decimal("7.50"),
            "over_capacity": 0,
            "updated_at": datetime(2026, 12, 23, 19, 35, 0),
        }
        self.history_rows = [
            {
                "id": 2,
                "library_name": "Main Reading Room",
                "total_seats": 200,
                "people_in_frame": 12,
                "occupied_seats": 15,
                "available_seats": 185,
                "occupancy_percentage": Decimal("7.50"),
                "over_capacity": 0,
                "recorded_at": datetime(2026, 12, 23, 19, 35, 0),
            },
            {
                "id": 1,
                "library_name": "Main Reading Room",
                "total_seats": 200,
                "people_in_frame": 10,
                "occupied_seats": 10,
                "available_seats": 190,
                "occupancy_percentage": Decimal("5.00"),
                "over_capacity": 0,
                "recorded_at": datetime(2026, 12, 23, 19, 34, 0),
            },
        ]
        self.last_history_limit = None
        self.saved_calls = []

    def _maybe_fail(self):
        if self.fail_with is not None:
            raise self.fail_with

    def get_library_config(self, library_name=None):
        self._maybe_fail()
        if self.config_row is None:
            return None
        if library_name and library_name != self.config_row["library_name"]:
            return None
        return dict(self.config_row)

    def ensure_library_config(self, total_seats=200, grace_period_seconds=5.0, library_name=None):
        self._maybe_fail()
        return dict(self.config_row)

    def update_library_config(self, total_seats=None, grace_period_seconds=None,
                              new_library_name=None, library_name=None):
        self._maybe_fail()
        if self.config_row is None:
            raise DatabaseError(f"Library configuration not found: {library_name!r}")
        if total_seats is not None:
            self.config_row["total_seats"] = total_seats
            self.current_row["total_seats"] = total_seats
        if grace_period_seconds is not None:
            self.config_row["grace_period_seconds"] = Decimal(f"{grace_period_seconds:.2f}")
        if new_library_name is not None:
            self.config_row["library_name"] = new_library_name
            self.current_row["library_name"] = new_library_name
        return dict(self.config_row)

    def get_current_occupancy(self, library_name=None):
        self._maybe_fail()
        if self.current_row is None:
            return None
        if library_name and library_name != self.current_row["library_name"]:
            return None
        return dict(self.current_row)

    def get_occupancy_history(self, limit=50, library_name=None):
        self._maybe_fail()
        self.last_history_limit = limit
        return [dict(r) for r in self.history_rows[:limit]]

    def save_stats(self, stats, record_history=True, library_name=None):
        self._maybe_fail()
        self.saved_calls.append((stats, record_history))
        return {"ok": True}


class TestApiConfig(unittest.TestCase):
    def test_valid_defaults(self):
        cfg = ApiConfig()
        cfg.validate()
        self.assertEqual(cfg.port, 5000)
        self.assertEqual(cfg.api_key, "")

    def test_invalid_port_and_intervals_rejected(self):
        with self.assertRaises(ValueError):
            ApiConfig(port=0).validate()
        with self.assertRaises(ValueError):
            ApiConfig(sync_current_interval=-1.0).validate()
        with self.assertRaises(ValueError):
            ApiConfig(sync_history_interval=-1.0).validate()
        with self.assertRaises(ValueError):
            ApiConfig(sync_min_history_cooldown=-1.0).validate()

    def test_load_from_env(self):
        env = {
            "API_HOST": "127.0.0.1",
            "API_PORT": "5055",
            "API_DEBUG": "true",
            "API_KEY": "abc123",
            "LIBRARY_NAME": "East Wing",
            "DB_SYNC_CURRENT_INTERVAL": "3.0",
            "DB_SYNC_HISTORY_INTERVAL": "60.0",
            "DB_SYNC_MIN_HISTORY_COOLDOWN": "10.0",
        }
        with patch.dict("os.environ", env, clear=False):
            cfg = load_api_config(env_file=None)
        self.assertEqual(cfg.host, "127.0.0.1")
        self.assertEqual(cfg.port, 5055)
        self.assertTrue(cfg.debug)
        self.assertEqual(cfg.api_key, "abc123")
        self.assertEqual(cfg.library_name, "East Wing")
        self.assertEqual(cfg.sync_current_interval, 3.0)
        self.assertEqual(cfg.sync_history_interval, 60.0)
        self.assertEqual(cfg.sync_min_history_cooldown, 10.0)


class TestFlaskApi(unittest.TestCase):
    def setUp(self):
        self.repo = FakeRepository()
        self.health_error = None
        self.cfg = ApiConfig(api_key=TEST_API_KEY)
        self.app = create_app(
            api_config=self.cfg,
            repository=self.repo,
            health_check=self._health_check,
        )
        self.client = self.app.test_client()

    def _health_check(self):
        if self.health_error is not None:
            raise self.health_error
        return {"db_name": "library_occupancy_db", "server_version": "8.0.46"}

    def test_health_ok(self):
        resp = self.client.get("/api/health")
        self.assertEqual(resp.status_code, 200)
        body = resp.get_json()
        self.assertTrue(body["success"])
        self.assertEqual(body["data"]["database"], "connected")
        self.assertEqual(body["data"]["server_version"], "8.0.46")

    def test_health_db_down_returns_503(self):
        self.health_error = DatabaseError("connection refused")
        resp = self.client.get("/api/health")
        self.assertEqual(resp.status_code, 503)
        body = resp.get_json()
        self.assertFalse(body["success"])
        self.assertEqual(body["data"]["database"], "disconnected")

    def test_current_occupancy_success(self):
        resp = self.client.get("/api/occupancy/current")
        self.assertEqual(resp.status_code, 200)
        body = resp.get_json()
        self.assertTrue(body["success"])
        data = body["data"]
        self.assertEqual(data["library_name"], "Main Reading Room")
        self.assertEqual(data["total_seats"], 200)
        self.assertEqual(data["occupied_seats"], 15)
        self.assertEqual(data["available_seats"], 185)
        self.assertEqual(data["occupancy_percentage"], 7.5)
        self.assertIs(data["over_capacity"], False)
        self.assertIn("updated_at", data)

    def test_current_occupancy_not_found_and_db_error(self):
        self.repo.current_row = None
        resp = self.client.get("/api/occupancy/current")
        self.assertEqual(resp.status_code, 404)

        self.repo.fail_with = DatabaseError("server lost")
        resp = self.client.get("/api/occupancy/current")
        self.assertEqual(resp.status_code, 503)

    def test_history_success_and_limit_validation(self):
        resp = self.client.get("/api/occupancy/history?limit=1")
        self.assertEqual(resp.status_code, 200)
        body = resp.get_json()
        self.assertTrue(body["success"])
        self.assertEqual(self.repo.last_history_limit, 1)
        self.assertEqual(body["data"]["count"], 1)
        self.assertEqual(body["data"]["records"][0]["id"], 2)

        for bad in ("abc", "0", "-5", "1001"):
            r = self.client.get(f"/api/occupancy/history?limit={bad}")
            self.assertEqual(r.status_code, 400, f"limit={bad} should return 400")

        self.repo.fail_with = DatabaseError("timeout")
        self.assertEqual(self.client.get("/api/occupancy/history").status_code, 503)

    def test_get_library_config(self):
        resp = self.client.get("/api/library/config")
        self.assertEqual(resp.status_code, 200)
        data = resp.get_json()["data"]
        self.assertEqual(data["total_seats"], 200)
        self.assertEqual(data["grace_period_seconds"], 5.0)

        self.repo.config_row = None
        self.assertEqual(self.client.get("/api/library/config").status_code, 404)

    def test_update_config_requires_api_key_and_fails_closed(self):
        # Missing header -> 401
        r1 = self.client.put("/api/library/config", json={"total_seats": 150})
        self.assertEqual(r1.status_code, 401)
        # Wrong key -> 401
        r2 = self.client.put(
            "/api/library/config",
            json={"total_seats": 150},
            headers={"X-API-Key": "wrong-key"},
        )
        self.assertEqual(r2.status_code, 401)

        # Unconfigured API_KEY on server -> 503 (fail closed)
        open_app = create_app(
            api_config=ApiConfig(api_key=""),
            repository=self.repo,
            health_check=self._health_check,
        )
        r3 = open_app.test_client().put(
            "/api/library/config",
            json={"total_seats": 150},
            headers={"X-API-Key": "anything"},
        )
        self.assertEqual(r3.status_code, 503)

    def test_update_config_success(self):
        resp = self.client.put(
            "/api/library/config",
            json={"total_seats": 250, "grace_period_seconds": 7.5},
            headers={"X-API-Key": TEST_API_KEY},
        )
        self.assertEqual(resp.status_code, 200)
        data = resp.get_json()["data"]
        self.assertEqual(data["total_seats"], 250)
        self.assertEqual(data["grace_period_seconds"], 7.5)

    def test_update_config_validation_errors(self):
        headers = {"X-API-Key": TEST_API_KEY}
        bad_payloads = [
            {},
            {"unknown": 1},
            {"total_seats": 0},
            {"total_seats": -10},
            {"total_seats": True},
            {"total_seats": 12.5},
            {"total_seats": "100"},
            {"grace_period_seconds": -1},
            {"grace_period_seconds": False},
            {"grace_period_seconds": "5"},
            {"library_name": "   "},
            {"library_name": "x" * 101},
        ]
        for payload in bad_payloads:
            r = self.client.put("/api/library/config", json=payload, headers=headers)
            self.assertEqual(r.status_code, 400, f"payload={payload!r} should return 400")

        # Duplicate library name -> 409
        self.repo.fail_with = DatabaseError("(1062, \"Duplicate entry 'X' for key 'library_name'\")")
        r_dup = self.client.put("/api/library/config", json={"library_name": "X"}, headers=headers)
        self.assertEqual(r_dup.status_code, 409)

        # Generic DB failure -> 503
        self.repo.fail_with = DatabaseError("connection lost")
        r_db = self.client.put("/api/library/config", json={"total_seats": 100}, headers=headers)
        self.assertEqual(r_db.status_code, 503)

    def test_404_and_405_json_errors(self):
        self.assertEqual(self.client.get("/api/does-not-exist").status_code, 404)
        self.assertEqual(self.client.delete("/api/occupancy/current").status_code, 405)


class TestOccupancySyncWriter(unittest.TestCase):
    def _stats(self, people):
        occ = min(people, 100)
        return OccupancyStats(100, people, people, occ, 100 - occ, round(occ / 100 * 100, 1), people > 100)

    def test_change_cooldown_and_heartbeat(self):
        now = {"t": 0.0}
        repo = FakeRepository()
        writer = OccupancySyncWriter(
            repo,
            current_interval=2.0,
            history_interval=30.0,
            min_history_cooldown=5.0,
            clock=lambda: now["t"],
        )

        # First write -> updates current AND records history
        writer.submit(self._stats(3))
        self.assertTrue(writer._process_once())
        self.assertEqual(len(repo.saved_calls), 1)
        self.assertTrue(repo.saved_calls[-1][1])

        # Change 1s later -> updates current, skips history (inside cooldown)
        now["t"] = 1.0
        writer.submit(self._stats(4))
        self.assertTrue(writer._process_once())
        self.assertEqual(len(repo.saved_calls), 2)
        self.assertFalse(repo.saved_calls[-1][1])

        # Same count 0.5s later -> skipped completely (neither changed nor heartbeat)
        now["t"] = 1.5
        writer.submit(self._stats(4))
        self.assertFalse(writer._process_once())
        self.assertEqual(len(repo.saved_calls), 2)

        # Different count after cooldown (t=6.0) -> records history again
        now["t"] = 6.0
        writer.submit(self._stats(5))
        self.assertTrue(writer._process_once())
        self.assertEqual(len(repo.saved_calls), 3)
        self.assertTrue(repo.saved_calls[-1][1])

        # Same count after history_interval (t=37.0) -> periodic history heartbeat
        now["t"] = 37.0
        writer.submit(self._stats(5))
        self.assertTrue(writer._process_once())
        self.assertEqual(len(repo.saved_calls), 4)
        self.assertTrue(repo.saved_calls[-1][1])

    def test_handles_disconnect_and_recovers(self):
        now = {"t": 0.0}
        repo = FakeRepository()
        writer = OccupancySyncWriter(
            repo,
            current_interval=1.0,
            history_interval=10.0,
            min_history_cooldown=2.0,
            retry_delay=2.0,
            clock=lambda: now["t"],
        )

        # DB temporarily down
        repo.fail_with = DatabaseError("MySQL down")
        writer.submit(self._stats(2))
        self.assertFalse(writer._process_once())
        self.assertEqual(writer.failed_writes, 1)

        # Inside retry backoff -> does not hammer DB
        now["t"] = 0.5
        self.assertFalse(writer._process_once())
        self.assertEqual(writer.failed_writes, 1)

        # DB recovers after backoff -> pending snapshot flushes automatically
        repo.fail_with = None
        now["t"] = 3.0
        self.assertTrue(writer._process_once())
        self.assertEqual(writer.writes_succeeded, 1)
        self.assertEqual(repo.saved_calls[-1][0].occupied_seats, 2)
        self.assertIsNone(writer.last_error)

    def test_main_pipeline_submits_to_sync_writer(self):
        video = make_synthetic_video(frames=6, fps=10)
        args = main.parse_args(["--source-type", "video", "--video", video,
                                "--no-display", "--no-save", "--frame-skip", "1", "--capacity", "20"])
        submitted = []

        class StubWriter:
            is_running = False

            def start(self):
                self.is_running = True

            def submit(self, stats):
                submitted.append(stats)

            def stop(self):
                self.is_running = False

        stub = StubWriter()
        code = main.run(args, infer=lambda f: [Detection(10, 10, 50, 90, 0.9, track_id=1)], sync_writer=stub)
        self.assertEqual(code, 0)
        self.assertEqual(len(submitted), 6)
        self.assertEqual(submitted[-1].occupied_seats, 1)
        self.assertFalse(stub.is_running)


# --------------------------------------------------- Live MySQL API Integration
TEST_LIB_NAME = "__flask_api_test_room__"


def _probe_mysql():
    try:
        cfg = load_db_config()
        test_connection(cfg)
        return cfg, None
    except Exception as exc:
        return None, str(exc)


DB_CFG, MYSQL_SKIP_REASON = _probe_mysql()


@unittest.skipIf(MYSQL_SKIP_REASON, f"MySQL unavailable: {MYSQL_SKIP_REASON}")
class TestFlaskApiWithMySQL(unittest.TestCase):
    def setUp(self):
        self.repo = OccupancyRepository(config=DB_CFG, library_name=TEST_LIB_NAME)
        self._cleanup()
        self.repo.ensure_library_config(total_seats=100, grace_period_seconds=5.0)
        self.app = create_app(
            api_config=ApiConfig(api_key=TEST_API_KEY, library_name=TEST_LIB_NAME),
            repository=self.repo,
        )
        self.client = self.app.test_client()

    def tearDown(self):
        self._cleanup()

    def _cleanup(self):
        with connection_scope(DB_CFG) as conn:
            with conn.cursor() as cur:
                cur.execute("DELETE FROM library_config WHERE library_name = %s", (TEST_LIB_NAME,))

    def test_end_to_end_api_with_real_mysql(self):
        # 1. Health check hits real standalone MySQL 8.0
        health = self.client.get("/api/health")
        self.assertEqual(health.status_code, 200)
        self.assertEqual(health.get_json()["data"]["server_version"], "8.0.46")

        # 2. Save real occupancy via repository, read via API
        self.repo.save_occupancy(12, 88, 12.0, 12, record_history=True)
        cur = self.client.get("/api/occupancy/current")
        self.assertEqual(cur.status_code, 200)
        cur_data = cur.get_json()["data"]
        self.assertEqual(cur_data["occupied_seats"], 12)
        self.assertEqual(cur_data["available_seats"], 88)

        # 3. History endpoint retrieves record
        hist = self.client.get("/api/occupancy/history?limit=10")
        self.assertEqual(hist.status_code, 200)
        self.assertEqual(hist.get_json()["data"]["count"], 1)

        # 4. Authorized config update recalculates current_occupancy consistently
        upd = self.client.put(
            "/api/library/config",
            json={"total_seats": 60, "grace_period_seconds": 8.0},
            headers={"X-API-Key": TEST_API_KEY},
        )
        self.assertEqual(upd.status_code, 200)
        self.assertEqual(upd.get_json()["data"]["total_seats"], 60)

        cur_after = self.client.get("/api/occupancy/current").get_json()["data"]
        self.assertEqual(cur_after["total_seats"], 60)
        self.assertEqual(cur_after["occupied_seats"], 12)
        self.assertEqual(cur_after["available_seats"], 48)
        self.assertEqual(cur_after["occupancy_percentage"], 20.0)


if __name__ == "__main__":
    unittest.main()
