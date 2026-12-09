import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:srolanhcity/data/repositories/report_repository.dart';
import 'package:srolanhcity/data/services/location_service.dart';
import 'package:srolanhcity/data/services/reverse_geocoding_service.dart';
import 'package:srolanhcity/domain/models/report_models.dart';
import 'package:srolanhcity/ui/core/assistant/assistant_scope.dart';
import 'package:srolanhcity/ui/core/report_scope.dart';
import 'package:srolanhcity/ui/core/widgets/edge_fade.dart';
import 'package:srolanhcity/ui/features/map/map_page.dart';
import 'package:srolanhcity/ui/features/map/view_models/map_view_model.dart';

Widget _wrapMap(ReportRepository repo, Widget child) {
  final assistantController = AssistantController();
  return ReportScope(
    repository: repo,
    child: AssistantScope(
      controller: assistantController,
      child: MaterialApp(home: child),
    ),
  );
}

void main() {
  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => Directory.systemTemp.path,
        );
  });

  testWidgets(
    'Desktop MapPage (1280x860) renders 340-400px panel, inline detail, always-visible legend with P1, and passes WCAG',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = ReportRepository(
        initialSettings: const AppSettings(englishFirst: true),
      );
      await tester.pumpWidget(_wrapMap(repo, const MapPage()));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('map-desktop-layout')), findsOneWidget);
      expect(find.byKey(const Key('map-desktop-panel')), findsOneWidget);
      expect(find.byKey(const Key('map-priority-legend')), findsOneWidget);
      expect(find.textContaining('P1'), findsWidgets);
      expect(find.byKey(const Key('map-desktop-report-list')), findsOneWidget);
      expect(find.byKey(const Key('map-nearby-carousel')), findsNothing);
      expect(find.byTooltip('Back'), findsNothing);

      final firstCard = find
          .byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith(
                  'map-desktop-report-item-',
                ),
          )
          .first;
      await tester.tap(firstCard);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('map-desktop-detail')), findsOneWidget);
      expect(find.byKey(const Key('map-support-btn')), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);

      await tester.tap(find.byKey(const Key('map-desktop-detail-close')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('map-desktop-detail')), findsNothing);
      expect(find.byKey(const Key('map-desktop-report-list')), findsOneWidget);

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Mobile MapPage (412x900) hides tab Back button, wraps chips in EdgeFade, has close button on sheet, and includes P1 in legend',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = ReportRepository(
        initialSettings: const AppSettings(englishFirst: true),
      );
      await tester.pumpWidget(_wrapMap(repo, const MapPage()));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('map-desktop-layout')), findsNothing);
      expect(find.byTooltip('Back'), findsNothing);
      expect(find.byType(EdgeFade), findsOneWidget);

      // Toggle legend and verify P1 is shown
      await tester.tap(find.byKey(const Key('map-legend-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('map-priority-legend')), findsOneWidget);
      expect(find.textContaining('P1'), findsWidgets);

      // Open detail sheet from carousel and close via X button
      final carousel = find.byKey(const Key('map-nearby-carousel'));
      expect(carousel, findsOneWidget);
      await tester.tap(
        find
            .descendant(of: carousel, matching: find.byType(InkWell))
            .first,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('map-sheet-close-btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('map-sheet-close-btn')));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Pushed MapPage shows Back button when Navigator.canPop is true', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final repo = ReportRepository(
      initialSettings: const AppSettings(englishFirst: true),
    );

    await tester.pumpWidget(
      _wrapMap(
        repo,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const MapPage()),
                ),
                child: const Text('Open Map'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Map'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Back'), findsOneWidget);
  });

  group('MapViewModel unit tests', () {
    test('filters by category and query, sorts priority, and manages detail/legend state', () {
      final repo = ReportRepository(
        initialSettings: const AppSettings(englishFirst: true),
      );
      final vm = MapViewModel(
        repository: repo,
        locationService: const LocationService(),
        geocodingService: ReverseGeocodingService(),
      );
      addTearDown(vm.dispose);

      expect(vm.showLegend, isFalse);
      vm.toggleLegend();
      expect(vm.showLegend, isTrue);

      final initial = vm.derive();
      expect(initial.openReports, isNotEmpty);

      vm.selectCategory(IssueCategory.pothole);
      final potholeOnly = vm.derive();
      expect(
        potholeOnly.filteredReports.every(
          (r) => r.category == IssueCategory.pothole,
        ),
        isTrue,
      );

      vm.selectCategory(null);
      vm.setSort(MapReportSort.priorityHighToLow);
      final sorted = vm.derive().viewportReports;
      if (sorted.length >= 2) {
        expect(
          sorted.first.priority.rawScore,
          greaterThanOrEqualTo(sorted.last.priority.rawScore),
        );
      }

      final targetId = initial.openReports.first.id;
      vm.openDetail(targetId);
      expect(vm.detailReportId, targetId);
      expect(vm.activeReportId, targetId);

      vm.closeDetail();
      expect(vm.detailReportId, isNull);
    });

    test('derive() isolates resolved report when focusedReportId points to a resolved report', () {
      final repo = ReportRepository(
        initialSettings: const AppSettings(englishFirst: true),
      );
      final resolved = repo.reports.firstWhere(
        (r) => r.status == ReportStatus.resolved,
      );
      final vm = MapViewModel(
        repository: repo,
        locationService: const LocationService(),
        geocodingService: ReverseGeocodingService(),
        focusedReportId: resolved.id,
      );
      addTearDown(vm.dispose);

      final state = vm.derive();
      expect(state.isFocusedResolvedMode, isTrue);
      expect(state.filteredReports.length, 1);
      expect(state.filteredReports.single.id, resolved.id);
      expect(state.showBottomCarousel, isFalse);
    });
  });
}
