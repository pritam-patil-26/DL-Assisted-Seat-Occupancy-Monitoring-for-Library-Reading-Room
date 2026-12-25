import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:library_occupancy_app/services/api_exception.dart';
import 'package:library_occupancy_app/services/library_api_service.dart';

void main() {
  group('LibraryApiService', () {
    test('getHealth parses healthy response', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/api/health');
        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'API and database are healthy.',
            'data': {
              'status': 'ok',
              'database': 'connected',
              'db_name': 'library_occupancy_db',
              'server_version': '8.0.46',
            },
          }),
          200,
        );
      });

      final service = LibraryApiService(
        baseUrl: 'http://10.0.2.2:5000',
        client: client,
      );
      final health = await service.getHealth();
      expect(health.isHealthy, isTrue);
      expect(health.dbName, 'library_occupancy_db');
      expect(health.serverVersion, '8.0.46');
    });

    test('getCurrentOccupancy parses real backend schema', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/api/occupancy/current');
        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'Occupancy retrieved successfully.',
            'data': {
              'library_id': 1,
              'library_name': 'Main Reading Room',
              'total_seats': 200,
              'grace_period_seconds': 5.0,
              'people_in_frame': 12,
              'occupied_seats': 15,
              'available_seats': 185,
              'occupancy_percentage': 7.5,
              'over_capacity': false,
              'updated_at': '2026-12-24T12:30:00',
            },
          }),
          200,
        );
      });

      final service = LibraryApiService(
        baseUrl: 'http://10.0.2.2:5000',
        client: client,
      );
      final snap = await service.getCurrentOccupancy();
      expect(snap.libraryName, 'Main Reading Room');
      expect(snap.totalSeats, 200);
      expect(snap.occupiedSeats, 15);
      expect(snap.availableSeats, 185);
      expect(snap.peopleInFrame, 12);
      expect(snap.occupancyPercentage, 7.5);
      expect(snap.overCapacity, isFalse);
      expect(snap.updatedAt, isNotNull);
    });

    test('getOccupancyHistory sends limit query and parses records', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/api/occupancy/history');
        expect(request.url.queryParameters['limit'], '20');
        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'Occupancy history retrieved successfully.',
            'data': {
              'library_name': 'Main Reading Room',
              'count': 1,
              'limit': 20,
              'records': [
                {
                  'id': 11,
                  'library_name': 'Main Reading Room',
                  'total_seats': 200,
                  'people_in_frame': 4,
                  'occupied_seats': 4,
                  'available_seats': 196,
                  'occupancy_percentage': 2.0,
                  'over_capacity': false,
                  'recorded_at': '2026-12-24T12:30:00',
                },
              ],
            },
          }),
          200,
        );
      });

      final service = LibraryApiService(
        baseUrl: 'http://10.0.2.2:5000',
        client: client,
      );
      final history = await service.getOccupancyHistory(limit: 20);
      expect(history.count, 1);
      expect(history.records.first.occupiedSeats, 4);
    });

    test('maps HTTP 503 and 404 to typed ApiException', () async {
      final c503 = MockClient((_) async => http.Response(
            jsonEncode({
              'success': false,
              'message': 'Database is temporarily unavailable.',
              'data': null,
            }),
            503,
          ));
      final s503 = LibraryApiService(baseUrl: 'http://10.0.2.2:5000', client: c503);
      await expectLater(
        s503.getCurrentOccupancy(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.serverUnavailable)
            .having((e) => e.statusCode, 'statusCode', 503)),
      );

      final c404 = MockClient((_) async => http.Response(
            jsonEncode({
              'success': false,
              'message': 'No occupancy record found.',
              'data': null,
            }),
            404,
          ));
      final s404 = LibraryApiService(baseUrl: 'http://10.0.2.2:5000', client: c404);
      await expectLater(
        s404.getCurrentOccupancy(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.notFound)),
      );
    });

    test('handles malformed JSON, SocketException, and timeout', () async {
      final cBad = MockClient((_) async => http.Response('not-json', 200));
      final sBad = LibraryApiService(baseUrl: 'http://10.0.2.2:5000', client: cBad);
      await expectLater(
        sBad.getCurrentOccupancy(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.invalidResponse)),
      );

      final cNet = MockClient((_) async => throw const SocketException('refused'));
      final sNet = LibraryApiService(baseUrl: 'http://10.0.2.2:5000', client: cNet);
      await expectLater(
        sNet.getCurrentOccupancy(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.network)),
      );

      final cSlow = MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        return http.Response('{}', 200);
      });
      final sSlow = LibraryApiService(
        baseUrl: 'http://10.0.2.2:5000',
        client: cSlow,
        timeout: const Duration(milliseconds: 25),
      );
      await expectLater(
        sSlow.getCurrentOccupancy(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.timeout)),
      );
    });
  });
}
