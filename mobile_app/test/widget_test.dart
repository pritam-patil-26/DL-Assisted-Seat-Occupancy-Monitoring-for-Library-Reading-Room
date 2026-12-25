import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:library_occupancy_app/core/app_settings.dart';
import 'package:library_occupancy_app/core/formatters.dart';
import 'package:library_occupancy_app/main.dart';
import 'package:library_occupancy_app/models/health_status.dart';
import 'package:library_occupancy_app/models/occupancy_history_item.dart';
import 'package:library_occupancy_app/models/occupancy_snapshot.dart';
import 'package:library_occupancy_app/services/api_exception.dart';
import 'package:library_occupancy_app/services/library_api_service.dart';
import 'package:library_occupancy_app/services/secure_credential_storage.dart';
import 'package:library_occupancy_app/services/settings_storage.dart';
import 'package:library_occupancy_app/state/librarian_controller.dart';
import 'package:library_occupancy_app/state/occupancy_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubApiService extends LibraryApiService {
  _StubApiService({super.baseUrl = 'http://10.0.2.2:5000'});

  OccupancySnapshot? snapshot;
  List<OccupancyHistoryItem> history = const [];
  ApiException? error;

  @override
  Future<OccupancySnapshot> getCurrentOccupancy({String? libraryName}) async {
    if (error != null) throw error!;
    return snapshot!;
  }

  @override
  Future<OccupancyHistoryResponse> getOccupancyHistory({
    int limit = 50,
    String? libraryName,
  }) async {
    return OccupancyHistoryResponse(
      libraryName: 'Main Reading Room',
      count: history.length,
      limit: limit,
      records: history,
    );
  }

  @override
  Future<HealthStatus> getHealth() async {
    return const HealthStatus(
      status: 'ok',
      database: 'connected',
      dbName: 'library_occupancy_db',
      serverVersion: '8.0.46',
    );
  }
}

class _StubCredentialStorage extends SecureCredentialStorage {
  @override
  Future<String?> readApiKey() async => null;

  @override
  Future<void> saveApiKey(String apiKey) async {}

  @override
  Future<void> deleteApiKey() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Core utilities', () {
    test('AppSettings.normalizeBaseUrl handles emulator and LAN URLs', () {
      expect(
        AppSettings.normalizeBaseUrl('http://10.0.2.2:5000/'),
        'http://10.0.2.2:5000',
      );
      expect(
        AppSettings.normalizeBaseUrl('  http://192.168.1.50:5000  '),
        'http://192.168.1.50:5000',
      );
      expect(() => AppSettings.normalizeBaseUrl(''), throwsFormatException);
      expect(() => AppSettings.normalizeBaseUrl('ftp://host:5000'), throwsFormatException);
    });

