"""
Flask application factory and CLI entry point.

Run locally from the project root:
    python -m backend.app
"""
import logging
from typing import Callable, Optional

from flask import Flask, jsonify

from backend.api_config import ApiConfig, load_api_config
from backend.routes import api_bp
from database.db_connection import test_connection
from database.occupancy_repository import OccupancyRepository


def create_app(
    api_config: Optional[ApiConfig] = None,
    repository: Optional[OccupancyRepository] = None,
    health_check: Optional[Callable[[], dict]] = None,
) -> Flask:
    """Create and configure the Flask application."""
    cfg = api_config or load_api_config()
    cfg.validate()

    repo = repository or OccupancyRepository(library_name=cfg.library_name)
    check = health_check or test_connection

    app = Flask(__name__)
    app.json.sort_keys = False
    app.config["API_CONFIG"] = cfg
    app.config["OCCUPANCY_REPOSITORY"] = repo
    app.config["HEALTH_CHECK"] = check

    app.register_blueprint(api_bp)

    @app.route("/", methods=["GET"])
    def index():
        return jsonify({
            "success": True,
            "message": "Library Seat Occupancy Monitoring API is running.",
            "data": {
                "health": "/api/health",
                "current_occupancy": "/api/occupancy/current",
                "occupancy_history": "/api/occupancy/history",
                "library_config": "/api/library/config",
            },
        }), 200

    @app.errorhandler(404)
    def handle_not_found(_exc):
        return jsonify({"success": False, "message": "Endpoint not found.", "data": None}), 404

    @app.errorhandler(405)
    def handle_method_not_allowed(_exc):
        return jsonify({"success": False, "message": "HTTP method not allowed.", "data": None}), 405

    @app.errorhandler(500)
    def handle_internal_error(exc):
        app.logger.error("Unhandled server error: %s", exc)
        return jsonify({"success": False, "message": "Internal server error.", "data": None}), 500

    return app


def main() -> None:
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s [%(levelname)s] %(message)s",
        datefmt="%H:%M:%S",
    )
    cfg = load_api_config()
    app = create_app(api_config=cfg)
    app.logger.info("Starting Flask API on http://%s:%d (library: %s)", cfg.host, cfg.port, cfg.library_name)
    app.run(host=cfg.host, port=cfg.port, debug=cfg.debug, use_reloader=False)


if __name__ == "__main__":
    main()
