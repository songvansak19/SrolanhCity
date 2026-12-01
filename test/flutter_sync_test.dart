import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:srolanhcity/data/repositories/report_repository.dart';
import 'package:srolanhcity/data/services/civic_backend_api_service.dart';
import 'package:srolanhcity/domain/models/report_models.dart';
import 'package:srolanhcity/ui/core/widgets/platform_image.dart';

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
}
