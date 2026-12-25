import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:library_occupancy_app/models/health_status.dart';
import 'package:library_occupancy_app/models/occupancy_history_item.dart';
import 'package:library_occupancy_app/models/occupancy_snapshot.dart';
import 'package:library_occupancy_app/services/api_exception.dart';
import 'package:library_occupancy_app/services/library_api_service.dart';
import 'package:library_occupancy_app/services/settings_storage.dart';
import 'package:library_occupancy_app/state/occupancy_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeApiService extends LibraryApiService {
  FakeApiService({super.baseUrl = 'http://10.0.2.2:5000'});

  OccupancySnapshot? nextSnapshot;
  List<OccupancyHistoryItem> nextHistory = const [];
  ApiException? currentError;
  ApiException? historyError;
  Completer<OccupancySnapshot>? pendingCompleter;
  int currentCalls = 0;
  int lastHistoryLimit = 0;

  @override
  Future<OccupancySnapshot> getCurrentOccupancy({String? libraryName}) async {
    currentCalls++;
    if (pendingCompleter != null) {
      return pendingCompleter!.future;
    }
    if (currentError != null) throw currentError!;
    return nextSnapshot!;
  }

  @override
  Future<OccupancyHistoryResponse> getOccupancyHistory({
    int limit = 50,
    String? libraryName,
  }) async {
    lastHistoryLimit = limit;
    if (historyError != null) throw historyError!;
    return OccupancyHistoryResponse(
      libraryName: 'Main Reading Room',
      count: nextHistory.length,
      limit: limit,
      records: nextHistory,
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

OccupancySnapshot _sampleSnapshot({int occupied = 20, int total = 200}) {
  return OccupancySnapshot(
    libraryId: 1,
    libraryName: 'Main Reading Room',
    totalSeats: total,
    gracePeriodSeconds: 5.0,
    peopleInFrame: occupied,
    occupiedSeats: occupied,
    availableSeats: total - occupied,
    occupancyPercentage: occupied / total * 100,
    overCapacity: false,
    updatedAt: DateTime(2026, 12, 24, 12, 30),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('initialize loads data and clears initial loading state', () async {
    final fake = FakeApiService()..nextSnapshot = _sampleSnapshot(occupied: 30);
    final prefs = await SharedPreferences.getInstance();
    final ctrl = OccupancyController(
      apiService: fake,
      storage: SettingsStorage(prefs: prefs),
      initialRefreshSeconds: 0,
    );
    addTearDown(ctrl.dispose);

    await ctrl.initialize();
    expect(ctrl.isInitialLoading, isFalse);
    expect(ctrl.hasData, isTrue);
    expect(ctrl.snapshot!.occupiedSeats, 30);
    expect(ctrl.errorMessage, isNull);
  });

  test('transient error preserves last known snapshot and marks stale', () async {
    final fake = FakeApiService()..nextSnapshot = _sampleSnapshot(occupied: 40);
    final prefs = await SharedPreferences.getInstance();
    final ctrl = OccupancyController(
      apiService: fake,
      storage: SettingsStorage(prefs: prefs),
      initialRefreshSeconds: 0,
    );
    addTearDown(ctrl.dispose);

    await ctrl.refresh(isInitial: true);
    expect(ctrl.snapshot!.occupiedSeats, 40);
    expect(ctrl.isStale, isFalse);

    fake.currentError = const ApiException(
      'Server offline',
      kind: ApiErrorKind.network,
    );
    await ctrl.refresh();

    expect(ctrl.snapshot!.occupiedSeats, 40);
    expect(ctrl.isStale, isTrue);
    expect(ctrl.errorMessage, 'Server offline');
  });

  test('prevents overlapping refresh requests', () async {
    final fake = FakeApiService()
      ..pendingCompleter = Completer<OccupancySnapshot>();
    final prefs = await SharedPreferences.getInstance();
    final ctrl = OccupancyController(
      apiService: fake,
      storage: SettingsStorage(prefs: prefs),
      initialRefreshSeconds: 0,
    );
    addTearDown(ctrl.dispose);

    final f1 = ctrl.refresh(isInitial: true);
    final f2 = ctrl.refresh();
    expect(fake.currentCalls, 1);

    fake.pendingCompleter!.complete(_sampleSnapshot(occupied: 5));
    await Future.wait([f1, f2]);
    expect(fake.currentCalls, 1);
  });

  test('applySettings persists normalized URL and updates history limit', () async {
    final fake = FakeApiService()..nextSnapshot = _sampleSnapshot(occupied: 12);
    final prefs = await SharedPreferences.getInstance();
    final storage = SettingsStorage(prefs: prefs);
    final ctrl = OccupancyController(
      apiService: fake,
      storage: storage,
      initialRefreshSeconds: 0,
    );
    addTearDown(ctrl.dispose);

    await ctrl.applySettings(
      baseUrl: 'http://192.168.1.50:5000/',
      refreshSeconds: 10,
    );
    expect(ctrl.baseUrl, 'http://192.168.1.50:5000');
    expect(ctrl.refreshSeconds, 10);
    expect(await storage.loadBaseUrl(), 'http://192.168.1.50:5000');
    expect(await storage.loadRefreshSeconds(), 10);

    await ctrl.setHistoryLimit(20);
    expect(fake.lastHistoryLimit, 20);
  });
}
