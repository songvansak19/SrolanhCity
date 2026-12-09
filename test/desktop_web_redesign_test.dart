import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:srolanhcity/data/repositories/report_repository.dart';
import 'package:srolanhcity/domain/models/report_models.dart';
import 'package:srolanhcity/main.dart';
import 'package:srolanhcity/ui/core/assistant/assistant_scope.dart';
import 'package:srolanhcity/ui/core/report_scope.dart';
import 'package:srolanhcity/ui/features/shell/main_shell.dart';
import 'package:srolanhcity/ui/features/tracking/tracking_page.dart';

void main() {
  testWidgets(
    'Desktop WelcomePage and AuthPage render 2-column split at 1280x860',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = ReportRepository(
        initialSettings: const AppSettings(englishFirst: true),
      );

      await tester.pumpWidget(SrolanhCityApp(repository: repo));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('welcome-desktop-split')), findsOneWidget);
      expect(find.byKey(const Key('welcome-sign-in-btn')), findsOneWidget);

      await tester.tap(find.byKey(const Key('welcome-sign-in-btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('auth-desktop-split')), findsOneWidget);
      expect(find.byKey(const Key('auth-audience-citizen')), findsOneWidget);
      expect(find.byKey(const Key('auth-audience-authority')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Desktop MainShell renders 248px sidebar, 2-column home grid, and passes a11y',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = ReportRepository(
        initialSettings: const AppSettings(englishFirst: true),
      );
      final assistantController = AssistantController();
      addTearDown(assistantController.dispose);

      await tester.pumpWidget(
        ReportScope(
          repository: repo,
          child: AssistantScope(
            controller: assistantController,
            child: const MaterialApp(home: MainShell()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('desktop-web-sidebar')), findsOneWidget);
      expect(find.byKey(const Key('home-desktop-grid')), findsOneWidget);
      expect(
        find.byKey(const Key('home-desktop-snapshot-card')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('center-report-fab')), findsNothing);

      // Verify sidebar navigation works
      await tester.tap(find.byKey(const Key('desktop-nav-alerts')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('desktop-nav-profile')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('desktop-nav-home')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-desktop-grid')), findsOneWidget);

      // Verify language toggle in sidebar
      await tester.tap(find.byKey(const Key('desktop-sidebar-lang-btn')));
      await tester.pumpAndSettle();
      expect(repo.settings.englishFirst, isFalse);

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Desktop TrackingPage renders 2-column split for live and resolved reports',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = ReportRepository(
        initialSettings: const AppSettings(englishFirst: true),
      );
      final openReport = repo.reports.firstWhere(
        (r) => r.status != ReportStatus.resolved,
      );
      final resolvedReport = repo.reports.firstWhere(
        (r) => r.status == ReportStatus.resolved,
      );

      final assistantController1 = AssistantController();
      addTearDown(assistantController1.dispose);

      await tester.pumpWidget(
        ReportScope(
          repository: repo,
          child: AssistantScope(
            controller: assistantController1,
            child: MaterialApp(home: TrackingPage(reportId: openReport.id)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('tracking-desktop-split')), findsOneWidget);
      expect(tester.takeException(), isNull);

      final assistantController2 = AssistantController();
      addTearDown(assistantController2.dispose);

      await tester.pumpWidget(
        ReportScope(
          repository: repo,
          child: AssistantScope(
            controller: assistantController2,
            child: MaterialApp(home: TrackingPage(reportId: resolvedReport.id)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('tracking-resolved-desktop-split')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
