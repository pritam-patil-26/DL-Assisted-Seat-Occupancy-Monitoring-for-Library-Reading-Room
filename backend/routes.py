"""REST API endpoints for the Library Seat Occupancy Monitoring System."""
import hmac
import math
from datetime import datetime
from decimal import Decimal
from functools import wraps
from typing import Any, Callable, Dict, Optional

from flask import Blueprint, current_app, jsonify, request

from database.db_connection import DatabaseError

api_bp = Blueprint("api", __name__, url_prefix="/api")

_ALLOWED_CONFIG_FIELDS = {"library_name", "total_seats", "grace_period_seconds"}


def _json_response(success: bool, message: str, data: Any = None, status_code: int = 200):
    payload: Dict[str, Any] = {
        "success": success,
        "message": message,
        "data": data,
    }
    return jsonify(payload), status_code


def _serialize_value(value: Any) -> Any:
    if isinstance(value, Decimal):
        return float(value)
    if isinstance(value, datetime):
        return value.isoformat()
    return value


def _serialize_row(row: Optional[dict]) -> Optional[dict]:
    if row is None:
        return None
    out = {}
    for key, value in row.items():
        if key == "over_capacity":
            out[key] = bool(value)
        else:
            out[key] = _serialize_value(value)
    return out


def _get_repo():
    return current_app.config["OCCUPANCY_REPOSITORY"]


def _get_api_config():
    return current_app.config["API_CONFIG"]


def _require_api_key(view_func: Callable):
    """Protect mutating endpoints using the `X-API-Key` header. Fails closed (503) if unset."""

    @wraps(view_func)
    def wrapped(*args, **kwargs):
        configured_key = _get_api_config().api_key
        if not configured_key:
            return _json_response(
                False,
                "API authentication is not configured on the server.",
                None,
                503,
            )
        provided_key = request.headers.get("X-API-Key", "")
        if not provided_key or not hmac.compare_digest(provided_key, configured_key):
            return _json_response(
                False,
                "Unauthorized: missing or invalid X-API-Key header.",
                None,
                401,
            )
        return view_func(*args, **kwargs)

    return wrapped


def _resolve_library_name() -> Optional[str]:
    raw = request.args.get("library_name")
    if raw is None:
        return _get_api_config().library_name
    cleaned = raw.strip()
    return cleaned if cleaned else _get_api_config().library_name


def _db_error_response(exc: DatabaseError):
    msg = str(exc)
    lower = msg.lower()
    if "not found" in lower:
        return _json_response(False, msg, None, 404)
    if "duplicate entry" in lower or "(1062," in lower:
        return _json_response(False, "A library with that name already exists.", None, 409)
    current_app.logger.error("Database error: %s", msg)
    return _json_response(
        False,
        "Database is temporarily unavailable.",
        None,
        503,
    )


# ------------------------------------------------------------------ A. Health
@api_bp.route("/health", methods=["GET"])
def health():
    health_check = current_app.config["HEALTH_CHECK"]
    try:
        info = health_check()
    except DatabaseError as exc:
        current_app.logger.error("Health check database failure: %s", exc)
        return _json_response(
            False,
            "API is running, but database connection failed.",
            {"status": "degraded", "database": "disconnected"},
            503,
        )
    except Exception as exc:
        current_app.logger.error("Health check unexpected failure: %s", exc)
        return _json_response(
            False,
            "API health check failed.",
            {"status": "degraded", "database": "disconnected"},
            503,
        )

    return _json_response(
        True,
        "API and database are healthy.",
        {
            "status": "ok",
            "database": "connected",
            "db_name": info.get("db_name"),
            "server_version": info.get("server_version"),
        },
        200,
    )


# ------------------------------------------------------ B. Current Occupancy
@api_bp.route("/occupancy/current", methods=["GET"])
def get_current_occupancy():
    library_name = _resolve_library_name()
    try:
        row = _get_repo().get_current_occupancy(library_name=library_name)
    except DatabaseError as exc:
        return _db_error_response(exc)

    if row is None:
        return _json_response(
            False,
            f"No occupancy record found for library '{library_name}'.",
            None,
            404,
        )
    return _json_response(
        True,
        "Occupancy retrieved successfully.",
        _serialize_row(row),
        200,
    )


