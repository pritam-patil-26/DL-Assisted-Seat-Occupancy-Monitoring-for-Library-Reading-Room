# DL Assisted Seat Occupancy Monitoring for Library Reading Room

Final-year B.Tech Computer Science & Engineering project combining real-time computer vision, a Flask REST API, standalone MySQL Server 8.x, and a Material 3 Flutter Android application.

> **Scope note:** This system estimates occupancy by detecting and tracking people present in the reading room (`Available Seats = Total Capacity − Occupied Seats`). It does not track individual physical chairs.

---

## 1. System Architecture

```text
Laptop Webcam / Video File / RTSP CCTV
  → Module 1: Video Acquisition        (video_acquisition/camera.py)
  → Module 2: Video Processing         (video_processing/frame_processor.py)
  → Module 3: Detection & Tracking     (YOLO11n + BoT-SORT)
  → Module 4: Occupancy Calculation    (occupancy/occupancy_calculator.py, configurable grace period)
  → Background Sync Thread (--sync-db) (backend/occupancy_sync.py, non-blocking)
  → Module 6: Standalone MySQL 8.x     (database/ — library_occupancy_db)
  → Module 5: Flask REST API           (backend/app.py, backend/routes.py)
  → Module 7: Flutter Android App      (mobile_app/ — Student & Librarian portals)
```

---

## 2. Project Structure

```text
Smart_library_Occupancy_Monitoring_System/
├── config.py                      # Video source, YOLO11, BoT-SORT, capacity, grace settings
├── main.py                        # Detection + tracking + occupancy CLI (supports --sync-db)
├── requirements.txt               # Python dependencies
├── .env.example                   # Environment template (copy to .env; never commit .env)
├── video_acquisition/             # Module 1: webcam, video file, RTSP + reconnection
├── video_processing/              # Module 2: validation, frame skipping, resize, HUD overlay
├── detection/                     # Module 3: YOLO11 person detector (COCO class 0 only)
├── tracking/                      # Module 3: BoT-SORT tracker + botsort_library.yaml
├── models/                        # YOLO11 weights (yolo11n.pt)
├── occupancy/                     # Module 4: head-count occupancy + grace period calculator
├── database/                      # Module 6: schema.sql, db_config, db_connection, repository, init_db
├── backend/                       # Module 5: Flask app factory, REST routes, API config, sync writer
├── tests/                         # Python unit & live MySQL/Flask integration tests
└── mobile_app/                    # Module 7: Flutter Android app (Material 3)
    ├── lib/core/                  # Theme, settings, formatters
    ├── lib/models/                # ApiResponse, HealthStatus, OccupancySnapshot, History, LibraryConfig
    ├── lib/services/              # HTTP client, SharedPreferences, flutter_secure_storage
    ├── lib/state/                 # OccupancyController & LibrarianController
    ├── lib/widgets/               # Gauge card, KPI cards, fl_chart trend card, history tile, status views
    ├── lib/screens/               # HomeShell, StudentDashboard, LibrarianLogin/Dashboard/Config
    └── test/                      # Dart unit & widget tests
```

---

## 3. Prerequisites

| Component | Version / Notes |
| :--- | :--- |
| **Python** | 3.10+ (project venv currently uses Python `3.13.1`, CPU-mode PyTorch) |
| **MySQL Server** | Standalone **MySQL Server 8.x** (Windows service `MySQL80`, configured port `3307`; do **not** use XAMPP/MariaDB) |
| **MySQL GUI** | MySQL Workbench 8.0 (recommended) |
| **Flutter SDK** | `3.47.5` (Dart `3.13.4`) |
| **Android SDK** | Platform `android-35`+ / Android Studio + Java JDK |

---

## 4. Installation & Configuration

### A. Python Environment
```powershell
cd "E:\mega project\projectCode\Smart_library_Occupancy_Monitoring_System"
python -m venv venv
.\venv\Scripts\python.exe -m pip install -r requirements.txt
```

### B. Standalone MySQL 8.x Setup
Create a dedicated least-privilege database user in **MySQL Workbench 8.0** (connected as `root` on port `3307`):

```sql
CREATE DATABASE IF NOT EXISTS library_occupancy_db
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

CREATE USER IF NOT EXISTS 'lib_user'@'localhost'
    IDENTIFIED BY 'YOUR_STRONG_PASSWORD';

GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, INDEX
    ON library_occupancy_db.*
    TO 'lib_user'@'localhost';

FLUSH PRIVILEGES;
```

### C. Environment File (`.env`)
Copy `.env.example` to `.env` and fill in your local values (**never commit `.env` or share secrets**):

```powershell
Copy-Item .env.example .env
```

Required keys:
- `DB_HOST=127.0.0.1`
- `DB_PORT=3307`
- `DB_NAME=library_occupancy_db`
- `DB_USER=lib_user`
- `DB_PASSWORD=<your local lib_user password>`
- `DB_CONNECT_TIMEOUT=5`
- `API_HOST=0.0.0.0`
- `API_PORT=5000`
- `API_DEBUG=false`
- `API_KEY=<strong random key for PUT /api/library/config>` *(if empty, `PUT` fails closed with HTTP `503`)*
- `LIBRARY_NAME=Main Reading Room` *(must match the `library_name` stored in MySQL `library_config`)*
- `DB_SYNC_CURRENT_INTERVAL=2.0`
- `DB_SYNC_HISTORY_INTERVAL=30.0`
- `DB_SYNC_MIN_HISTORY_COOLDOWN=5.0`

