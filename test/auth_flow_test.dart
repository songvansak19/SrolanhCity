import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:srolanhcity/data/repositories/report_repository.dart';
import 'package:srolanhcity/data/services/civic_backend_api_service.dart';
import 'package:srolanhcity/data/services/google_auth_service.dart';
import 'package:srolanhcity/data/services/local_storage_service.dart';
import 'package:srolanhcity/domain/models/report_models.dart';
import 'package:srolanhcity/main.dart';
import 'package:srolanhcity/ui/features/auth/auth_page.dart';
import 'package:srolanhcity/ui/features/profile/profile_page.dart';
import 'package:srolanhcity/ui/features/shell/main_shell.dart';
import 'package:srolanhcity/ui/features/staff/staff_console_page.dart';
import 'package:srolanhcity/ui/features/welcome/welcome_page.dart';

class _MemoryStorage extends LocalStorageService {
  Map<String, dynamic>? saved;

  @override
  Future<Map<String, dynamic>?> readState() async => saved;

  @override
  Future<void> writeState(Map<String, dynamic> data) async {
    saved = jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
  }
}

class _FakeGoogleAuthService extends GoogleAuthService {
  const _FakeGoogleAuthService(this.outcome);

  final GoogleClientAuthOutcome outcome;

  @override
  Future<GoogleClientAuthOutcome> requestGoogleAuth({
    required String backendBaseUrl,
    String? currentAccessToken,
  }) async => outcome;
}