# ------------------------------------------------------ C. Occupancy History
@api_bp.route("/occupancy/history", methods=["GET"])
def get_occupancy_history():
    limit_raw = request.args.get("limit", "50")
    try:
        limit = int(limit_raw)
    except (TypeError, ValueError):
        return _json_response(False, "Query parameter 'limit' must be an integer.", None, 400)
    if limit < 1 or limit > 1000:
        return _json_response(False, "Query parameter 'limit' must be between 1 and 1000.", None, 400)

    library_name = _resolve_library_name()
    try:
        rows = _get_repo().get_occupancy_history(limit=limit, library_name=library_name)
    except ValueError as exc:
        return _json_response(False, str(exc), None, 400)
    except DatabaseError as exc:
        return _db_error_response(exc)

    serialized = [_serialize_row(r) for r in rows]
    return _json_response(
        True,
        "Occupancy history retrieved successfully.",
        {
            "library_name": library_name,
            "count": len(serialized),
            "limit": limit,
            "records": serialized,
        },
        200,
    )


# --------------------------------------------------------- D. Library Config
@api_bp.route("/library/config", methods=["GET"])
def get_library_config():
    library_name = _resolve_library_name()
    try:
        row = _get_repo().get_library_config(library_name=library_name)
    except DatabaseError as exc:
        return _db_error_response(exc)

    if row is None:
        return _json_response(
            False,
            f"Library configuration not found for '{library_name}'.",
            None,
            404,
        )
    return _json_response(
        True,
        "Library configuration retrieved successfully.",
        _serialize_row(row),
        200,
    )


# -------------------------------------------------- E. Update Library Config
@api_bp.route("/library/config", methods=["PUT"])
@_require_api_key
def update_library_config():
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return _json_response(False, "Request body must be a valid JSON object.", None, 400)

    unknown = sorted(set(payload.keys()) - _ALLOWED_CONFIG_FIELDS)
    if unknown:
        return _json_response(
            False,
            f"Unsupported configuration field(s): {', '.join(unknown)}.",
            None,
            400,
        )
    if not payload:
        return _json_response(
            False,
            "Provide at least one field to update: total_seats, grace_period_seconds, or library_name.",
            None,
            400,
        )

    total_seats = None
    if "total_seats" in payload:
        raw_seats = payload["total_seats"]
        if isinstance(raw_seats, bool) or not isinstance(raw_seats, int):
            return _json_response(False, "'total_seats' must be a positive integer.", None, 400)
        if raw_seats <= 0:
            return _json_response(False, "'total_seats' must be greater than 0.", None, 400)
        total_seats = raw_seats

    grace_period = None
    if "grace_period_seconds" in payload:
        raw_grace = payload["grace_period_seconds"]
        if isinstance(raw_grace, bool) or not isinstance(raw_grace, (int, float)):
            return _json_response(False, "'grace_period_seconds' must be a non-negative number.", None, 400)
        if not math.isfinite(raw_grace) or raw_grace < 0:
            return _json_response(False, "'grace_period_seconds' must be a finite number >= 0.", None, 400)
        grace_period = float(raw_grace)

    new_library_name = None
    if "library_name" in payload:
        raw_name = payload["library_name"]
        if not isinstance(raw_name, str) or not raw_name.strip():
            return _json_response(False, "'library_name' must be a non-empty string.", None, 400)
        if len(raw_name.strip()) > 100:
            return _json_response(False, "'library_name' cannot exceed 100 characters.", None, 400)
        new_library_name = raw_name.strip()

    target_library = _resolve_library_name()
    try:
        updated = _get_repo().update_library_config(
            total_seats=total_seats,
            grace_period_seconds=grace_period,
            new_library_name=new_library_name,
            library_name=target_library,
        )
    except ValueError as exc:
        return _json_response(False, str(exc), None, 400)
    except DatabaseError as exc:
        return _db_error_response(exc)

    return _json_response(
        True,
        "Library configuration updated successfully.",
        _serialize_row(updated),
        200,
    )