Initialize the schema and default seed row (safe to run multiple times):
```powershell
.\venv\Scripts\python.exe -m database.init_db
```
*(Or import `database/schema.sql` via MySQL Workbench.)*

### D. Flutter Dependencies
```powershell
cd "E:\mega project\projectCode\Smart_library_Occupancy_Monitoring_System\mobile_app"
flutter pub get
```

---

## 5. Running the Complete System

**Terminal 1 — Start the Flask Backend API** (ensure Windows service `MySQL80` is running):
```powershell
cd "E:\mega project\projectCode\Smart_library_Occupancy_Monitoring_System"
.\venv\Scripts\python.exe -m backend.app
```

**Terminal 2 — Start Live Webcam Detection with Background MySQL Sync:**
```powershell
cd "E:\mega project\projectCode\Smart_library_Occupancy_Monitoring_System"
.\venv\Scripts\python.exe main.py --sync-db
```

Useful `main.py` options:
- `--source-type webcam | video | rtsp` (defaults to `webcam`)
- `--video path/to/video.mp4`
- `--capacity 200 --grace 5`
- `--no-display --no-save --max-frames 30` (quick headless test)
- Window keys: `q` / `ESC` quit · `p` pause/resume · `s` save snapshot to `output/`

**Terminal 3 — Run the Flutter Android App:**
```powershell
cd "E:\mega project\projectCode\Smart_library_Occupancy_Monitoring_System\mobile_app"
flutter run
```
- **Android Emulator:** default URL is `http://10.0.2.2:5000`.
- **Physical Android Phone (same Wi-Fi):** tap the gear icon (⚙) in the Student tab and enter `http://<YOUR_LAPTOP_LAN_IP>:5000`, then tap **Test Connection** → **Save & Refresh**.
- **Librarian Login:** open the **Librarian** tab and enter your `.env` `API_KEY`. The key is verified with Flask (`PUT /api/library/config` returning `200`) before being stored encrypted in Android Keystore via `flutter_secure_storage`.

---

## 6. REST API Endpoints

All responses use a uniform JSON envelope:
```json
{
  "success": true,
  "message": "...",
  "data": {}
}
```

| Method | Endpoint | Auth | Description |
| :--- | :--- | :--- | :--- |
| `GET` | `/api/health` | Public | Checks Flask and live MySQL connectivity (`200` / `503`) |
| `GET` | `/api/occupancy/current` | Public | Latest occupancy snapshot (`?library_name=...` optional) |
| `GET` | `/api/occupancy/history` | Public | Historical records, newest → oldest (`?limit=50`, range `1..1000`, `?library_name=...` optional) |
| `GET` | `/api/library/config` | Public | Current `library_name`, `total_seats`, `grace_period_seconds` |
| `PUT` | `/api/library/config` | `X-API-Key` | Updates `total_seats` (`int > 0`), `grace_period_seconds` (`>= 0`), and/or `library_name` (`1..100` chars). Recalculates `current_occupancy` atomically when capacity changes. Fails closed (`503`) if `API_KEY` is unset; returns `401` on invalid/missing key. |

> **Important note on renaming the reading room:** The Flutter app persists a renamed `library_name` locally and passes `?library_name=...` to every API request. If you permanently rename the library via the app (e.g., to `TKIET Library`), also update `LIBRARY_NAME` in `.env` so `main.py --sync-db` and default API calls target the same row instead of creating a duplicate entry.

---

## 7. Building & Installing the Android APK

Build debug APK:
```powershell
cd "E:\mega project\projectCode\Smart_library_Occupancy_Monitoring_System\mobile_app"
flutter build apk --debug
```

Output location:
```text
mobile_app\build\app\outputs\flutter-apk\app-debug.apk
```

Install via ADB on a running emulator or USB-connected Android phone:
```powershell
adb install -r "E:\mega project\projectCode\Smart_library_Occupancy_Monitoring_System\mobile_app\build\app\outputs\flutter-apk\app-debug.apk"
```

---

## 8. Testing Commands

**Python (Modules 1–4, MySQL integration, Flask API & sync writer):**
```powershell
cd "E:\mega project\projectCode\Smart_library_Occupancy_Monitoring_System"
.\venv\Scripts\python.exe -m unittest discover -s tests -v
```

**Flutter (static analysis & unit/widget tests):**
```powershell
cd "E:\mega project\projectCode\Smart_library_Occupancy_Monitoring_System\mobile_app"
flutter analyze
flutter test
```

---

## 9. Troubleshooting

- **MySQL connection refused on port 3307:** Start the Windows service `MySQL80` (`services.msc` or `Start-Service MySQL80`).
- **Flask `PUT /api/library/config` returns `503`:** Ensure `API_KEY` is set in `.env` and restart `python -m backend.app`.
- **Android Emulator cannot reach Flask:** Verify Flask runs on `0.0.0.0:5000` and use `http://10.0.2.2:5000`.
- **Physical phone cannot reach Flask:** Connect phone and laptop to the same Wi-Fi, allow TCP port `5000` in Windows Defender Firewall, and use `http://<LAN_IP>:5000`.
- **Cross-drive Kotlin cache error on Windows:** Already fixed via `kotlin.incremental=false` and `-Xmx2G` in `mobile_app/android/gradle.properties`.
- **Camera busy error:** Close Teams/Zoom/browser camera tabs before running `main.py --sync-db`.