Future<void> _scrollAndTapInAuth(WidgetTester tester, Finder target) async {
  final authScrollable = find
      .descendant(
        of: find.byType(AuthPage),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(target, 120, scrollable: authScrollable);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  const jsonHeaders = <String, String>{
    'content-type': 'application/json; charset=utf-8',
  };

  group('Startup Routing & Persisted Auth Hydration', () {
    testWidgets(
      'App boots to WelcomePage for Guest, and auto-enters MainShell when signed in',
      (tester) async {
        final storage = _MemoryStorage();
        final repo1 = ReportRepository(
          storage: storage,
          initialSettings: const AppSettings(englishFirst: true),
        );
        addTearDown(repo1.dispose);
        await tester.pumpWidget(SrolanhCityApp(repository: repo1));
        await tester.pumpAndSettle();
        expect(find.byType(WelcomePage), findsOneWidget);

        // Create citizen account and verify persisted hydration auto-skips WelcomePage
        final signUp = await repo1.signUpWithPassword(
          identifier: 'sokha@example.com',
          password: 'StrongPassword!1',
          displayName: 'Sokha Dara',
        );
        expect(signUp.success, isTrue);
        expect(repo1.isSignedIn, isTrue);

        final repo2 = ReportRepository(storage: storage);
        addTearDown(repo2.dispose);
        await repo2.hydrate();
        expect(repo2.isSignedIn, isTrue);
        expect(repo2.authRole, UserRole.citizen);
        expect(repo2.profile.email, 'sokha@example.com');

        await tester.pumpWidget(
          SrolanhCityApp(
            key: const ValueKey('restarted-app'),
            repository: repo2,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(MainShell), findsOneWidget);
        expect(find.byType(WelcomePage), findsNothing);
      },
    );
  });

  group('Citizen Password Sign Up, Sign In, and Sign Out Lifecycle', () {
    testWidgets(
      'Guest upgrades account from ProfilePage, passes WCAG guidelines, and signs out cleanly',
      (tester) async {
        var registerCalled = false;
        var logoutCalled = false;
        String? capturedGuestAuthHeader;

        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/register') {
            registerCalled = true;
            capturedGuestAuthHeader = request.headers['Authorization'];
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'access_token': 'citizen-jwt-999',
                'refresh_token': 'citizen-rt-999',
                'role': 'citizen',
                'user_id': 'u-upgraded-1',
                'khmer_name': body['khmer_name'],
                'english_name': body['english_name'],
                'masked_phone': '***8999',
              }),
              201,
              headers: jsonHeaders,
            );
          }
          if (request.url.path == '/api/v1/auth/logout') {
            logoutCalled = true;
            return http.Response(
              '{"status":"logged_out"}',
              200,
              headers: jsonHeaders,
            );
          }
          if (request.url.path == '/api/v1/reports/markers') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'markers': <dynamic>[],
                'clusters': <dynamic>[],
                'zoom_tier': 'single',
                'total_in_viewport': 0,
                'truncated': false,
              }),
              200,
              headers: jsonHeaders,
            );
          }
          if (request.url.path == '/api/v1/alerts') {
            return http.Response('{"items":[]}', 200, headers: jsonHeaders);
          }
          return http.Response('{}', 200, headers: jsonHeaders);
        });

        final api = CivicBackendApiService(
          baseUrl: 'https://api.srolanhcity.test',
          httpClient: mockHttp,
          initialAccessToken: 'guest-jwt-initial',
        );
        final repo = ReportRepository(
          apiService: api,
          initialSettings: const AppSettings(englishFirst: true),
        );
        addTearDown(repo.dispose);

        await tester.pumpWidget(SrolanhCityApp(repository: repo));
        await tester.pumpAndSettle();

        // Enter app as guest via Get started
        final getStarted = find.text('Get started');
        await tester.ensureVisible(getStarted);
        await tester.tap(getStarted);
        await tester.pumpAndSettle();
        expect(find.byType(MainShell), findsOneWidget);

        // Navigate to Profile tab
        await tester.tap(find.text('Profile'));
        await tester.pumpAndSettle();
        expect(find.byType(ProfilePage), findsOneWidget);

        final signInTile = find.byKey(const Key('profile-sign-in-btn'));
        await tester.scrollUntilVisible(
          signInTile,
          200,
          scrollable: find
              .descendant(
                of: find.byType(ProfilePage),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(signInTile);
        await tester.tap(signInTile);
        await tester.pumpAndSettle();

        expect(find.byType(AuthPage), findsOneWidget);
        // Guest button is hidden when upgrading an active session from ProfilePage
        expect(find.byKey(const Key('auth-guest-btn')), findsNothing);

        // Switch to Sign Up tab & verify accessibility guidelines
        await tester.tap(find.byKey(const Key('auth-tab-signup')));
        await tester.pumpAndSettle();

        final semantics = tester.ensureSemantics();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        semantics.dispose();

        await tester.enterText(
          find.byKey(const Key('auth-register-name-field')),
          'Channary',
        );
        await tester.enterText(
          find.byKey(const Key('auth-identifier-field')),
          '012 888 999',
        );
        await tester.enterText(
          find.byKey(const Key('auth-password-field')),
          'SafeCitizen!2026',
        );
        await tester.enterText(
          find.byKey(const Key('auth-confirm-password-field')),
          'SafeCitizen!2026',
        );

        await _scrollAndTapInAuth(
          tester,
          find.byKey(const Key('auth-submit-btn')),
        );

        expect(registerCalled, isTrue);
        expect(capturedGuestAuthHeader, 'Bearer guest-jwt-initial');
        expect(repo.authRole, UserRole.citizen);
        expect(repo.profile.englishName, 'Channary');
        expect(find.byType(MainShell), findsOneWidget);

        // Scroll back to top of ProfilePage to check Verified Citizen badge, then Sign Out
        final signOutTile = find.byKey(const Key('profile-sign-out-btn'));
        await tester.scrollUntilVisible(
          signOutTile,
          200,
          scrollable: find
              .descendant(
                of: find.byType(ProfilePage),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(signOutTile);
        await tester.tap(signOutTile);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('confirm-sign-out-btn')));
        await tester.pumpAndSettle();

        expect(logoutCalled, isTrue);
        expect(repo.isSignedIn, isFalse);
        expect(repo.authRole, UserRole.guest);
        expect(find.byType(WelcomePage), findsOneWidget);
      },
    );
  });

  group('Google Sign-In, Hardened OTP Errors & Authority 2FA Flow', () {
    testWidgets(
      'Google Sign-In authenticates citizen via backend /api/v1/auth/google',
      (tester) async {
        String? receivedAccessToken;
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/google') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            receivedAccessToken = body['access_token'] as String?;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'access_token': 'google-citizen-jwt',
                'refresh_token': 'google-citizen-rt',
                'role': 'citizen',
                'user_id': 'u-google-1',
                'khmer_name': 'Dara Google',
                'english_name': 'Dara Google',
                'email': 'dara.google@gmail.com',
              }),
              200,
              headers: jsonHeaders,
            );
          }
          return http.Response(
            '{"items":[],"markers":[]}',
            200,
            headers: jsonHeaders,
          );
        });

        final repo = ReportRepository(
          apiService: CivicBackendApiService(
            baseUrl: 'https://api.srolanhcity.test',
            httpClient: mockHttp,
          ),
          googleAuthService: const _FakeGoogleAuthService(
            GoogleClientAuthOutcome(accessToken: 'gis-oauth-token-xyz'),
          ),
          initialSettings: const AppSettings(englishFirst: true),
        );
        addTearDown(repo.dispose);

        await tester.pumpWidget(SrolanhCityApp(repository: repo));
        await tester.pumpAndSettle();

        final signInBtn = find.byKey(const Key('welcome-sign-in-btn'));
        await tester.ensureVisible(signInBtn);
        await tester.tap(signInBtn);
        await tester.pumpAndSettle();

        await _scrollAndTapInAuth(
          tester,
          find.byKey(const Key('auth-google-btn')),
        );

        expect(receivedAccessToken, 'gis-oauth-token-xyz');
        expect(repo.authRole, UserRole.citizen);
        expect(repo.authProvider, AuthProviderType.google);
        expect(repo.profile.email, 'dara.google@gmail.com');
        expect(find.byType(MainShell), findsOneWidget);
      },
    );

    testWidgets(
      'Phone OTP 503 error surfaces message and offers 1-tap switch to Password Sign Up',
      (tester) async {
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/phone/request-otp') {
            return http.Response(
              '{"detail":"SMS OTP verification provider is not configured."}',
              503,
              headers: jsonHeaders,
            );
          }
          return http.Response('{}', 200, headers: jsonHeaders);
        });

        final repo = ReportRepository(
          apiService: CivicBackendApiService(
            baseUrl: 'https://api.srolanhcity.test',
            httpClient: mockHttp,
          ),
          initialSettings: const AppSettings(englishFirst: true),
        );
        addTearDown(repo.dispose);

        await tester.pumpWidget(SrolanhCityApp(repository: repo));
        await tester.pumpAndSettle();

        final welcomeSignIn = find.byKey(const Key('welcome-sign-in-btn'));
        await tester.ensureVisible(welcomeSignIn);
        await tester.tap(welcomeSignIn);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('auth-tab-otp')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('auth-phone-field')),
          '012 555 777',
        );
        await _scrollAndTapInAuth(
          tester,
          find.byKey(const Key('auth-submit-btn')),
        );

        // Must NOT enter OTP step or silently pretend OTP succeeded
        expect(find.byKey(const Key('auth-otp-field')), findsNothing);
        expect(find.byKey(const Key('auth-error-banner')), findsOneWidget);

        final fallbackBtn = find.byKey(
          const Key('auth-otp-fallback-password-btn'),
        );
        expect(fallbackBtn, findsOneWidget);
        await _scrollAndTapInAuth(tester, fallbackBtn);

        // Switched to Sign Up tab with phone number prefilled
        expect(
          find.byKey(const Key('auth-register-name-field')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Authority Staff login auto-reveals 2FA TOTP when required and opens StaffConsolePage',
      (tester) async {
        String? submittedTotp;
        var queueFetched = false;

        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/authority/login') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            submittedTotp = body['totp_code'] as String?;
            if (submittedTotp == null || submittedTotp!.isEmpty) {
              return http.Response(
                '{"detail":"TOTP verification code is required."}',
                401,
                headers: jsonHeaders,
              );
            }
            return http.Response(
              jsonEncode(<String, dynamic>{
                'access_token': 'staff-jwt-mpwt',
                'refresh_token': 'staff-rt-mpwt',
                'role': 'agency_staff',
                'user_id': 'staff-1',
                'khmer_name': 'មន្ត្រី MPWT',
                'english_name': 'MPWT Officer',
                'email': 'officer@mpwt.gov.kh',
                'agency_code': 'MPWT',
              }),
              200,
              headers: jsonHeaders,
            );
          }
          if (request.url.path == '/api/v1/authority/queue') {
            queueFetched = true;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'pending_count': 0,
                'critical_p5_count': 0,
                'resolved_count': 0,
                'items': <dynamic>[],
              }),
              200,
              headers: jsonHeaders,
            );
          }
          return http.Response(
            '{"items":[],"markers":[]}',
            200,
            headers: jsonHeaders,
          );
        });

        final repo = ReportRepository(
          apiService: CivicBackendApiService(
            baseUrl: 'https://api.srolanhcity.test',
            httpClient: mockHttp,
          ),
          initialSettings: const AppSettings(englishFirst: true),
        );
        addTearDown(repo.dispose);

        await tester.pumpWidget(SrolanhCityApp(repository: repo));
        await tester.pumpAndSettle();

        final welcomeSignIn = find.byKey(const Key('welcome-sign-in-btn'));
        await tester.ensureVisible(welcomeSignIn);
        await tester.tap(welcomeSignIn);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('auth-audience-authority')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('auth-staff-email-field')),
          'officer@mpwt.gov.kh',
        );
        await tester.enterText(
          find.byKey(const Key('auth-staff-password-field')),
          'StrongOfficer!2026',
        );
        await _scrollAndTapInAuth(
          tester,
          find.byKey(const Key('auth-submit-btn')),
        );

        // TOTP input automatically revealed after server 401 totp_required
        final totpField = find.byKey(const Key('auth-staff-totp-field'));
        expect(totpField, findsOneWidget);

        await tester.enterText(totpField, '654321');
        await _scrollAndTapInAuth(
          tester,
          find.byKey(const Key('auth-submit-btn')),
        );

        expect(submittedTotp, '654321');
        expect(repo.isAuthority, isTrue);
        expect(repo.authAgencyCode, 'MPWT');
        expect(queueFetched, isTrue);
        expect(find.byType(StaffConsolePage), findsOneWidget);
        expect(find.text('MPWT'), findsOneWidget);
      },
    );

    test(
      'Signed-in session is NOT silently downgraded to Guest on unrecoverable 401',
      () async {
        var guestEndpointCalled = false;
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/alerts') {
            return http.Response(
              '{"detail":"expired"}',
              401,
              headers: jsonHeaders,
            );
          }
          if (request.url.path == '/api/v1/auth/refresh') {
            return http.Response(
              '{"detail":"revoked"}',
              401,
              headers: jsonHeaders,
            );
          }
          if (request.url.path == '/api/v1/auth/guest') {
            guestEndpointCalled = true;
            return http.Response('{}', 201, headers: jsonHeaders);
          }
          return http.Response('{}', 404, headers: jsonHeaders);
        });

        final api = CivicBackendApiService(
          baseUrl: 'https://api.srolanhcity.test',
          httpClient: mockHttp,
          initialAccessToken: 'expired-citizen-jwt',
          initialRefreshToken: 'revoked-citizen-rt',
        );
        final repo = ReportRepository(
          apiService: api,
          initialAuthRole: UserRole.citizen,
          initialAuthProvider: AuthProviderType.password,
        );
        addTearDown(repo.dispose);
        expect(repo.isSignedIn, isTrue);

        await api.fetchAlerts();

        expect(guestEndpointCalled, isFalse);
        expect(repo.isSignedIn, isFalse);
        expect(repo.authRole, UserRole.guest);
      },
    );

    test(
      'Profile picture syncs on updateProfile, clears on signOut, and restores on sign back in',
      () async {
        const avatarDataUri =
            'data:image/png;base64,'
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
        String? serverAvatarUrl;
        String? patchedAvatarUrl;

        final mockHttp = MockClient((request) async {
          if (request.method == 'POST' &&
              request.url.path == '/api/v1/auth/login') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'access_token': 'citizen-jwt-1',
                'refresh_token': 'citizen-rt-1',
                'role': 'citizen',
                'user_id': 'u-avatar-1',
                'khmer_name': 'Sokha',
                'english_name': 'Sokha',
                'email': 'sokha@example.com',
                'avatar_url': serverAvatarUrl,
              }),
              200,
              headers: jsonHeaders,
            );
          }
          if (request.method == 'PATCH' &&
              request.url.path == '/api/v1/auth/profile') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            patchedAvatarUrl = body['avatar_url'] as String?;
            if (body['clear_avatar'] == true) {
              serverAvatarUrl = null;
            } else if (patchedAvatarUrl != null) {
              serverAvatarUrl = patchedAvatarUrl;
            }
            return http.Response(
              jsonEncode(<String, dynamic>{
                'user_id': 'u-avatar-1',
                'role': 'citizen',
                'khmer_name': 'Sokha',
                'english_name': 'Sokha',
                'email': 'sokha@example.com',
                'avatar_url': serverAvatarUrl,
              }),
              200,
              headers: jsonHeaders,
            );
          }
          if (request.url.path == '/api/v1/auth/logout') {
            return http.Response(
              '{"status":"logged_out"}',
              200,
              headers: jsonHeaders,
            );
          }
          return http.Response(
            '{"items":[],"markers":[]}',
            200,
            headers: jsonHeaders,
          );
        });

        final storage = _MemoryStorage();
        final repo = ReportRepository(
          storage: storage,
          apiService: CivicBackendApiService(
            baseUrl: 'https://api.srolanhcity.test',
            httpClient: mockHttp,
          ),
        );
        addTearDown(repo.dispose);

        final firstLogin = await repo.signInWithPassword(
          identifier: 'sokha@example.com',
          password: 'Password!2026',
        );
        expect(firstLogin.success, isTrue);
        expect(repo.profile.avatarPhotoPath, isNull);

        // User picks a profile picture
        repo.updateProfile(
          repo.profile.copyWith(avatarPhotoPath: avatarDataUri),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(patchedAvatarUrl, avatarDataUri);
        expect(serverAvatarUrl, avatarDataUri);

        // User signs out -> guest profile has no avatar
        await repo.signOut();
        expect(repo.isSignedIn, isFalse);
        expect(repo.profile.avatarPhotoPath, isNull);

        // User logs back in -> avatar is restored from backend TokenResponse
        final secondLogin = await repo.signInWithPassword(
          identifier: 'sokha@example.com',
          password: 'Password!2026',
        );
        expect(secondLogin.success, isTrue);
        expect(repo.profile.avatarPhotoPath, avatarDataUri);
      },
    );

    test(
      'Phone + Password signup/re-login restores avatar and phone without double-masking',
      () async {
        const avatarDataUri =
            'data:image/png;base64,'
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
        String? serverAvatarUrl;
        String? storedMaskedPhone = '***8999';

        final mockHttp = MockClient((request) async {
          if (request.method == 'POST' &&
              request.url.path == '/api/v1/auth/register') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'access_token': 'phone-jwt-1',
                'refresh_token': 'phone-rt-1',
                'role': 'citizen',
                'user_id': 'u-phone-1',
                'khmer_name': 'Dara',
                'english_name': 'Dara',
                'masked_phone': storedMaskedPhone,
                'avatar_url': serverAvatarUrl,
              }),
              201,
              headers: jsonHeaders,
            );
          }
          if (request.method == 'PATCH' &&
              request.url.path == '/api/v1/auth/profile') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            if (body['avatar_url'] is String) {
              serverAvatarUrl = body['avatar_url'] as String;
            }
            return http.Response(
              jsonEncode(<String, dynamic>{
                'user_id': 'u-phone-1',
                'role': 'citizen',
                'khmer_name': 'Dara',
                'english_name': 'Dara',
                'masked_phone': storedMaskedPhone,
                'avatar_url': serverAvatarUrl,
              }),
              200,
              headers: jsonHeaders,
            );
          }
          if (request.method == 'POST' &&
              request.url.path == '/api/v1/auth/login') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'access_token': 'phone-jwt-2',
                'refresh_token': 'phone-rt-2',
                'role': 'citizen',
                'user_id': 'u-phone-1',
                'khmer_name': 'Dara',
                'english_name': 'Dara',
                'masked_phone': storedMaskedPhone,
                'avatar_url': serverAvatarUrl,
              }),
              200,
              headers: jsonHeaders,
            );
          }
          if (request.url.path == '/api/v1/auth/logout') {
            return http.Response(
              '{"status":"logged_out"}',
              200,
              headers: jsonHeaders,
            );
          }
          return http.Response(
            '{"items":[],"markers":[]}',
            200,
            headers: jsonHeaders,
          );
        });

        final repo = ReportRepository(
          apiService: CivicBackendApiService(
            baseUrl: 'https://api.srolanhcity.test',
            httpClient: mockHttp,
          ),
        );
        addTearDown(repo.dispose);

        final signUp = await repo.signUpWithPassword(
          identifier: '012 888 999',
          password: 'PhonePass!2026',
          displayName: 'Dara',
        );
        expect(signUp.success, isTrue);
        expect(repo.profile.phoneNumber, '012 888 999');

        repo.updateProfile(
          repo.profile.copyWith(avatarPhotoPath: avatarDataUri),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        await repo.signOut();
        expect(repo.isSignedIn, isFalse);
        expect(repo.profile.avatarPhotoPath, isNull);

        final relogin = await repo.signInWithPassword(
          identifier: '+855 12 888 999',
          password: 'PhonePass!2026',
        );
        expect(relogin.success, isTrue);
        expect(repo.profile.avatarPhotoPath, avatarDataUri);
        expect(repo.profile.phoneNumber, '+855 12 888 999');

        // Verify maskedPhone never double-masks server-returned "***8999"
        const serverOnlyProfile = UserProfile(phoneNumber: '***8999');
        expect(serverOnlyProfile.maskedPhone, '***8999');
      },
    );
  });
}
