"""
Helper script to create the MySQL database and tables from `database/schema.sql`.

Run from the project root:
    python -m database.init_db
"""
import sys
from pathlib import Path

from database.db_config import load_db_config
from database.db_connection import DatabaseError, connection_scope, test_connection

SCHEMA_PATH = Path(__file__).resolve().parent / "schema.sql"


def load_sql_statements(sql_path: Path = SCHEMA_PATH) -> list:
    """Split a simple SQL script into executable statements, ignoring `--` comments."""
    lines = []
    for raw in sql_path.read_text(encoding="utf-8").splitlines():
        stripped = raw.strip()
        if not stripped or stripped.startswith("--"):
            continue
        lines.append(raw)
    script = "\n".join(lines)
    return [stmt.strip() for stmt in script.split(";") if stmt.strip()]


def init_database() -> int:
    cfg = load_db_config()
    print(f"Connecting to MySQL at {cfg.host}:{cfg.port} as user '{cfg.user}'...")
    try:
        statements = load_sql_statements(SCHEMA_PATH)
        with connection_scope(cfg, select_database=False) as conn:
            with conn.cursor() as cur:
                for stmt in statements:
                    cur.execute(stmt)
        info = test_connection(cfg)
        print(f"Database ready: '{info['db_name']}' (server {info['server_version']})")
        return 0
    except DatabaseError as exc:
        print(f"[ERROR] {exc}")
        print("Make sure standalone MySQL Server 8.0 (service 'MySQL80') is running and check `.env`.")
        return 1


if __name__ == "__main__":
    sys.exit(init_database())
