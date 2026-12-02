import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:srolanhcity/data/repositories/report_repository.dart';
import 'package:srolanhcity/data/services/civic_backend_api_service.dart';
import 'package:srolanhcity/data/services/local_storage_service.dart';
import 'package:srolanhcity/domain/models/report_models.dart';
import 'package:srolanhcity/ui/core/widgets/platform_image.dart';
import 'package:srolanhcity/ui/core/widgets/report_photo.dart';

class _MemoryStorage extends LocalStorageService {
  Map<String, dynamic>? saved;

  @override
  Future<Map<String, dynamic>?> readState() async => saved;

  @override
  Future<void> writeState(Map<String, dynamic> data) async {
    saved = jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
  }
}

CivicReport _sampleReport({String id = '#SC-20481'}) => CivicReport(
  id: id,
  category: IssueCategory.pothole,
  khmerTitle: 'តេស្ត',
  englishTitle: 'Test',
  description: 'desc',
  khmerLocation: 'PP',
  englishLocation: 'PP',
  coordinates: const LatLng(11.55, 104.92),
  roadClass: RoadClass.secondary,
  severity: 3,
  affectedCitizens: 1,
  status: ReportStatus.submitted,
  khmerAgency: '',
  englishAgency: '',
  createdAt: DateTime.utc(2026, 12, 1, 10),
  timeline: const [],
);