    test('Formatters return expected occupancy status labels', () {
      expect(Formatters.occupancyStatus(25), 'Seats Available');
      expect(Formatters.occupancyStatus(65), 'Filling Up');
      expect(Formatters.occupancyStatus(90), 'Nearly Full');
      expect(Formatters.occupancyStatus(100, overCapacity: true), 'Over Capacity');
    });
  });

  group('StudentDashboardScreen', () {
    testWidgets('shows loading view before initial API response', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final ctrl = OccupancyController(
        apiService: _StubApiService(),
        storage: SettingsStorage(prefs: prefs),
        initialRefreshSeconds: 0,
      );
      final lib = LibrarianController(
        occupancyController: ctrl,
        credentialStorage: _StubCredentialStorage(),
      );
      addTearDown(ctrl.dispose);
      addTearDown(lib.dispose);
      await lib.initialize();

      await tester.pumpWidget(LibraryOccupancyApp(
        controller: ctrl,
        librarianController: lib,
      ));
      expect(find.text('Loading live library occupancy...'), findsOneWidget);
    });

    testWidgets('renders live metrics, gauge, empty history, and chart toggle',
        (tester) async {
      final stub = _StubApiService()
        ..snapshot = OccupancySnapshot(
          libraryId: 1,
          libraryName: 'Main Reading Room',
          totalSeats: 200,
          gracePeriodSeconds: 5.0,
          peopleInFrame: 47,
          occupiedSeats: 49,
          availableSeats: 151,
          occupancyPercentage: 24.5,
          overCapacity: false,
          updatedAt: DateTime(2026, 12, 24, 12, 40),
        );
      final prefs = await SharedPreferences.getInstance();
      final ctrl = OccupancyController(
        apiService: stub,
        storage: SettingsStorage(prefs: prefs),
        initialRefreshSeconds: 0,
      );
      final lib = LibrarianController(
        occupancyController: ctrl,
        credentialStorage: _StubCredentialStorage(),
      );
      addTearDown(ctrl.dispose);
      addTearDown(lib.dispose);

      await ctrl.refresh(isInitial: true);
      await lib.initialize();
      await tester.pumpWidget(LibraryOccupancyApp(
        controller: ctrl,
        librarianController: lib,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Main Reading Room'), findsOneWidget);
      expect(find.text('Seats Available'), findsOneWidget);
      expect(find.text('200'), findsOneWidget);
      expect(find.text('151'), findsOneWidget);
      expect(find.text('49'), findsOneWidget);
      expect(find.text('47'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('No occupancy history recorded yet.'),
        250,
        scrollable: find.descendant(
          of: find.byType(IndexedStack),
          matching: find.byType(Scrollable),
        ).first,
      );
      expect(find.text('No occupancy history recorded yet.'), findsOneWidget);

      // Toggle Percentage -> Seats
      await tester.tap(find.text('Seats'));
      await tester.pump();
      expect(find.text('Occupancy Trend'), findsOneWidget);
    });

    testWidgets('renders chart with history records and supports stale error banner',
        (tester) async {
      final stub = _StubApiService()
        ..snapshot = OccupancySnapshot(
          libraryId: 1,
          libraryName: 'Main Reading Room',
          totalSeats: 100,
          gracePeriodSeconds: 5.0,
          peopleInFrame: 70,
          occupiedSeats: 70,
          availableSeats: 30,
          occupancyPercentage: 70.0,
          overCapacity: false,
          updatedAt: DateTime(2026, 12, 24, 12, 40),
        )
        ..history = [
          OccupancyHistoryItem(
            id: 2,
            libraryName: 'Main Reading Room',
            totalSeats: 100,
            peopleInFrame: 70,
            occupiedSeats: 70,
            availableSeats: 30,
            occupancyPercentage: 70.0,
            overCapacity: false,
            recordedAt: DateTime(2026, 12, 24, 12, 40),
          ),
          OccupancyHistoryItem(
            id: 1,
            libraryName: 'Main Reading Room',
            totalSeats: 100,
            peopleInFrame: 50,
            occupiedSeats: 50,
            availableSeats: 50,
            occupancyPercentage: 50.0,
            overCapacity: false,
            recordedAt: DateTime(2026, 12, 24, 12, 30),
          ),
        ];
      final prefs = await SharedPreferences.getInstance();
      final ctrl = OccupancyController(
        apiService: stub,
        storage: SettingsStorage(prefs: prefs),
        initialRefreshSeconds: 0,
      );
      final lib = LibrarianController(
        occupancyController: ctrl,
        credentialStorage: _StubCredentialStorage(),
      );
      addTearDown(ctrl.dispose);
      addTearDown(lib.dispose);

      await ctrl.refresh(isInitial: true);
      await lib.initialize();
      await tester.pumpWidget(LibraryOccupancyApp(
        controller: ctrl,
        librarianController: lib,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Filling Up'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('2 records shown'),
        250,
        scrollable: find.descendant(
          of: find.byType(IndexedStack),
          matching: find.byType(Scrollable),
        ).first,
      );
      expect(find.text('2 records shown'), findsOneWidget);

      // Simulate transient offline failure -> keeps data + shows stale banner
      stub.error = const ApiException('Backend unreachable', kind: ApiErrorKind.network);
      await ctrl.refresh();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.textContaining('Showing last known data.'),
        -250,
        scrollable: find.descendant(
          of: find.byType(IndexedStack),
          matching: find.byType(Scrollable),
        ).first,
      );
      expect(find.textContaining('Showing last known data.'), findsOneWidget);
      expect(find.text('70'), findsNWidgets(2)); // occupied & in frame
    });

    testWidgets('shows error view with Retry and opens connection settings sheet',
        (tester) async {
      final stub = _StubApiService()
        ..error = const ApiException('Cannot reach Flask', kind: ApiErrorKind.network);
      final prefs = await SharedPreferences.getInstance();
      final ctrl = OccupancyController(
        apiService: stub,
        storage: SettingsStorage(prefs: prefs),
        initialRefreshSeconds: 0,
      );
      final lib = LibrarianController(
        occupancyController: ctrl,
        credentialStorage: _StubCredentialStorage(),
      );
      addTearDown(ctrl.dispose);
      addTearDown(lib.dispose);

      await ctrl.refresh(isInitial: true);
      await lib.initialize();
      await tester.pumpWidget(LibraryOccupancyApp(
        controller: ctrl,
        librarianController: lib,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Unable to load occupancy data'), findsOneWidget);
      expect(find.text('Cannot reach Flask'), findsOneWidget);

      // Open connection settings sheet
      await tester.tap(find.byTooltip('Connection settings'));
      await tester.pumpAndSettle();

      expect(find.text('Connection & Refresh Settings'), findsOneWidget);
      expect(find.text('Test Connection'), findsOneWidget);

      // Validate invalid URL
      await tester.enterText(find.byType(TextFormField), 'invalid-url');
      await tester.tap(find.text('Save & Refresh'));
      await tester.pump();
      expect(find.textContaining('http:// or https://'), findsOneWidget);
    });

    testWidgets('HomeShell switches between Student and Librarian tabs',
        (tester) async {
      final stub = _StubApiService()
        ..snapshot = OccupancySnapshot(
          libraryId: 1,
          libraryName: 'TKIET Library',
          totalSeats: 200,
          gracePeriodSeconds: 5.0,
          peopleInFrame: 4,
          occupiedSeats: 4,
          availableSeats: 196,
          occupancyPercentage: 2.0,
          overCapacity: false,
          updatedAt: DateTime(2026, 12, 24, 14, 0),
        );
      final prefs = await SharedPreferences.getInstance();
      final occ = OccupancyController(
        apiService: stub,
        storage: SettingsStorage(prefs: prefs),
        initialRefreshSeconds: 0,
      );
      final lib = LibrarianController(
        occupancyController: occ,
        credentialStorage: _StubCredentialStorage(),
      );
      addTearDown(occ.dispose);
      addTearDown(lib.dispose);

      await occ.refresh(isInitial: true);
      await lib.initialize();

      await tester.pumpWidget(LibraryOccupancyApp(
        controller: occ,
        librarianController: lib,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Student'), findsOneWidget);
      expect(find.text('Librarian'), findsOneWidget);
      expect(find.text('TKIET Library'), findsOneWidget);

      await tester.tap(find.text('Librarian'));
      await tester.pumpAndSettle();
      expect(find.text('Librarian Sign In'), findsOneWidget);

      await tester.tap(find.text('Student'));
      await tester.pumpAndSettle();
      expect(find.text('TKIET Library'), findsOneWidget);
    });
  });
}
