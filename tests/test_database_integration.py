"""
REAL MySQL integration tests: connectivity, config update, insert, upsert, history retrieval.

Uses a temporary test library row (`__integration_test_room__`) and deletes it in tearDown
so your real `Main Reading Room` data stays clean.

If MySQL is not running or `PyMySQL` is not installed, these tests are SKIPPED with the reason.
"""
import unittest

from backend.api_config import load_api_config
from database.db_config import load_db_config
from database.db_connection import DatabaseError, connection_scope, test_connection
from database.occupancy_repository import OccupancyRepository
from occupancy.occupancy_calculator import OccupancyCalculator

TEST_LIB_NAME = "__integration_test_room__"


def _probe_mysql():
    try:
        cfg = load_db_config()
        test_connection(cfg)
        return cfg, None
    except Exception as exc:
        return None, str(exc)


DB_CFG, SKIP_REASON = _probe_mysql()


@unittest.skipIf(SKIP_REASON, f"MySQL unavailable: {SKIP_REASON}")
class TestMySQLIntegration(unittest.TestCase):
    def setUp(self):
        self.repo = OccupancyRepository(config=DB_CFG, library_name=TEST_LIB_NAME)
        self._cleanup()
        self.repo.ensure_library_config(total_seats=100, grace_period_seconds=5.0)

    def tearDown(self):
        self._cleanup()

    def _cleanup(self):
        with connection_scope(DB_CFG) as conn:
            with conn.cursor() as cur:
                cur.execute("DELETE FROM library_config WHERE library_name = %s", (TEST_LIB_NAME,))

    def test_connection_and_default_config_exist(self):
        info = test_connection(DB_CFG)
        self.assertEqual(info["db_name"], DB_CFG.database)

        configured_name = load_api_config().library_name
        default_repo = OccupancyRepository(config=DB_CFG, library_name=configured_name)
        main_cfg = default_repo.get_library_config()
        self.assertIsNotNone(main_cfg, f"No library_config row found for {configured_name!r}")
        self.assertEqual(main_cfg["library_name"], configured_name)
        self.assertGreater(main_cfg["total_seats"], 0)

    def test_update_capacity_and_grace_period(self):
        updated = self.repo.update_capacity(total_seats=150, grace_period_seconds=7.5)
        self.assertEqual(updated["total_seats"], 150)
        self.assertAlmostEqual(float(updated["grace_period_seconds"]), 7.5)

    def test_save_stats_updates_current_and_appends_history(self):
        calc = OccupancyCalculator(total_seats=100, grace_period_seconds=5.0)

        s1 = calc.update([1, 2, 3], timestamp=1.0)
        r1 = self.repo.save_stats(s1, record_history=True)
        self.assertEqual(r1["occupied_seats"], 3)
        self.assertEqual(r1["available_seats"], 97)
        self.assertAlmostEqual(float(r1["occupancy_percentage"]), 3.0)
        self.assertIsNotNone(r1["history_id"])

        s2 = calc.update([1, 2, 3, 4, 5], timestamp=2.0)
        r2 = self.repo.save_stats(s2, record_history=True)
        self.assertEqual(r2["occupied_seats"], 5)
        self.assertEqual(r2["available_seats"], 95)

        current = self.repo.get_current_occupancy()
        self.assertEqual(current["occupied_seats"], 5)
        self.assertEqual(current["available_seats"], 95)
        self.assertAlmostEqual(float(current["occupancy_percentage"]), 5.0)

        history = self.repo.get_occupancy_history(limit=10)
        self.assertEqual(len(history), 2)
        self.assertEqual(history[0]["occupied_seats"], 5)
        self.assertEqual(history[1]["occupied_seats"], 3)

    def test_no_duplicate_current_row_and_ensure_idempotent(self):
        self.repo.ensure_library_config(total_seats=100)
        self.repo.save_occupancy(10, 90, 10.0, 10, record_history=False)
        self.repo.save_occupancy(12, 88, 12.0, 12, record_history=False)

        with connection_scope(DB_CFG) as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT COUNT(*) AS cnt
                    FROM current_occupancy c
                    JOIN library_config l ON l.id = c.library_id
                    WHERE l.library_name = %s
                    """,
                    (TEST_LIB_NAME,),
                )
                row = cur.fetchone()
        self.assertEqual(row["cnt"], 1)
        self.assertEqual(len(self.repo.get_occupancy_history(limit=10)), 0)


if __name__ == "__main__":
    unittest.main()
