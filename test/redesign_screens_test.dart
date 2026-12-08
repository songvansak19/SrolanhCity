import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:srolanhcity/data/repositories/report_repository.dart';
import 'package:srolanhcity/data/services/local_storage_service.dart';
import 'package:srolanhcity/domain/models/report_models.dart';
import 'package:srolanhcity/ui/core/report_scope.dart';
import 'package:srolanhcity/ui/core/theme.dart';
import 'package:srolanhcity/ui/core/widgets/atmospheric_top_backdrop.dart';
import 'package:srolanhcity/ui/features/alerts/alerts_page.dart';
import 'package:srolanhcity/ui/features/home/home_page.dart';
import 'package:srolanhcity/ui/features/news/area_news_page.dart';
import 'package:srolanhcity/ui/features/profile/edit_profile_page.dart';
import 'package:srolanhcity/ui/features/profile/my_reports_page.dart';
import 'package:srolanhcity/ui/features/profile/profile_page.dart';
import 'package:srolanhcity/ui/features/shell/main_shell.dart';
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
    'WelcomePage renders seamless Khmer backdrop, staggered entrance, and animates smoothly when enabled',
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
    'HomePage keeps equal card height between My Reports and Area News (empty, 1 report, and 2.0x scale)',
    (tester) async {
      final communityOnly = ReportRepository().reports
          .where((r) => !r.isMine)
          .toList(growable: false);
      final repo = ReportRepository(
        storage: _MemoryStorage(),
        initialReports: communityOnly,
      );
      await repo.hydrate();

      await tester.pumpWidget(
        _wrapWithRepo(
          repo,
          HomePage(onReport: () {}, onOpenMap: () {}),
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AtmosphericTopBackdrop), findsOneWidget);
      expect(find.byType(Scrollbar), findsOneWidget);
      expect(find.byKey(const Key('home-banner-pageview')), findsOneWidget);
      expect(find.text('មិនទាន់មានរបាយការណ៍កំពុងតាមដានទេ'), findsOneWidget);
      expect(find.text('Report first issue'), findsNothing);
      expect(find.text('រាយការណ៍បញ្ហាដំបូង'), findsNothing);

      final myReportsEmptyHeight = tester
          .getSize(find.byKey(const Key('home-feed-deck')))
          .height;

      await tester.ensureVisible(
        find.byKey(const Key('home-tab-area-news')),
      );
      await tester.tap(find.byKey(const Key('home-tab-area-news')));
      await tester.pumpAndSettle();
      final areaNewsHeight = tester
          .getSize(find.byKey(const Key('home-feed-deck')))
          .height;
      expect(myReportsEmptyHeight, equals(areaNewsHeight));

      await tester.ensureVisible(
        find.byKey(const Key('home-tab-my-reports')),
      );
      await tester.tap(find.byKey(const Key('home-tab-my-reports')));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const Key('home-feed-deck'))).height,
        equals(areaNewsHeight),
      );

      // Submit 1 active report: shows dashed Add Another slot & preserves equal height.
      repo.submitReport(
        category: IssueCategory.pothole,
        description: 'Single test report',
        severity: 3,
        coordinates: const LatLng(11.5564, 104.9282),
        isAnonymous: false,
        forceCreateNew: true,
      );
      expect(repo.activeTrackingReports.length, equals(1));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('home-add-another-report-slot')),
      );
      expect(
        find.byKey(const Key('home-add-another-report-slot')),
        findsOneWidget,
      );
      final oneReportHeight = tester
          .getSize(find.byKey(const Key('home-feed-deck')))
          .height;

      await tester.ensureVisible(
        find.byKey(const Key('home-tab-area-news')),
      );
      await tester.tap(find.byKey(const Key('home-tab-area-news')));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const Key('home-feed-deck'))).height,
        equals(oneReportHeight),
      );

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ProfilePage renders unified AtmosphericTopBackdrop, impact card, all 3 sections, and handles 2.0x scale',
    (tester) async {
      final repo = ReportRepository(storage: _MemoryStorage());
      await repo.hydrate();

      await tester.pumpWidget(
        _wrapWithRepo(repo, const ProfilePage(), textScale: 2.0),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AtmosphericTopBackdrop), findsOneWidget);
      expect(find.byKey(const Key('profile-status-badge')), findsOneWidget);
      expect(find.byKey(const Key('profile-empty-area-hint')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('សកម្មភាពរបស់ខ្ញុំ · My Activity'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('សកម្មភាពរបស់ខ្ញុំ · My Activity'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('edit-profile-btn')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('edit-profile-btn')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('ការកំណត់កម្មវិធី · App Preferences'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('ការកំណត់កម្មវិធី · App Preferences'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('assistant-bubble-toggle')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('assistant-bubble-toggle')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('ឯកជនភាព និងជំនួយ · Privacy & Support'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('ឯកជនភាព និងជំនួយ · Privacy & Support'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('open-help-center-tile')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('open-help-center-tile')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'EditProfilePage renders grouped cards, Scrollbar, onDrag keyboard dismiss, and handles 2.0x scale',
    (tester) async {
      final repo = ReportRepository(storage: _MemoryStorage());
      await repo.hydrate();

      await tester.pumpWidget(
        ReportScope(
          repository: repo,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              textScaler: TextScaler.linear(2.0),
            ),
            child: MaterialApp(
              theme: buildSrolanhCityTheme(),
              home: const EditProfilePage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AtmosphericTopBackdrop), findsOneWidget);
      expect(find.byType(Scrollbar), findsOneWidget);
      expect(find.byKey(const Key('edit-change-photo-btn')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('edit-province-picker-btn')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('edit-province-picker-btn')), findsOneWidget);
      expect(find.byKey(const Key('save-profile-btn')), findsOneWidget);

      final listView = tester.widget<ListView>(find.byType(ListView));
      expect(
        listView.keyboardDismissBehavior,
        ScrollViewKeyboardDismissBehavior.onDrag,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AlertsPage renders AtmosphericTopBackdrop, sliding 3-segment filter, and empty state',
    (tester) async {
      final repo = ReportRepository(storage: _MemoryStorage());
      await repo.hydrate();
      repo.clearAllAlerts();

      await tester.pumpWidget(_wrapWithRepo(repo, const AlertsPage()));
      await tester.pumpAndSettle();

      expect(find.byType(AtmosphericTopBackdrop), findsOneWidget);
      expect(find.text('មិនមានការជូនដំណឹងនៅក្នុងផ្នែកនេះទេ'), findsOneWidget);

      await tester.tap(find.text('រួចរាល់ · Done'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('MainShell bottom-nav re-tap scrolls Home back to top', (
    tester,
  ) async {
    final repo = ReportRepository(storage: _MemoryStorage());
    await repo.hydrate();

    await tester.pumpWidget(
      _wrapWithRepo(repo, const MainShell()),
    );
    await tester.pumpAndSettle();

    final homeScroll = find.byType(SingleChildScrollView).first;
    await tester.drag(homeScroll, const Offset(0, -300));
    await tester.pumpAndSettle();

    final scrollWidget = tester.widget<SingleChildScrollView>(homeScroll);
    expect(scrollWidget.controller!.offset, greaterThan(0));

    await tester.tap(find.text('ទំព័រដើម'));
    await tester.pumpAndSettle();

    expect(scrollWidget.controller!.offset, equals(0.0));
  });

  testWidgets(
    'AreaNewsPage renders AtmosphericTopBackdrop, sliding status switcher, and handles 2.0x scale',
    (tester) async {
      final repo = ReportRepository(storage: _MemoryStorage());
      await repo.hydrate();

      await tester.pumpWidget(
        ReportScope(
          repository: repo,
          child: MaterialApp(
            theme: buildSrolanhCityTheme(),
            home: const AreaNewsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AtmosphericTopBackdrop), findsOneWidget);
      expect(find.byType(Scrollbar), findsOneWidget);
      expect(find.byType(ShaderMask), findsWidgets);
      expect(find.byKey(const Key('news-quick-report-btn')), findsNothing);
      expect(find.byKey(const Key('news-status-switcher')), findsOneWidget);

      await tester.tap(find.byKey(const Key('news-status-active')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('news-status-done')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('news-status-all')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Verify 2.0x text scale renders cleanly without overflow errors.
      await tester.pumpWidget(
        ReportScope(
          repository: repo,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              textScaler: TextScaler.linear(2.0),
            ),
            child: MaterialApp(
              theme: buildSrolanhCityTheme(),
              home: const AreaNewsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MyReportsPage renders AtmosphericTopBackdrop, sliding hub & status switchers, and handles 2.0x scale',
    (tester) async {
      final repo = ReportRepository(storage: _MemoryStorage());
      await repo.hydrate();

      await tester.pumpWidget(
        ReportScope(
          repository: repo,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              textScaler: TextScaler.linear(2.0),
            ),
            child: MaterialApp(
              theme: buildSrolanhCityTheme(),
              home: const MyReportsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AtmosphericTopBackdrop), findsOneWidget);
      expect(find.byType(Scrollbar), findsOneWidget);
      expect(find.byKey(const Key('reports-hub-my-reports')), findsOneWidget);
      expect(find.byKey(const Key('reports-hub-news')), findsOneWidget);
      expect(
        find.byKey(const Key('my-reports-status-switcher')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('my-reports-sort-btn')), findsOneWidget);

      await tester.tap(find.byKey(const Key('reports-hub-news')));
      await tester.pumpAndSettle();
      expect(find.byType(AreaNewsBody), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
