-- ============================================================================
-- DL Assisted Seat Occupancy Monitoring for Library Reading Room
-- MySQL 8.x Database Schema (Standalone MySQL Server 8.0)
-- ============================================================================

-- 1. Create the database (safe to run multiple times)
CREATE DATABASE IF NOT EXISTS library_occupancy_db
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

USE library_occupancy_db;

-- 2. Library configuration & seating capacity
CREATE TABLE IF NOT EXISTS library_config (
    id                   INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    library_name         VARCHAR(100) NOT NULL UNIQUE,
    total_seats          INT UNSIGNED NOT NULL CHECK (total_seats > 0),
    grace_period_seconds DECIMAL(6,2) NOT NULL DEFAULT 5.00 CHECK (grace_period_seconds >= 0),
    updated_at           TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB;

-- 3. Current occupancy (always 1 latest row per library; updated in place)
CREATE TABLE IF NOT EXISTS current_occupancy (
    library_id           INT UNSIGNED PRIMARY KEY,
    people_in_frame      INT UNSIGNED NOT NULL DEFAULT 0,
    occupied_seats       INT UNSIGNED NOT NULL DEFAULT 0,
    available_seats      INT UNSIGNED NOT NULL DEFAULT 0,
    occupancy_percentage DECIMAL(5,2) NOT NULL DEFAULT 0.00,
    over_capacity        TINYINT(1) NOT NULL DEFAULT 0,
    updated_at           TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_current_library
        FOREIGN KEY (library_id) REFERENCES library_config(id)
        ON DELETE CASCADE
) ENGINE=InnoDB;

-- 4. Occupancy history (time-series log for monitoring and reports)
CREATE TABLE IF NOT EXISTS occupancy_history (
    id                   BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    library_id           INT UNSIGNED NOT NULL,
    total_seats          INT UNSIGNED NOT NULL,
    people_in_frame      INT UNSIGNED NOT NULL,
    occupied_seats       INT UNSIGNED NOT NULL,
    available_seats      INT UNSIGNED NOT NULL,
    occupancy_percentage DECIMAL(5,2) NOT NULL,
    over_capacity        TINYINT(1) NOT NULL DEFAULT 0,
    recorded_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_history_library_time (library_id, recorded_at),
    CONSTRAINT fk_history_library
        FOREIGN KEY (library_id) REFERENCES library_config(id)
        ON DELETE CASCADE
) ENGINE=InnoDB;

-- 5. Default seed data (safe to run multiple times; avoids duplicates)
INSERT INTO library_config (library_name, total_seats, grace_period_seconds)
VALUES ('Main Reading Room', 200, 5.00)
ON DUPLICATE KEY UPDATE library_name = VALUES(library_name);

INSERT IGNORE INTO current_occupancy (
    library_id,
    people_in_frame,
    occupied_seats,
    available_seats,
    occupancy_percentage,
    over_capacity
)
SELECT id, 0, 0, total_seats, 0.00, 0
FROM library_config
WHERE library_name = 'Main Reading Room';
