# DL Assisted Seat Occupancy Monitoring for Library

## 1. About the Project

The **DL Assisted Seat Occupancy Monitoring System** is a final-year B.Tech project that helps students check library seat availability using a mobile application.

The system uses a camera and YOLO deep learning model to detect people in the library and calculate the current occupancy.

Students can check available seats without physically visiting the library.

## 2. Main Features

- Real-time people detection using YOLO.
- Live video processing using OpenCV.
- Automatic occupancy calculation.
- Display total, occupied, and available seats.
- Student mobile application.
- Librarian dashboard.
- MySQL database for storing occupancy information.
- Flask REST API for communication between modules.

## 3. Technologies Used

| Technology | Purpose |
|---|---|
| Python | Main programming language |
| YOLO11 | Person detection |
| OpenCV | Video processing |
| PyTorch | Deep learning model |
| Flask | Backend API |
| MySQL 8.x | Database |
| Flutter | Android application |
| Dart | Mobile app development |

## 4. How the System Works

1. A camera captures live video of the library.
2. OpenCV processes the video frames.
3. YOLO detects people present in the reading room.
4. The system calculates occupied and available seats.
5. Flask sends the occupancy information to MySQL.
6. The Flutter application retrieves the latest information through the API.
7. Students and librarians can view library occupancy.

**Calculation:**

Available Seats = Total Seats - Occupied Seats

*Note: The current implementation estimates occupancy using the number of detected people. It does not identify individual physical chairs.*

## 5. Project Modules

1. Video Acquisition Module – Captures video from a webcam, video file, or CCTV.
2. Video Processing Module – Processes video frames using OpenCV.
3. Detection and Tracking Module – Detects and tracks people using YOLO11 and BoT-SORT.
4. Occupancy Calculation Module – Calculates occupied and available seats.
5. Flask Backend Module – Provides APIs for communication.
6. MySQL Database Module – Stores library and occupancy information.
7. Flutter Mobile Application – Provides Student and Librarian interfaces.

## 6. Project Setup

### Requirements

- Python 3.10 or above
- MySQL Server 8.x
- Flutter SDK
- Android Studio or VS Code
- Android Emulator or Android Phone

### Step 1: Setup Python

Open the terminal in the project folder:

```powershell
python -m venv venv
```

Install dependencies:

```powershell
.\venv\Scripts\python.exe -m pip install -r requirements.txt
```

### Step 2: Setup MySQL

Start the standalone MySQL Server.

Create the database:

```sql
CREATE DATABASE library_occupancy_db;
```

Copy `.env.example` to `.env` and configure your database username, password, and other settings.

Initialize the database:

```powershell
.\venv\Scripts\python.exe -m database.init_db
```

### Step 3: Setup Flutter

Open the mobile application folder:

```powershell
cd mobile_app
flutter pub get
```

## 7. Run the Project

Run each component in a separate terminal.

**Terminal 1 – Start Flask Backend**

```powershell
python -m backend.app
```

**Terminal 2 – Start Occupancy Detection**

```powershell
python main.py --sync-db
```

**Terminal 3 – Start Android Application**

```powershell
cd mobile_app
flutter run
```

For an Android emulator, the default API address is:

```text
http://10.0.2.2:5000
```

## 8. Testing

Run Python tests:

```powershell
python -m unittest discover -s tests -v
```

Check Flutter code:

```powershell
flutter analyze
```

Run Flutter tests:

```powershell
flutter test
```

## 9. Project Objective

The main objective of this project is to reduce students' time spent searching for available seats and make library occupancy monitoring easier through deep learning, database integration, and a mobile application.
