"""
Repository functions for reading and writing library occupancy data in MySQL.

Uses parameterized queries (`%s`) everywhere to prevent SQL injection.
Does not modify or duplicate the deep-learning/occupancy calculation logic.
"""
from typing import List, Optional

from database.db_config import DatabaseConfig
from database.db_connection import DatabaseError, connection_scope

DEFAULT_LIBRARY_NAME = "Main Reading Room"


class OccupancyRepository:
    def __init__(self, config: Optional[DatabaseConfig] = None, library_name: str = DEFAULT_LIBRARY_NAME):
        self.config = config
        self.library_name = library_name

    # ------------------------------------------------------------ configuration
    def get_library_config(self, library_name: Optional[str] = None) -> Optional[dict]:
        """Return the configuration row for the library, or None if not found."""
        name = library_name or self.library_name
        with connection_scope(self.config) as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT id, library_name, total_seats, grace_period_seconds, updated_at
                    FROM library_config
                    WHERE library_name = %s
                    """,
                    (name,),
                )
                return cur.fetchone()

    def ensure_library_config(self, total_seats: int = 200, grace_period_seconds: float = 5.0,
                              library_name: Optional[str] = None) -> dict:
        """Create the library config row if missing (no duplicates), then return it."""
        _validate_capacity(total_seats)
        _validate_grace(grace_period_seconds)
        name = library_name or self.library_name

        existing = self.get_library_config(name)
        if existing is not None:
            return existing

        with connection_scope(self.config) as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    INSERT INTO library_config (library_name, total_seats, grace_period_seconds)
                    VALUES (%s, %s, %s)
                    ON DUPLICATE KEY UPDATE library_name = VALUES(library_name)
                    """,
                    (name, int(total_seats), float(grace_period_seconds)),
                )
                cur.execute(
                    """
                    SELECT id, library_name, total_seats, grace_period_seconds, updated_at
                    FROM library_config
                    WHERE library_name = %s
                    """,
                    (name,),
                )
                row = cur.fetchone()
                cur.execute(
                    """
                    INSERT IGNORE INTO current_occupancy (
                        library_id, people_in_frame, occupied_seats,
                        available_seats, occupancy_percentage, over_capacity
                    )
                    VALUES (%s, 0, 0, %s, 0.00, 0)
                    """,
                    (row["id"], row["total_seats"]),
                )
                return row

    def update_capacity(self, total_seats: int, grace_period_seconds: Optional[float] = None,
                        library_name: Optional[str] = None) -> dict:
        """Update total seating capacity (and optionally grace period) for the library."""
        _validate_capacity(total_seats)
        if grace_period_seconds is not None:
            _validate_grace(grace_period_seconds)
        name = library_name or self.library_name

        with connection_scope(self.config) as conn:
            with conn.cursor() as cur:
                if grace_period_seconds is None:
                    cur.execute(
                        "UPDATE library_config SET total_seats = %s WHERE library_name = %s",
                        (int(total_seats), name),
                    )
                else:
                    cur.execute(
                        """
                        UPDATE library_config
                        SET total_seats = %s, grace_period_seconds = %s
                        WHERE library_name = %s
                        """,
                        (int(total_seats), float(grace_period_seconds), name),
                    )
                if cur.rowcount == 0:
                    cur.execute(
                        "SELECT id FROM library_config WHERE library_name = %s",
                        (name,),
                    )
                    if cur.fetchone() is None:
                        raise DatabaseError(f"Library configuration not found: {name!r}")

                cur.execute(
                    """
                    SELECT id, library_name, total_seats, grace_period_seconds, updated_at
                    FROM library_config
                    WHERE library_name = %s
                    """,
                    (name,),
                )
                return cur.fetchone()

    def update_library_config(
        self,
        total_seats: Optional[int] = None,
        grace_period_seconds: Optional[float] = None,
        new_library_name: Optional[str] = None,
        library_name: Optional[str] = None,
    ) -> dict:
        """
        Update one or more fields in `library_config` (`total_seats`,
        `grace_period_seconds`, and/or `library_name`).

        When `total_seats` changes, `current_occupancy` is recalculated in the
        same transaction so available seats and percentage remain consistent.
        """
        if total_seats is None and grace_period_seconds is None and new_library_name is None:
            raise ValueError("At least one configuration field must be provided")

        if total_seats is not None:
            _validate_capacity(total_seats)
        if grace_period_seconds is not None:
            _validate_grace(grace_period_seconds)
        if new_library_name is not None:
            if not isinstance(new_library_name, str):
                raise ValueError("library_name must be a string")
            new_library_name = new_library_name.strip()
            if not new_library_name or len(new_library_name) > 100:
                raise ValueError("library_name must be between 1 and 100 characters")

        current_name = library_name or self.library_name
        set_clauses = []
        params = []

        if total_seats is not None:
            set_clauses.append("total_seats = %s")
            params.append(int(total_seats))
        if grace_period_seconds is not None:
            set_clauses.append("grace_period_seconds = %s")
            params.append(round(float(grace_period_seconds), 2))
        if new_library_name is not None:
            set_clauses.append("library_name = %s")
            params.append(new_library_name)

        with connection_scope(self.config) as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT id FROM library_config WHERE library_name = %s",
                    (current_name,),
                )
                existing = cur.fetchone()
                if existing is None:
                    raise DatabaseError(f"Library configuration not found: {current_name!r}")

                lib_id = existing["id"]
                params.append(lib_id)
                cur.execute(
                    f"UPDATE library_config SET {', '.join(set_clauses)} WHERE id = %s",
                    tuple(params),
                )

                if total_seats is not None:
                    new_total = int(total_seats)
                    cur.execute(
                        """
                        UPDATE current_occupancy
                        SET
                            occupied_seats       = LEAST(occupied_seats, %s),
                            available_seats      = GREATEST(%s - LEAST(occupied_seats, %s), 0),
                            occupancy_percentage = ROUND(LEAST(occupied_seats, %s) / %s * 100, 2),
                            over_capacity        = IF(people_in_frame > %s, 1, 0),
                            updated_at           = CURRENT_TIMESTAMP
                        WHERE library_id = %s
                        """,
                        (new_total, new_total, new_total, new_total, new_total, new_total, lib_id),
                    )

                cur.execute(
                    """
                    SELECT id, library_name, total_seats, grace_period_seconds, updated_at
                    FROM library_config
                    WHERE id = %s
                    """,
                    (lib_id,),
                )
                return cur.fetchone()

    # --------------------------------------------------------------- occupancy
    def save_occupancy(
        self,
        occupied_seats: int,
        available_seats: int,
        occupancy_percentage: float,
        people_in_frame: int,
        over_capacity: bool = False,
        total_seats: Optional[int] = None,
        record_history: bool = True,
        library_name: Optional[str] = None,
    ) -> dict:
        """
        Update the single latest row in `current_occupancy` (upsert) and
        optionally append a snapshot row to `occupancy_history`.
        """
        if occupied_seats < 0 or available_seats < 0 or people_in_frame < 0:
            raise ValueError("Seat and people counts cannot be negative")
        if not (0.0 <= float(occupancy_percentage) <= 100.0):
            raise ValueError("occupancy_percentage must be between 0 and 100")

        name = library_name or self.library_name
        with connection_scope(self.config) as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT id, total_seats FROM library_config WHERE library_name = %s",
                    (name,),
                )
                lib = cur.fetchone()
                if lib is None:
                    raise DatabaseError(f"Library configuration not found: {name!r}")

                lib_id = lib["id"]
                effective_total = int(total_seats) if total_seats is not None else int(lib["total_seats"])
                over_flag = 1 if over_capacity else 0

                cur.execute(
                    """
                    INSERT INTO current_occupancy (
                        library_id, people_in_frame, occupied_seats,
                        available_seats, occupancy_percentage, over_capacity
                    )
                    VALUES (%s, %s, %s, %s, %s, %s)
                    ON DUPLICATE KEY UPDATE
                        people_in_frame      = VALUES(people_in_frame),
                        occupied_seats       = VALUES(occupied_seats),
                        available_seats      = VALUES(available_seats),
                        occupancy_percentage = VALUES(occupancy_percentage),
                        over_capacity        = VALUES(over_capacity),
                        updated_at           = CURRENT_TIMESTAMP
                    """,
                    (
                        lib_id,
                        int(people_in_frame),
                        int(occupied_seats),
                        int(available_seats),
                        round(float(occupancy_percentage), 2),
                        over_flag,
                    ),
                )

                history_id = None
                if record_history:
                    cur.execute(
                        """
                        INSERT INTO occupancy_history (
                            library_id, total_seats, people_in_frame, occupied_seats,
                            available_seats, occupancy_percentage, over_capacity
                        )
                        VALUES (%s, %s, %s, %s, %s, %s, %s)
                        """,
                        (
                            lib_id,
                            effective_total,
                            int(people_in_frame),
                            int(occupied_seats),
                            int(available_seats),
                            round(float(occupancy_percentage), 2),
                            over_flag,
                        ),
                    )
                    history_id = cur.lastrowid

                cur.execute(
                    """
                    SELECT
                        l.id AS library_id,
                        l.library_name,
                        l.total_seats,
                        l.grace_period_seconds,
                        c.people_in_frame,
                        c.occupied_seats,
                        c.available_seats,
                        c.occupancy_percentage,
                        c.over_capacity,
                        c.updated_at
                    FROM library_config l
                    JOIN current_occupancy c ON c.library_id = l.id
                    WHERE l.id = %s
                    """,
                    (lib_id,),
                )
                result = cur.fetchone()
                result["history_id"] = history_id
                return result

    def save_stats(self, stats, record_history: bool = True, library_name: Optional[str] = None) -> dict:
        """Convenience wrapper accepting an `OccupancyStats` object from Module 4."""
        return self.save_occupancy(
            occupied_seats=stats.occupied_seats,
            available_seats=stats.available_seats,
            occupancy_percentage=stats.occupancy_percentage,
            people_in_frame=stats.people_in_frame,
            over_capacity=stats.over_capacity,
            total_seats=stats.total_seats,
            record_history=record_history,
            library_name=library_name,
        )

    def get_current_occupancy(self, library_name: Optional[str] = None) -> Optional[dict]:
        """Return the latest occupancy snapshot joined with library capacity."""
        name = library_name or self.library_name
        with connection_scope(self.config) as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT
                        l.id AS library_id,
                        l.library_name,
                        l.total_seats,
                        l.grace_period_seconds,
                        c.people_in_frame,
                        c.occupied_seats,
                        c.available_seats,
                        c.occupancy_percentage,
                        c.over_capacity,
                        c.updated_at
                    FROM library_config l
                    JOIN current_occupancy c ON c.library_id = l.id
                    WHERE l.library_name = %s
                    """,
                    (name,),
                )
                return cur.fetchone()

    def get_occupancy_history(self, limit: int = 50, library_name: Optional[str] = None) -> List[dict]:
        """Return the most recent `limit` occupancy history records (newest first)."""
        if limit < 1 or limit > 1000:
            raise ValueError("limit must be between 1 and 1000")
        name = library_name or self.library_name
        with connection_scope(self.config) as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT
                        h.id,
                        l.library_name,
                        h.total_seats,
                        h.people_in_frame,
                        h.occupied_seats,
                        h.available_seats,
                        h.occupancy_percentage,
                        h.over_capacity,
                        h.recorded_at
                    FROM occupancy_history h
                    JOIN library_config l ON l.id = h.library_id
                    WHERE l.library_name = %s
                    ORDER BY h.recorded_at DESC, h.id DESC
                    LIMIT %s
                    """,
                    (name, int(limit)),
                )
                return list(cur.fetchall())


def _validate_capacity(total_seats: int) -> None:
    if not isinstance(total_seats, int) or isinstance(total_seats, bool) or total_seats <= 0:
        raise ValueError("total_seats must be a positive whole number")


def _validate_grace(grace_period_seconds: float) -> None:
    if float(grace_period_seconds) < 0:
        raise ValueError("grace_period_seconds cannot be negative")
