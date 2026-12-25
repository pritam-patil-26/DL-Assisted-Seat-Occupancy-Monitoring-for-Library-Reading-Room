"""
Database configuration loader.

Reads MySQL settings from environment variables and (if `python-dotenv` is
installed) from the project root `.env` file so credentials stay out of source code.
"""
import os
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

BASE_DIR = Path(__file__).resolve().parent.parent
DEFAULT_ENV_FILE = BASE_DIR / ".env"

try:
    from dotenv import load_dotenv
except ImportError:
    load_dotenv = None


@dataclass(frozen=True)
class DatabaseConfig:
    host: str = "127.0.0.1"
    port: int = 3307
    database: str = "library_occupancy_db"
    user: str = "root"
    password: str = ""
    connect_timeout: int = 5

    def validate(self) -> None:
        if not self.host.strip():
            raise ValueError("DB_HOST cannot be empty")
        if not (1 <= self.port <= 65535):
            raise ValueError(f"DB_PORT must be between 1 and 65535, got {self.port}")
        if not self.database.strip():
            raise ValueError("DB_NAME cannot be empty")
        if not self.user.strip():
            raise ValueError("DB_USER cannot be empty")
        if self.connect_timeout < 1:
            raise ValueError("DB_CONNECT_TIMEOUT must be at least 1 second")


def load_db_config(env_file: Optional[Path] = DEFAULT_ENV_FILE) -> DatabaseConfig:
    """Load and validate MySQL settings from `.env` (if present) and environment."""
    if load_dotenv is not None and env_file is not None and Path(env_file).is_file():
        load_dotenv(dotenv_path=env_file, override=False)

    port_raw = os.getenv("DB_PORT", "3307")
    timeout_raw = os.getenv("DB_CONNECT_TIMEOUT", "5")
    try:
        port = int(port_raw)
    except ValueError as exc:
        raise ValueError(f"DB_PORT must be an integer, got {port_raw!r}") from exc
    try:
        connect_timeout = int(timeout_raw)
    except ValueError as exc:
        raise ValueError(f"DB_CONNECT_TIMEOUT must be an integer, got {timeout_raw!r}") from exc

    cfg = DatabaseConfig(
        host=os.getenv("DB_HOST", "127.0.0.1"),
        port=port,
        database=os.getenv("DB_NAME", "library_occupancy_db"),
        user=os.getenv("DB_USER", "root"),
        password=os.getenv("DB_PASSWORD", ""),
        connect_timeout=connect_timeout,
    )
    cfg.validate()
    return cfg
