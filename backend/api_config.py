"""
Configuration loader for the Flask backend API and background DB sync.

Reads settings from environment variables and (if `python-dotenv` is installed)
from the project root `.env` file so secrets such as `API_KEY` stay out of code.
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


def _parse_bool(value: str, default: bool = False) -> bool:
    if value is None:
        return default
    normalized = value.strip().lower()
    if normalized in ("1", "true", "yes", "on"):
        return True
    if normalized in ("0", "false", "no", "off", ""):
        return False
    raise ValueError(f"Invalid boolean value: {value!r}")


def _parse_int(name: str, value: str) -> int:
    try:
        return int(value)
    except (TypeError, ValueError) as exc:
        raise ValueError(f"{name} must be an integer, got {value!r}") from exc


def _parse_float(name: str, value: str) -> float:
    try:
        return float(value)
    except (TypeError, ValueError) as exc:
        raise ValueError(f"{name} must be a number, got {value!r}") from exc


@dataclass(frozen=True)
class ApiConfig:
    host: str = "0.0.0.0"
    port: int = 5000
    debug: bool = False
    api_key: str = ""
    library_name: str = "Main Reading Room"
    sync_current_interval: float = 2.0
    sync_history_interval: float = 30.0
    sync_min_history_cooldown: float = 5.0

    def validate(self) -> None:
        if not self.host.strip():
            raise ValueError("API_HOST cannot be empty")
        if not (1 <= self.port <= 65535):
            raise ValueError(f"API_PORT must be between 1 and 65535, got {self.port}")
        if not self.library_name.strip():
            raise ValueError("LIBRARY_NAME cannot be empty")
        if self.sync_current_interval < 0:
            raise ValueError("DB_SYNC_CURRENT_INTERVAL cannot be negative")
        if self.sync_history_interval < 0:
            raise ValueError("DB_SYNC_HISTORY_INTERVAL cannot be negative")
        if self.sync_min_history_cooldown < 0:
            raise ValueError("DB_SYNC_MIN_HISTORY_COOLDOWN cannot be negative")


def load_api_config(env_file: Optional[Path] = DEFAULT_ENV_FILE) -> ApiConfig:
    """Load and validate API settings from `.env` (if present) and environment."""
    if load_dotenv is not None and env_file is not None and Path(env_file).is_file():
        load_dotenv(dotenv_path=env_file, override=False)

    cfg = ApiConfig(
        host=os.getenv("API_HOST", "0.0.0.0"),
        port=_parse_int("API_PORT", os.getenv("API_PORT", "5000")),
        debug=_parse_bool(os.getenv("API_DEBUG", "false")),
        api_key=os.getenv("API_KEY", "").strip(),
        library_name=os.getenv("LIBRARY_NAME", "Main Reading Room").strip(),
        sync_current_interval=_parse_float(
            "DB_SYNC_CURRENT_INTERVAL", os.getenv("DB_SYNC_CURRENT_INTERVAL", "2.0")
        ),
        sync_history_interval=_parse_float(
            "DB_SYNC_HISTORY_INTERVAL", os.getenv("DB_SYNC_HISTORY_INTERVAL", "30.0")
        ),
        sync_min_history_cooldown=_parse_float(
            "DB_SYNC_MIN_HISTORY_COOLDOWN", os.getenv("DB_SYNC_MIN_HISTORY_COOLDOWN", "5.0")
        ),
    )
    cfg.validate()
    return cfg
