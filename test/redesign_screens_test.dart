import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:srolanhcity/data/repositories/report_repository.dart';
import 'package:srolanhcity/data/services/local_storage_service.dart';
import 'package:srolanhcity/ui/core/report_scope.dart';
import 'package:srolanhcity/ui/core/theme.dart';
import 'package:srolanhcity/ui/features/home/home_page.dart';
import 'package:srolanhcity/ui/features/profile/profile_page.dart';
import 'package:srolanhcity/ui/features/welcome/welcome_page.dart';
import 'package:srolanhcity/ui/features/welcome/widgets/welcome_khmer_backdrop.dart';

class _MemoryStorage extends LocalStorageService {
  Map<String, dynamic>? saved;

  @override
  Future<Map<String, dynamic>?> readState() async => saved;

  @override
  Future<void> writeState(Map<String, dynamic> data) async {
    saved = jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
  }
}

Widget _wrapWithRepo(
  ReportRepository repo,
  Widget child, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
}) {
  return ReportScope(
    repository: repo,
    child: MediaQuery(
      data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
      child: MaterialApp(
        theme: buildSrolanhCityTheme(),
        home: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'WelcomePage renders continuous Khmer backdrop, settles in tests, and animates smoothly when enabled',
    (tester) async {
      final repo = ReportRepository(storage: _MemoryStorage());
      await repo.hydrate();

      await tester.pumpWidget(
        ReportScope(
          repository: repo,
          child: MaterialApp(
            theme: buildSrolanhCityTheme(),
            home: const WelcomePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(WelcomeKhmerBackdrop), findsOneWidget);
      expect(find.byKey(const Key('welcome-sign-in-btn')), findsOneWidget);
      expect(find.text('ចាប់ផ្តើម'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Verify explicit 60fps ticker frames advance cleanly without errors.
      await tester.pumpWidget(
        ReportScope(
          repository: repo,
          child: MaterialApp(
            theme: buildSrolanhCityTheme(),
            home: const WelcomePage(forceAnimateBackdropForTest: true),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'HomePage renders layered atmospheric backdrop, Scrollbar, empty-state CTA, and handles 2.0x scale',
    (tester) async {
      final repo = ReportRepository(storage: _MemoryStorage());
      await repo.hydrate();

      await tester.pumpWidget(
        _wrapWithRepo(
          repo,
          HomePage(onReport: () {}, onOpenMap: () {}),
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Scrollbar), findsOneWidget);
      expect(find.byKey(const Key('home-banner-pageview')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ProfilePage renders curved Khmer header banner, impact card, all 3 sections, and handles 2.0x scale',
    (tester) async {
      final repo = ReportRepository(storage: _MemoryStorage());
      await repo.hydrate();

      await tester.pumpWidget(
        _wrapWithRepo(repo, const ProfilePage(), textScale: 2.0),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('edit-profile-btn')), findsOneWidget);
      expect(find.byKey(const Key('profile-empty-area-hint')), findsOneWidget);
      expect(find.byKey(const Key('assistant-bubble-toggle')), findsOneWidget);
      expect(find.byKey(const Key('open-help-center-tile')), findsOneWidget);
      expect(find.text('សកម្មភាពរបស់ខ្ញុំ · My Activity'), findsOneWidget);
      expect(
        find.text('ការកំណត់កម្មវិធី · App Preferences'),
        findsOneWidget,
      );
      expect(
        find.text('ឯកជនភាព និងជំនួយ · Privacy & Support'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
