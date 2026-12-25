import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:library_occupancy_app/core/app_theme.dart';
import 'package:library_occupancy_app/models/health_status.dart';
import 'package:library_occupancy_app/models/library_config.dart';
import 'package:library_occupancy_app/models/occupancy_history_item.dart';
import 'package:library_occupancy_app/models/occupancy_snapshot.dart';
import 'package:library_occupancy_app/screens/librarian_config_screen.dart';
import 'package:library_occupancy_app/screens/librarian_dashboard_screen.dart';
import 'package:library_occupancy_app/services/api_exception.dart';
import 'package:library_occupancy_app/services/library_api_service.dart';
import 'package:library_occupancy_app/services/secure_credential_storage.dart';
import 'package:library_occupancy_app/services/settings_storage.dart';
import 'package:library_occupancy_app/state/librarian_controller.dart';
import 'package:library_occupancy_app/state/occupancy_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryCredentialStorage extends SecureCredentialStorage {
  String? storedKey;
  int saveCalls = 0;
  int deleteCalls = 0;

  @override
  Future<String?> readApiKey() async => storedKey;

  @override
  Future<void> saveApiKey(String apiKey) async {
    saveCalls++;
    storedKey = apiKey.trim();
  }

  @override
  Future<void> deleteApiKey() async {
    deleteCalls++;
    storedKey = null;
  }
}

class _FakeLibrarianApi extends LibraryApiService {
  _FakeLibrarianApi({super.baseUrl = 'http://10.0.2.2:5000'});

  LibraryConfig config = LibraryConfig(
    id: 1,
    libraryName: 'Main Reading Room',
    totalSeats: 200,
    gracePeriodSeconds: 5.0,
    updatedAt: DateTime(2026, 12, 24, 14, 0),
  );
  ApiException? getConfigError;
  ApiException? putConfigError;
  String? lastPutApiKey;
  String? lastQueryLibraryName;
  String? lastOccupancyLibraryName;
  String? lastHistoryLibraryName;
  int putCalls = 0;

  @override
  Future<HealthStatus> getHealth() async {
    return const HealthStatus(
      status: 'ok',
      database: 'connected',
      dbName: 'library_occupancy_db',
      serverVersion: '8.0.46',
    );
  }

  @override
  Future<LibraryConfig> getLibraryConfig({String? libraryName}) async {
    lastQueryLibraryName = libraryName;
    if (getConfigError != null) throw getConfigError!;
    return config;
  }

  @override
  Future<LibraryConfig> updateLibraryConfig({
    required String apiKey,
    String? libraryName,
    String? newLibraryName,
    int? totalSeats,
    double? gracePeriodSeconds,
  }) async {
    putCalls++;
    lastPutApiKey = apiKey;
    lastQueryLibraryName = libraryName;
    if (putConfigError != null) throw putConfigError!;
    config = LibraryConfig(
      id: config.id,
      libraryName: newLibraryName?.trim() ?? config.libraryName,
      totalSeats: totalSeats ?? config.totalSeats,
      gracePeriodSeconds: gracePeriodSeconds ?? config.gracePeriodSeconds,
      updatedAt: DateTime(2026, 12, 24, 14, 30),
    );
    return config;
  }

  @override
  Future<OccupancySnapshot> getCurrentOccupancy({String? libraryName}) async {
    lastOccupancyLibraryName = libraryName;
    return OccupancySnapshot(
      libraryId: 1,
      libraryName: config.libraryName,
      totalSeats: config.totalSeats,
      gracePeriodSeconds: config.gracePeriodSeconds,
      peopleInFrame: 10,
      occupiedSeats: 10,
      availableSeats: config.totalSeats - 10,
      occupancyPercentage: 10 / config.totalSeats * 100,
      overCapacity: false,
      updatedAt: DateTime(2026, 12, 24, 14, 30),
    );
  }

