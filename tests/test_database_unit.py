"""Unit tests for database config, SQL parsing, and input validation (no MySQL server needed)."""
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from database.db_config import DatabaseConfig, load_db_config
from database.init_db import SCHEMA_PATH, load_sql_statements
from database.occupancy_repository import OccupancyRepository


class TestDatabaseConfig(unittest.TestCase):
    def test_valid_default_config(self):
        cfg = DatabaseConfig()
        cfg.validate()
        self.assertEqual(cfg.port, 3307)
        self.assertEqual(cfg.database, "library_occupancy_db")

    def test_invalid_port_rejected(self):
        with self.assertRaises(ValueError):
            DatabaseConfig(port=0).validate()
        with self.assertRaises(ValueError):
            DatabaseConfig(port=70000).validate()

    def test_invalid_empty_fields_rejected(self):
        with self.assertRaises(ValueError):
            DatabaseConfig(host="  ").validate()
        with self.assertRaises(ValueError):
            DatabaseConfig(database="").validate()
        with self.assertRaises(ValueError):
            DatabaseConfig(user="").validate()

    def test_load_from_environment(self):
        env = {
            "DB_HOST": "localhost",
            "DB_PORT": "3307",
            "DB_NAME": "test_lib_db",
            "DB_USER": "tester",
            "DB_PASSWORD": "secret",
            "DB_CONNECT_TIMEOUT": "8",
        }
        with patch.dict(os.environ, env, clear=False):
            cfg = load_db_config(env_file=None)
        self.assertEqual(cfg.host, "localhost")
        self.assertEqual(cfg.port, 3307)
        self.assertEqual(cfg.database, "test_lib_db")
        self.assertEqual(cfg.user, "tester")
        self.assertEqual(cfg.password, "secret")
        self.assertEqual(cfg.connect_timeout, 8)

    def test_bad_port_in_env_rejected(self):
        with patch.dict(os.environ, {"DB_PORT": "not-a-number"}, clear=False):
            with self.assertRaises(ValueError):
                load_db_config(env_file=None)


class TestSchemaScript(unittest.TestCase):
    def test_schema_contains_expected_tables(self):
        stmts = load_sql_statements(SCHEMA_PATH)
        joined = "\n".join(stmts).upper()
        self.assertIn("CREATE DATABASE IF NOT EXISTS LIBRARY_OCCUPANCY_DB", joined)
        self.assertIn("CREATE TABLE IF NOT EXISTS LIBRARY_CONFIG", joined)
        self.assertIn("CREATE TABLE IF NOT EXISTS CURRENT_OCCUPANCY", joined)
        self.assertIn("CREATE TABLE IF NOT EXISTS OCCUPANCY_HISTORY", joined)
        self.assertIn("FOREIGN KEY (LIBRARY_ID)", joined)


class TestRepositoryValidation(unittest.TestCase):
    def setUp(self):
        self.repo = OccupancyRepository()

    def test_negative_counts_rejected_before_db_call(self):
        with self.assertRaises(ValueError):
            self.repo.save_occupancy(-1, 200, 0.0, 0)
        with self.assertRaises(ValueError):
            self.repo.save_occupancy(1, -1, 0.5, 1)
        with self.assertRaises(ValueError):
            self.repo.save_occupancy(1, 199, 0.5, -1)

    def test_out_of_range_percentage_rejected(self):
        with self.assertRaises(ValueError):
            self.repo.save_occupancy(10, 190, 105.0, 10)
        with self.assertRaises(ValueError):
            self.repo.save_occupancy(0, 200, -1.0, 0)

    def test_invalid_capacity_and_grace_rejected(self):
        with self.assertRaises(ValueError):
            self.repo.update_capacity(0)
        with self.assertRaises(ValueError):
            self.repo.update_capacity(100, grace_period_seconds=-2.0)

    def test_invalid_history_limit_rejected(self):
        with self.assertRaises(ValueError):
            self.repo.get_occupancy_history(0)
        with self.assertRaises(ValueError):
            self.repo.get_occupancy_history(5000)


if __name__ == "__main__":
    unittest.main()
