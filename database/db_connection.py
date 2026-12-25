"""
MySQL connection helper using PyMySQL.

Using a context manager guarantees every connection is closed properly, even
when a query raises an error.
"""
import logging
from contextlib import contextmanager
from typing import Iterator, Optional

from database.db_config import DatabaseConfig, load_db_config

logger = logging.getLogger(__name__)


class DatabaseError(RuntimeError):
    """Raised when connecting to or querying MySQL fails."""


def _import_pymysql():
    try:
        import pymysql
        from pymysql.cursors import DictCursor
        return pymysql, DictCursor
    except ImportError as exc:
        raise DatabaseError(
            "The 'PyMySQL' package is not installed. Run: pip install -r requirements.txt"
        ) from exc


def get_connection(config: Optional[DatabaseConfig] = None, select_database: bool = True):
    """Open and return a single MySQL connection with DictCursor enabled."""
    pymysql, DictCursor = _import_pymysql()
    cfg = config or load_db_config()
    cfg.validate()

    kwargs = dict(
        host=cfg.host,
        port=cfg.port,
        user=cfg.user,
        password=cfg.password,
        charset="utf8mb4",
        cursorclass=DictCursor,
        connect_timeout=cfg.connect_timeout,
        autocommit=False,
    )
    if select_database:
        kwargs["database"] = cfg.database

    try:
        return pymysql.connect(**kwargs)
    except Exception as exc:
        target = f"{cfg.host}:{cfg.port}/{cfg.database}" if select_database else f"{cfg.host}:{cfg.port}"
        raise DatabaseError(f"Could not connect to MySQL at {target}: {exc}") from exc


@contextmanager
def connection_scope(config: Optional[DatabaseConfig] = None, select_database: bool = True) -> Iterator:
    """Context manager that commits on success, rolls back on error, and always closes."""
    conn = get_connection(config=config, select_database=select_database)
    try:
        yield conn
        conn.commit()
    except DatabaseError:
        conn.rollback()
        raise
    except Exception as exc:
        conn.rollback()
        raise DatabaseError(f"MySQL operation failed: {exc}") from exc
    finally:
        conn.close()


def test_connection(config: Optional[DatabaseConfig] = None) -> dict:
    """Check MySQL connectivity and return basic server information."""
    with connection_scope(config=config, select_database=True) as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT DATABASE() AS db_name, VERSION() AS server_version")
            row = cur.fetchone()
    logger.info("Connected to MySQL database '%s' (server %s)", row["db_name"], row["server_version"])
    return row