  @override
  Future<OccupancyHistoryResponse> getOccupancyHistory({
    int limit = 50,
    String? libraryName,
  }) async {
    lastHistoryLibraryName = libraryName;
    return OccupancyHistoryResponse(
      libraryName: config.libraryName,
      count: 1,
      limit: limit,
      records: [
        OccupancyHistoryItem(
          id: 1,
          libraryName: config.libraryName,
          totalSeats: config.totalSeats,
          peopleInFrame: 10,
          occupiedSeats: 10,
          availableSeats: config.totalSeats - 10,
          occupancyPercentage: 10 / config.totalSeats * 100,
          overCapacity: false,
          recordedAt: DateTime(2026, 12, 24, 14, 30),
        ),
      ],
    );
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('LibraryApiService config endpoints', () {
    test('getLibraryConfig sends optional library_name query', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/api/library/config');
        expect(request.url.queryParameters['library_name'], 'East Wing');
        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'ok',
            'data': {
              'id': 1,
              'library_name': 'East Wing',
              'total_seats': 120,
              'grace_period_seconds': 6.5,
              'updated_at': '2026-12-24T14:00:00',
            },
          }),
          200,
        );
      });

      final api = LibraryApiService(baseUrl: 'http://10.0.2.2:5000', client: client);
      final cfg = await api.getLibraryConfig(libraryName: 'East Wing');
      expect(cfg.libraryName, 'East Wing');
      expect(cfg.totalSeats, 120);
      expect(cfg.gracePeriodSeconds, 6.5);
    });

    test('updateLibraryConfig sends X-API-Key header and maps 401/409/503', () async {
      final okClient = MockClient((request) async {
        expect(request.method, 'PUT');
        expect(request.headers['X-API-Key'], 'valid-key');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['total_seats'], 150);
        expect(body['grace_period_seconds'], 8.0);
        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'Updated',
            'data': {
              'id': 1,
              'library_name': 'Main Reading Room',
              'total_seats': 150,
              'grace_period_seconds': 8.0,
              'updated_at': '2026-12-24T14:10:00',
            },
          }),
          200,
        );
      });

      final okApi = LibraryApiService(baseUrl: 'http://10.0.2.2:5000', client: okClient);
      final updated = await okApi.updateLibraryConfig(
        apiKey: 'valid-key',
        totalSeats: 150,
        gracePeriodSeconds: 8.0,
      );
      expect(updated.totalSeats, 150);

      for (final entry in {
        401: ApiErrorKind.unauthorized,
        409: ApiErrorKind.conflict,
        503: ApiErrorKind.serverUnavailable,
      }.entries) {
        final errClient = MockClient((_) async => http.Response(
              jsonEncode({'success': false, 'message': 'err ${entry.key}', 'data': null}),
              entry.key,
            ));
        final errApi = LibraryApiService(baseUrl: 'http://10.0.2.2:5000', client: errClient);
        await expectLater(
          errApi.updateLibraryConfig(apiKey: 'k', totalSeats: 100),
          throwsA(isA<ApiException>()
              .having((e) => e.kind, 'kind', entry.value)
              .having((e) => e.statusCode, 'statusCode', entry.key)),
        );
      }
    });
  });

  group('LibrarianController auth, persistence & active library_name', () {
    test('signIn verifies unchanged PUT returning 200 before storing key', () async {
      final api = _FakeLibrarianApi();
      final prefs = await SharedPreferences.getInstance();
      final occ = OccupancyController(
        apiService: api,
        storage: SettingsStorage(prefs: prefs),
        initialRefreshSeconds: 0,
      );
      final creds = _InMemoryCredentialStorage();
      final lib = LibrarianController(occupancyController: occ, credentialStorage: creds);
      addTearDown(occ.dispose);
      addTearDown(lib.dispose);

      final ok = await lib.signIn('secret-demo-key');
      expect(ok, isTrue);
      expect(api.putCalls, 1);
      expect(api.lastPutApiKey, 'secret-demo-key');
      expect(creds.saveCalls, 1);
      expect(creds.storedKey, 'secret-demo-key');
      expect(lib.isAuthenticated, isTrue);
    });

    test('signIn stores nothing on 401 or 503 failure', () async {
      for (final failure in const [
        ApiException('Unauthorized', kind: ApiErrorKind.unauthorized, statusCode: 401),
        ApiException('Not configured', kind: ApiErrorKind.serverUnavailable, statusCode: 503),
      ]) {
        final api = _FakeLibrarianApi()..putConfigError = failure;
        final prefs = await SharedPreferences.getInstance();
        final occ = OccupancyController(
          apiService: api,
          storage: SettingsStorage(prefs: prefs),
          initialRefreshSeconds: 0,
        );
        final creds = _InMemoryCredentialStorage();
        final lib = LibrarianController(occupancyController: occ, credentialStorage: creds);

        final ok = await lib.signIn('bad-key');
        expect(ok, isFalse);
        expect(creds.saveCalls, 0);
        expect(creds.storedKey, isNull);
        expect(lib.isAuthenticated, isFalse);
        expect(lib.authError, isNotNull);

        lib.dispose();
        occ.dispose();
      }
    });

    test('rename persists active library_name across requests and restart', () async {
      final api = _FakeLibrarianApi();
      final prefs = await SharedPreferences.getInstance();
      final storage = SettingsStorage(prefs: prefs);
      final occ = OccupancyController(
        apiService: api,
        storage: storage,
        initialRefreshSeconds: 0,
      );
      final creds = _InMemoryCredentialStorage()..storedKey = 'valid-key';
      final lib = LibrarianController(occupancyController: occ, credentialStorage: creds);
      addTearDown(occ.dispose);
      addTearDown(lib.dispose);

      await lib.initialize();
      final err = await lib.saveConfig(
        newLibraryName: 'Science Reading Hall',
        totalSeats: 160,
        gracePeriodSeconds: 7.5,
      );
      expect(err, isNull);
      expect(occ.activeLibraryName, 'Science Reading Hall');
      expect(await storage.loadActiveLibraryName(), 'Science Reading Hall');
      expect(api.lastOccupancyLibraryName, 'Science Reading Hall');
      expect(api.lastHistoryLibraryName, 'Science Reading Hall');

      // Simulate app restart with fresh OccupancyController reading storage
      final api2 = _FakeLibrarianApi();
      final occ2 = OccupancyController(
        apiService: api2,
        storage: storage,
        initialRefreshSeconds: 0,
      );
      addTearDown(occ2.dispose);
      await occ2.initialize();
      expect(occ2.activeLibraryName, 'Science Reading Hall');
      expect(api2.lastOccupancyLibraryName, 'Science Reading Hall');
      expect(api2.lastHistoryLibraryName, 'Science Reading Hall');
    });

    test('signOut clears stored API key', () async {
      final api = _FakeLibrarianApi();
      final prefs = await SharedPreferences.getInstance();
      final occ = OccupancyController(
        apiService: api,
        storage: SettingsStorage(prefs: prefs),
        initialRefreshSeconds: 0,
      );
      final creds = _InMemoryCredentialStorage()..storedKey = 'valid-key';
      final lib = LibrarianController(occupancyController: occ, credentialStorage: creds);
      addTearDown(occ.dispose);
      addTearDown(lib.dispose);

      await lib.initialize();
      expect(lib.isAuthenticated, isTrue);

      await lib.signOut();
      expect(lib.isAuthenticated, isFalse);
      expect(creds.deleteCalls, 1);
      expect(creds.storedKey, isNull);
    });
  });

  group('Librarian UI widgets', () {
    testWidgets('shows login view when signed out and authenticates', (tester) async {
      final api = _FakeLibrarianApi();
      final prefs = await SharedPreferences.getInstance();
      final occ = OccupancyController(
        apiService: api,
        storage: SettingsStorage(prefs: prefs),
        initialRefreshSeconds: 0,
      );
      final creds = _InMemoryCredentialStorage();
      final lib = LibrarianController(occupancyController: occ, credentialStorage: creds);
      addTearDown(occ.dispose);
      addTearDown(lib.dispose);

      await lib.initialize();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme(),
        home: LibrarianDashboardScreen(controller: lib),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Librarian Sign In'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'my-test-key');
      await tester.tap(find.text('Verify & Sign In'));
      await tester.pumpAndSettle();

      expect(find.text('API & Database Connected'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Edit Configuration'), 300);
      expect(find.text('Edit Configuration'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Recent Occupancy History'), 300);
      expect(find.text('Recent Occupancy History'), findsOneWidget);
    });

    testWidgets('config screen validates invalid values before saving', (tester) async {
      final api = _FakeLibrarianApi();
      final prefs = await SharedPreferences.getInstance();
      final occ = OccupancyController(
        apiService: api,
        storage: SettingsStorage(prefs: prefs),
        initialRefreshSeconds: 0,
      );
      final creds = _InMemoryCredentialStorage()..storedKey = 'valid-key';
      final lib = LibrarianController(occupancyController: occ, credentialStorage: creds);
      addTearDown(occ.dispose);
      addTearDown(lib.dispose);

      await lib.initialize();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme(),
        home: LibrarianConfigScreen(controller: lib),
      ));
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), '   ');
      await tester.enterText(fields.at(1), '0');
      await tester.enterText(fields.at(2), '-2');
      await tester.tap(find.text('Save Changes'));
      await tester.pump();

      expect(find.text('Library name cannot be empty.'), findsOneWidget);
      expect(find.text('Enter a whole number greater than 0.'), findsOneWidget);
      expect(
        find.text('Enter a non-negative number (e.g. 5 or 7.5).'),
        findsOneWidget,
      );
    });
  });
}