void main() {
  testWidgets(
    'buildLocalImageWidget uses NetworkImage for https:// URLs',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: buildLocalImageWidget(
              path: 'https://r2.example.com/reports/SC-100/photo.jpg',
              width: 80,
              height: 80,
              errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
            ),
          ),
        ),
      );

      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<NetworkImage>());
      expect(
        (image.image as NetworkImage).url,
        'https://r2.example.com/reports/SC-100/photo.jpg',
      );
    },
  );

  test(
    'CivicReport.fromJson prefers presigned photoUrl when localPhotoPath is storage key or empty',
    () {
      final fromStorageKey = CivicReport.fromJson(<String, dynamic>{
        'id': '#SC-30001',
        'category': 'pothole',
        'khmerTitle': 'រណ្តៅផ្លូវ',
        'englishTitle': 'Pothole',
        'khmerLocation': 'ភ្នំពេញ',
        'englishLocation': 'Phnom Penh',
        'lat': 11.5564,
        'lng': 104.9282,
        'severity': 4,
        'localPhotoPath': 'reports/SC-30001/abc.jpg',
        'photoUrl': 'https://r2.example.com/reports/SC-30001/abc.jpg?sig=1',
        'resolvedAfterAssetPath': 'reports/SC-30001/after/def.jpg',
        'resolvedAfterPhotoUrl':
            'https://r2.example.com/reports/SC-30001/after/def.jpg?sig=2',
        'createdAt': '2026-12-01T10:00:00Z',
      });
      expect(
        fromStorageKey.localPhotoPath,
        'https://r2.example.com/reports/SC-30001/abc.jpg?sig=1',
      );
      expect(
        fromStorageKey.resolvedAfterAssetPath,
        'https://r2.example.com/reports/SC-30001/after/def.jpg?sig=2',
      );
    },
  );

  test(
    'fetchReportMarkers, fetchReportDetail, and client_report_id sync work end-to-end',
    () async {
      String? capturedClientReportId;
      final requestedPaths = <String>[];

      final jsonHeaders = <String, String>{
        'content-type': 'application/json; charset=utf-8',
      };
      final mockHttp = MockClient((request) async {
        requestedPaths.add('${request.method} ${request.url.path}');
        if (request.method == 'POST' && request.url.path == '/api/v1/auth/guest') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'access_token': 'guest-jwt-123',
              'token_type': 'bearer',
              'role': 'guest',
              'user_id': 'u-1',
            }),
            201,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/reports/markers') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'markers': [
                <String, dynamic>{
                  'id': '#SC-20481',
                  'lat': 11.5564,
                  'lng': 104.9282,
                  'category': 'pothole',
                  'status': 'crewDispatched',
                  'severity': 4,
                  'priorityLevel': 4,
                  'khmerTitle': 'រណ្តៅផ្លូវជ្រៅ',
                  'englishTitle': 'Deep pothole',
                  'provinceCode': 'phnom_penh',
                  'affectedCitizens': 11,
                  'photoAssetPath': 'assets/pothole-before.jpg',
                  'createdAt': '2026-12-01T10:00:00Z',
                },
              ],
              'clusters': <dynamic>[],
              'zoom_tier': 'single',
              'total_in_viewport': 1,
              'truncated': false,
            }),
            200,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/reports/%23SC-20481') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': '#SC-20481',
              'category': 'pothole',
              'khmerTitle': 'រណ្តៅផ្លូវជ្រៅ',
              'englishTitle': 'Deep pothole',
              'description': 'Full hydrated description',
              'khmerLocation': 'មហាវិថីព្រះនរោត្តម',
              'englishLocation': 'Norodom Blvd',
              'lat': 11.5564,
              'lng': 104.9282,
              'severity': 4,
              'affectedCitizens': 11,
              'status': 'crewDispatched',
              'photoAssetPath': 'assets/pothole-before.jpg',
              'photoUrl': 'https://r2.example.com/reports/SC-20481/demo.jpg',
              'createdAt': '2026-12-01T10:00:00Z',
              'timeline': [
                <String, dynamic>{
                  'stage': 'submitted',
                  'khmerTitle': 'បានទទួល',
                  'englishTitle': 'Received',
                  'complete': true,
                },
              ],
              'citizenComments': <dynamic>[],
            }),
            200,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'GET' && request.url.path == '/api/v1/alerts') {
          return http.Response(
            jsonEncode(<String, dynamic>{'items': []}),
            200,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'POST' && request.url.path == '/api/v1/reports') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          capturedClientReportId = body['client_report_id'] as String?;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': '#SC-99901',
              'clientReportId': capturedClientReportId,
              'category': 'pothole',
              'khmerTitle': 'តេស្ត',
              'englishTitle': 'Test',
              'khmerLocation': 'PP',
              'englishLocation': 'PP',
              'lat': 11.55,
              'lng': 104.92,
              'severity': 3,
              'createdAt': '2026-12-01T10:00:00Z',
            }),
            201,
            headers: jsonHeaders,
          );
        }
        return http.Response('{}', 404, headers: jsonHeaders);
      });

      final api = CivicBackendApiService(
        baseUrl: 'https://api.example.com',
        httpClient: mockHttp,
      );
      final repo = ReportRepository(
        initialReports: const [],
        apiService: api,
      );

      await repo.refreshMapMarkers();
      expect(requestedPaths, contains('GET /api/v1/reports/markers'));
      expect(repo.reports.length, 1);
      expect(repo.reports.first.id, '#SC-20481');
      expect(repo.reports.first.timeline, isEmpty);

      final detailed = await repo.loadReportDetail('#SC-20481');
      expect(detailed, isNotNull);
      expect(detailed!.description, 'Full hydrated description');
      expect(
        detailed.localPhotoPath,
        'https://r2.example.com/reports/SC-20481/demo.jpg',
      );
      expect(repo.reports.first.timeline, hasLength(1));

      await api.createReportDetailed(
        CivicReport(
          id: 'local-offline-uuid-1',
          category: IssueCategory.pothole,
          khmerTitle: 'តេស្ត',
          englishTitle: 'Test',
          description: 'desc',
          khmerLocation: 'PP',
          englishLocation: 'PP',
          coordinates: const LatLng(11.55, 104.92),
          roadClass: RoadClass.secondary,
          severity: 3,
          affectedCitizens: 1,
          status: ReportStatus.submitted,
          khmerAgency: '',
          englishAgency: '',
          createdAt: DateTime.now(),
          timeline: const [],
        ),
      );
      expect(capturedClientReportId, 'local-offline-uuid-1');
    },
  );

  test(
    'offline comment is persisted, flushed on sync, and reconciles server ID',
    () async {
      final storage = _MemoryStorage();
      final jsonHeaders = <String, String>{
        'content-type': 'application/json; charset=utf-8',
      };
      var postCommentCount = 0;

      final mockHttp = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/api/v1/auth/guest') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'access_token': 'guest-jwt-1',
              'refresh_token': 'refresh-tok-1',
              'token_type': 'bearer',
              'role': 'guest',
              'user_id': 'u-1',
            }),
            201,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/v1/reports/%23SC-20481/comments') {
          postCommentCount++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': 'c-srv-99',
              'text': body['text'],
              'createdAt': '2026-12-02T10:00:00Z',
              'isOriginalReporter': false,
              'isCurrentUser': true,
              'isAnonymous': body['is_anonymous'] ?? false,
              'authorName': body['author_name'] ?? 'Sak',
            }),
            201,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'GET' && request.url.path == '/api/v1/reports') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'pins': [
                <String, dynamic>{
                  'report': <String, dynamic>{
                    ..._sampleReport().toJson(),
                    'citizenComments': [
                      <String, dynamic>{
                        'id': 'c-srv-99',
                        'text': 'Needs urgent repair',
                        'createdAt': '2026-12-02T10:00:00Z',
                        'isOriginalReporter': false,
                        'isCurrentUser': true,
                        'isAnonymous': false,
                        'authorName': 'Sak',
                      },
                    ],
                  },
                },
              ],
            }),
            200,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'GET' && request.url.path == '/api/v1/alerts') {
          return http.Response(
            jsonEncode(<String, dynamic>{'items': []}),
            200,
            headers: jsonHeaders,
          );
        }
        return http.Response('{}', 404, headers: jsonHeaders);
      });

      final offlineRepo = ReportRepository(
        initialReports: [_sampleReport()],
        storage: storage,
        apiService: CivicBackendApiService(
          baseUrl: 'https://api.example.com',
          httpClient: mockHttp,
        ),
      );
      offlineRepo.setOnlineStatus(false);
      offlineRepo.addCitizenComment('#SC-20481', text: 'Needs urgent repair');

      expect(offlineRepo.hasPendingSync, isTrue);
      expect(
        offlineRepo.reports.first.citizenComments.last.id,
        startsWith('c-note-'),
      );
      expect(storage.saved?['pendingComments'], hasLength(1));

      final onlineRepo = ReportRepository(
        initialReports: [_sampleReport()],
        storage: storage,
        apiService: CivicBackendApiService(
          baseUrl: 'https://api.example.com',
          httpClient: mockHttp,
        ),
      );
      await onlineRepo.hydrate();
      // Let hydrate()'s reopen-online auto-sync complete.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await onlineRepo.syncPendingWithBackend();

      expect(postCommentCount, 1);
      expect(onlineRepo.hasPendingSync, isFalse);
      expect(storage.saved?['pendingComments'], isNull);
      expect(
        onlineRepo.reports.first.citizenComments.any((c) => c.id == 'c-srv-99'),
        isTrue,
      );
      expect(
        onlineRepo.reports.first.citizenComments.any(
          (c) => c.id.startsWith('c-note-'),
        ),
        isFalse,
      );
    },
  );

  test(
    'deleting an offline queued comment cancels upload without remote DELETE',
    () async {
      final storage = _MemoryStorage();
      final requested = <String>[];
      final jsonHeaders = <String, String>{
        'content-type': 'application/json; charset=utf-8',
      };

      final mockHttp = MockClient((request) async {
        requested.add('${request.method} ${request.url.path}');
        if (request.method == 'POST' && request.url.path == '/api/v1/auth/guest') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'access_token': 'guest-jwt-1',
              'token_type': 'bearer',
              'role': 'guest',
              'user_id': 'u-1',
            }),
            201,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'GET' && request.url.path == '/api/v1/reports') {
          return http.Response(
            jsonEncode(<String, dynamic>{'pins': []}),
            200,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'GET' && request.url.path == '/api/v1/alerts') {
          return http.Response(
            jsonEncode(<String, dynamic>{'items': []}),
            200,
            headers: jsonHeaders,
          );
        }
        return http.Response('{}', 404, headers: jsonHeaders);
      });

      final repo = ReportRepository(
        initialReports: [_sampleReport()],
        storage: storage,
        apiService: CivicBackendApiService(
          baseUrl: 'https://api.example.com',
          httpClient: mockHttp,
        ),
      );
      repo.setOnlineStatus(false);
      final afterAdd = repo.addCitizenComment(
        '#SC-20481',
        text: 'Temporary note',
      );
      final localId = afterAdd!.citizenComments.last.id;
      repo.deleteCitizenComment('#SC-20481', localId);

      expect(repo.hasPendingSync, isFalse);
      expect(storage.saved?['pendingComments'], isNull);

      repo.setOnlineStatus(true);
      await repo.syncPendingWithBackend();

      expect(
        requested.where((entry) => entry.contains('/comments')),
        isEmpty,
      );
    },
  );

  test(
    '401 retry rotates via /api/v1/auth/refresh before falling back to /guest',
    () async {
      final jsonHeaders = <String, String>{
        'content-type': 'application/json; charset=utf-8',
      };
      final calls = <String>[];
      var refreshSucceeds = true;
      GuestAuthSession? lastSession;

      final mockHttp = MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.method == 'GET' && request.url.path == '/api/v1/alerts') {
          final auth = request.headers['Authorization'];
          if (auth == 'Bearer expired-access' || auth == 'Bearer dead-access') {
            return http.Response('{"detail":"expired"}', 401, headers: jsonHeaders);
          }
          return http.Response(
            jsonEncode(<String, dynamic>{'items': []}),
            200,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/v1/auth/refresh') {
          if (!refreshSucceeds) {
            return http.Response('{"detail":"invalid"}', 401, headers: jsonHeaders);
          }
          return http.Response(
            jsonEncode(<String, dynamic>{
              'access_token': 'rotated-access-2',
              'refresh_token': 'rotated-refresh-2',
              'token_type': 'bearer',
              'role': 'guest',
              'user_id': 'u-existing',
            }),
            200,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'POST' && request.url.path == '/api/v1/auth/guest') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'access_token': 'fallback-guest-3',
              'refresh_token': 'fallback-refresh-3',
              'token_type': 'bearer',
              'role': 'guest',
              'user_id': 'u-fallback',
            }),
            201,
            headers: jsonHeaders,
          );
        }
        return http.Response('{}', 404, headers: jsonHeaders);
      });

      final api = CivicBackendApiService(
        baseUrl: 'https://api.example.com',
        httpClient: mockHttp,
        initialAccessToken: 'expired-access',
        initialRefreshToken: 'valid-refresh-1',
      )..onSessionUpdated = (s) => lastSession = s;

      final alerts = await api.fetchAlerts();
      expect(alerts, isNotNull);
      expect(calls, [
        'GET /api/v1/alerts',
        'POST /api/v1/auth/refresh',
        'GET /api/v1/alerts',
      ]);
      expect(lastSession?.accessToken, 'rotated-access-2');
      expect(lastSession?.refreshToken, 'rotated-refresh-2');

      calls.clear();
      refreshSucceeds = false;
      api.setAccessToken('dead-access');
      final fallbackAlerts = await api.fetchAlerts();
      expect(fallbackAlerts, isNotNull);
      expect(calls, [
        'GET /api/v1/alerts',
        'POST /api/v1/auth/refresh',
        'POST /api/v1/auth/guest',
        'GET /api/v1/alerts',
      ]);
      expect(lastSession?.accessToken, 'fallback-guest-3');
    },
  );

  test(
    'buildReportsWebSocketUrl attaches encoded token when present',
    () {
      expect(
        ReportRepository.buildReportsWebSocketUrl(
          'https://srolanhcity-api.onrender.com',
          accessToken: 'jwt.abc.123',
        ),
        'wss://srolanhcity-api.onrender.com/api/v1/ws/reports?token=jwt.abc.123',
      );
      expect(
        ReportRepository.buildReportsWebSocketUrl(
          'http://localhost:8000',
        ),
        'ws://localhost:8000/api/v1/ws/reports',
      );
    },
  );

  testWidgets(
    'ReportPhoto renders https:// URL passed via assetPath (resolved after-photo)',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ReportPhoto(
              category: IssueCategory.pothole,
              assetPath:
                  'https://r2.example.com/reports/SC-20290/after/demo.jpg?sig=1',
              width: 120,
              height: 120,
            ),
          ),
        ),
      );

      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<NetworkImage>());
      expect(
        (image.image as NetworkImage).url,
        'https://r2.example.com/reports/SC-20290/after/demo.jpg?sig=1',
      );
    },
  );
}
