import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:srolanhcity/data/repositories/report_repository.dart';
import 'package:srolanhcity/data/services/local_storage_service.dart';
import 'package:srolanhcity/ui/core/assistant/assistant_chat_panel.dart';
import 'package:srolanhcity/ui/core/assistant/assistant_scope.dart';
import 'package:srolanhcity/ui/core/l10n.dart';
import 'package:srolanhcity/ui/core/report_scope.dart';
import 'package:srolanhcity/ui/features/home/home_page.dart';
import 'package:srolanhcity/ui/features/home/widgets/home_khmer_banners.dart';

class _MemoryStorage extends LocalStorageService {
  Map<String, dynamic>? saved;

  @override
  Future<Map<String, dynamic>?> readState() async => saved;

  @override
  Future<void> writeState(Map<String, dynamic> data) async {
    saved = jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
  }
}

Widget _wrapHomeHost({
  required ReportRepository repo,
  required Widget child,
  Size size = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = false,
}) {
  return ReportScope(
    repository: repo,
    child: MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
        disableAnimations: disableAnimations,
      ),
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );
}

void main() {
  testWidgets(
    'HomePromoBannerCarousel renders 4 Khmer/JAKI slides, updates dots, and fires actions',
    (tester) async {
      var reportTapped = false;
      var mapTapped = false;
      var newsTapped = false;
      var hotlinesTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomePromoBannerCarousel(
              tr: const Bilingual(true),
              onReport: () => reportTapped = true,
              onOpenMap: () => mapTapped = true,
              onOpenAreaNews: () => newsTapped = true,
              onOpenHotlines: () => hotlinesTapped = true,
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('home-banner-pageview')), findsOneWidget);
      expect(find.text('New to SrolanhCity'), findsOneWidget);
      await tester.tap(find.byKey(const Key('home-banner-newbie')));
      await tester.pumpAndSettle();
      expect(reportTapped, isTrue);

      await tester.tap(find.byKey(const Key('home-banner-dot-1')));
      await tester.pumpAndSettle();
      expect(find.text('Explore Cambodia Map'), findsOneWidget);
      await tester.tap(find.byKey(const Key('home-banner-explore')));
      await tester.pumpAndSettle();
      expect(mapTapped, isTrue);

      await tester.tap(find.byKey(const Key('home-banner-dot-2')));
      await tester.pumpAndSettle();
      expect(find.text('Rainy Season & Clean City'), findsOneWidget);
      await tester.tap(find.byKey(const Key('home-banner-rainy')));
      await tester.pumpAndSettle();
      expect(newsTapped, isTrue);

      await tester.tap(find.byKey(const Key('home-banner-dot-3')));
      await tester.pumpAndSettle();
      expect(find.text('Emergency & Utility Hotlines'), findsOneWidget);
      await tester.tap(find.byKey(const Key('home-banner-hotlines')));
      await tester.pumpAndSettle();
      expect(hotlinesTapped, isTrue);
    },
  );

  testWidgets(
    'HomePromoBannerCarousel renders Khmer-first text and handles 390px, 760px, and 2.0x scale',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            textScaler: TextScaler.linear(2.0),
          ),
          child: MaterialApp(
            home: Scaffold(
              body: HomePromoBannerCarousel(
                tr: const Bilingual(false),
                onReport: () {},
                onOpenMap: () {},
                onOpenAreaNews: () {},
                onOpenHotlines: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('អ្នកប្រើថ្មីក្នុង SrolanhCity'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.binding.setSurfaceSize(const Size(760, 900));
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(760, 900)),
          child: MaterialApp(
            home: Scaffold(
              body: HomePromoBannerCarousel(
                tr: const Bilingual(true),
                onReport: () {},
                onOpenMap: () {},
                onOpenAreaNews: () {},
                onOpenHotlines: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('New to SrolanhCity'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'HomePage displays carousel below hero, omits Recommended for You, and toggles My Reports | News cleanly under reduced motion',
    (tester) async {
      final repo = ReportRepository(storage: _MemoryStorage());
      await repo.hydrate();

      await tester.pumpWidget(
        _wrapHomeHost(
          repo: repo,
          disableAnimations: true,
          child: HomePage(onReport: () {}, onOpenMap: () {}),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home-banner-pageview')), findsOneWidget);
      expect(find.text('Recommended for You'), findsNothing);
      expect(find.text('ណែនាំសម្រាប់អ្នក'), findsNothing);

      await tester.tap(find.byKey(const Key('home-tab-area-news')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('home-tab-my-reports')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('home-tab-area-news')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Floating AssistantChatPanel shows SOS 117, 118, 119, 1298, and 1190 hotlines',
    (tester) async {
      final repo = ReportRepository(storage: _MemoryStorage());
      await repo.hydrate();
      final assistant = AssistantController();
      addTearDown(assistant.dispose);

      await tester.pumpWidget(
        ReportScope(
          repository: repo,
          child: AssistantScope(
            controller: assistant,
            child: MaterialApp(
              navigatorKey: assistant.navigatorKey,
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    key: const Key('open-assistant-btn'),
                    onPressed: () {
                      showAssistantChatPanel(
                        controller: assistant,
                        tr: const Bilingual(true),
                        onHideBubble: () {},
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open-assistant-btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('assistant-chat-panel')), findsOneWidget);
      expect(find.byKey(const Key('assistant-hotline-117')), findsOneWidget);
      expect(find.byKey(const Key('assistant-hotline-118')), findsOneWidget);
      expect(find.byKey(const Key('assistant-hotline-119')), findsOneWidget);
      expect(find.byKey(const Key('assistant-hotline-1298')), findsOneWidget);
      expect(find.byKey(const Key('assistant-hotline-1190')), findsOneWidget);

      await tester.tap(find.byKey(const Key('assistant-hotline-117')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
