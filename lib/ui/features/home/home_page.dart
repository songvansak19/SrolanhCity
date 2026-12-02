import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/models/cambodia_locations.dart';
import '../../../domain/models/report_models.dart';
import '../../core/assistant/assistant_chat_panel.dart';
import '../../core/assistant/assistant_scope.dart';
import '../../core/l10n.dart';
import '../../core/report_scope.dart';
import '../../core/theme.dart';
import '../../core/widgets/atmospheric_top_backdrop.dart';
import '../../core/widgets/bilingual_text.dart';
import '../../core/widgets/bottom_padding.dart';
import '../../core/widgets/live_time_text.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/offline_sync_banner.dart';
import '../../core/widgets/priority_badge.dart';
import '../../core/widgets/report_photo.dart';
import '../../core/widgets/user_avatar.dart';
import '../help/help_center_page.dart';
import '../news/area_news_page.dart';
import '../profile/edit_profile_page.dart';
import '../profile/my_reports_page.dart';
import '../tracking/tracking_page.dart';
import 'widgets/home_khmer_banners.dart';

enum _HomeFeedSection { myReports, areaNews }

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.onReport,
    required this.onOpenMap,
    this.scrollController,
  });

  final VoidCallback onReport;
  final VoidCallback onOpenMap;
  final ScrollController? scrollController;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  _HomeFeedSection _section = _HomeFeedSection.myReports;
  late final AnimationController _feedBackdropController;

  @override
  void initState() {
    super.initState();
    _feedBackdropController = AnimationController(
      vsync: this,
      duration: AppMotion.standard,
      value: 0.0,
    );
  }

  @override
  void dispose() {
    _feedBackdropController.dispose();
    super.dispose();
  }

  void _switchFeedSection(_HomeFeedSection next, bool reduceMotion) {
    if (_section == next) return;
    HapticFeedback.selectionClick();
    setState(() => _section = next);
    final target = next == _HomeFeedSection.areaNews ? 1.0 : 0.0;
    if (reduceMotion) {
      _feedBackdropController.value = target;
    } else {
      _feedBackdropController.animateTo(
        target,
        duration: AppMotion.standard,
        curve: AppMotion.easeInOut,
      );
    }
  }

  void _openHotlinesAssistant(BuildContext context, Bilingual tr) {
    final assistant = AssistantScope.maybeRead(context);
    final repo = ReportScope.read(context);
    if (assistant != null && assistant.navigatorKey.currentState != null) {
      unawaited(
        showAssistantChatPanel(
          controller: assistant,
          tr: tr,
          onHideBubble: () => repo.updateSettings(
            repo.settings.copyWith(assistantBubbleEnabled: false),
          ),
        ),
      );
      return;
    }
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => const HelpCenterPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final profile = repo.profile;
    final tr = Bilingual(repo.settings.englishFirst);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final activeReports = repo.activeTrackingReports;
    final newsArea = repo.resolvedNewsArea;
    final newsAreaLabel = CambodiaLocationCatalog.formatSelection(
      province: newsArea.province,
      khan: newsArea.khan,
      sangkat: newsArea.sangkat,
    );
    final areaNewsReports = repo.newsReportsForArea(
      province: newsArea.province,
      khan: newsArea.khan,
      sangkat: newsArea.sangkat,
    );

    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomInset = BottomPadding.of(context, minimum: 28);

    return Stack(
      fit: StackFit.expand,
      children: [
        const Positioned.fill(
          child: AtmosphericTopBackdrop(showSaffronBloom: true),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: RefreshIndicator(
              color: AppColors.teal,
              onRefresh: () async {
                HapticFeedback.selectionClick();
                if (repo.isOnline) {
                  await repo.refreshFromBackend();
                } else {
                  await Future<void>.delayed(const Duration(milliseconds: 220));
                }
              },
              child: Scrollbar(
                controller: widget.scrollController,
                child: SingleChildScrollView(
                  controller: widget.scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    0,
                    topInset + 12,
                    0,
                    bottomInset,
                  ),
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Greeting Header synced with live UserProfile (Screen 1.2)
                        Row(
                    children: [
                      Expanded(
                        child: BilingualText(
                          bilingual: tr,
                          khmer: 'សួស្តី, ${profile.khmerName} 👋',
                          english: 'Hello, ${profile.englishName}',
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          isHeader: true,
                        ),
                      ),
                      Semantics(
                        button: true,
                        excludeSemantics: true,
                        label: tr.primary('កែប្រែគណនី', 'Edit profile'),
                        child: InkWell(
                          onTap: () => Navigator.push<void>(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const EditProfilePage(),
                            ),
                          ),
                          customBorder: const CircleBorder(),
                          child: SizedBox(
                            width: 48,
                            height: 48,
                            child: Center(
                              child: UserAvatar(profile: profile, radius: 22),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    button: true,
                    hint: profile.hasHomeArea
                        ? tr.primary('បើកផែនទី', 'Open map')
                        : null,
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.85),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: AppColors.inputBorder),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: profile.hasHomeArea
                            ? widget.onOpenMap
                            : () => Navigator.push<void>(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => const EditProfilePage(),
                                ),
                              ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.location_on_outlined,
                                  size: 16,
                                  color: AppColors.teal,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    profile.hasHomeArea
                                        ? tr.paired(
                                            profile.khmerHomeArea,
                                            profile.englishHomeArea,
                                          )
                                        : tr.paired(
                                            'កំណត់តំបន់រស់នៅ',
                                            'Set your home area',
                                          ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: profile.hasHomeArea
                                          ? AppColors.ink
                                          : AppColors.muted,
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w600,
                                      fontStyle: profile.hasHomeArea
                                          ? FontStyle.normal
                                          : FontStyle.italic,
                                    ),
                                  ),
                                ),
                                const ExcludeSemantics(
                                  child: Icon(
                                    Icons.chevron_right,
                                    size: 16,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Mekong Teal Hero Report Card with layered sheen & Saffron CTA
                  Container(
                    width: double.infinity,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      gradient: AppColors.heroGradient,
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: AppColors.fabShadow,
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          right: -36,
                          top: -42,
                          child: IgnorePointer(
                            child: Container(
                              width: 140,
                              height: 140,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.07),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 34,
                          bottom: -54,
                          child: IgnorePointer(
                            child: Container(
                              width: 110,
                              height: 110,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.saffron.withValues(alpha: 0.1),
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BilingualText(
                                bilingual: tr,
                                khmer: 'ឃើញបញ្ហានៅលើផ្លូវ?',
                                english: 'Spotted a problem?',
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                isHeader: true,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                tr.paired(
                                  'ថតរូប AI នឹងកំណត់ប្រភេទឲ្យ',
                                  'AI sorts it for you',
                                ),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  fontSize: 12.5,
                                ),
                              ),
                              const SizedBox(height: 16),
                              PressableScale(
                                child: SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    onPressed: () {
                                      HapticFeedback.mediumImpact();
                                      widget.onReport();
                                    },
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppColors.saffron,
                                      foregroundColor: AppColors.saffronInk,
                                      minimumSize: const Size.fromHeight(50),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.camera_alt_outlined,
                                      size: 20,
                                    ),
                                    label: Text(
                                      tr.paired('រាយការណ៍បញ្ហា', 'Report'),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Full-bleed 4-Slide Khmer + JAKI Promo Banner Carousel
                  HomePromoBannerCarousel(
                    tr: tr,
                    onReport: widget.onReport,
                    onOpenMap: widget.onOpenMap,
                    onOpenAreaNews: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const AreaNewsPage(),
                      ),
                    ),
                    onOpenHotlines: () => _openHotlinesAssistant(context, tr),
                  ),
                  const SizedBox(height: 2),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: AppColors.border),
                        boxShadow: AppColors.cardShadow,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Illustrated Curved Header Backdrop morphing My Reports <-> Area News
                          Stack(
                            children: [
                              Positioned.fill(
                                child: RepaintBoundary(
                                  child: CustomPaint(
                                    painter: _FeedSectionBackdropPainter(
                                      animation: _feedBackdropController,
                                      reduceMotion: reduceMotion,
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  18,
                                  16,
                                  10,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Expanded(
                                          child: BilingualText(
                                            bilingual: tr,
                                            khmer:
                                                _section ==
                                                    _HomeFeedSection.myReports
                                                ? 'កំពុងតាមដាន'
                                                : 'ព័ត៌មានតំបន់',
                                            english:
                                                _section ==
                                                    _HomeFeedSection.myReports
                                                ? 'Tracking'
                                                : 'Area news',
                                            fontSize: 16.5,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                            isHeader: true,
                                          ),
                                        ),
                                        TextButton(
                                          style: TextButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor: AppColors.tealDark,
                                            minimumSize: const Size(48, 48),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 8,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                          ),
                                          onPressed: () => Navigator.push<void>(
                                            context,
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  _section ==
                                                      _HomeFeedSection.myReports
                                                  ? const MyReportsPage(
                                                      initialTab:
                                                          ReportsHubTab
                                                              .myReports,
                                                    )
                                                  : const AreaNewsPage(),
                                            ),
                                          ),
                                          child: Text(
                                            tr.primary(
                                              'មើលទាំងអស់',
                                              'See all',
                                            ),
                                            style: const TextStyle(
                                              color: AppColors.tealDark,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 16),

                                    // Elevated My Reports | Area News Switcher sitting on the wave
                                    Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: AppColors.mutedSurface,
                                        borderRadius: BorderRadius.circular(16),
                                        boxShadow: AppColors.cardShadow,
                                      ),
                                      child: Stack(
                                        children: [
                                          Positioned.fill(
                                            child: AnimatedAlign(
                                              alignment:
                                                  _section ==
                                                      _HomeFeedSection.myReports
                                                  ? Alignment.centerLeft
                                                  : Alignment.centerRight,
                                              duration: reduceMotion
                                                  ? Duration.zero
                                                  : AppMotion.fast,
                                              curve: AppMotion.easeInOut,
                                              child: FractionallySizedBox(
                                                widthFactor: 0.5,
                                                heightFactor: 1.0,
                                                child: DecoratedBox(
                                                  decoration: BoxDecoration(
                                                    color: Colors.white,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          13,
                                                        ),
                                                    boxShadow:
                                                        AppColors.cardShadow,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: _FeedSegmentButton(
                                                  key: const Key(
                                                    'home-tab-my-reports',
                                                  ),
                                                  icon:
                                                      Icons.assignment_outlined,
                                                  label: tr.primary(
                                                    'របាយការណ៍ខ្ញុំ',
                                                    'My Reports',
                                                  ),
                                                  selected:
                                                      _section ==
                                                      _HomeFeedSection
                                                          .myReports,
                                                  onTap: () =>
                                                      _switchFeedSection(
                                                        _HomeFeedSection
                                                            .myReports,
                                                        reduceMotion,
                                                      ),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: _FeedSegmentButton(
                                                  key: const Key(
                                                    'home-tab-area-news',
                                                  ),
                                                  icon:
                                                      Icons.newspaper_outlined,
                                                  label: tr.primary(
                                                    'ព័ត៌មានតំបន់',
                                                    'News',
                                                  ),
                                                  selected:
                                                      _section ==
                                                      _HomeFeedSection.areaNews,
                                                  onTap: () =>
                                                      _switchFeedSection(
                                                        _HomeFeedSection
                                                            .areaNews,
                                                        reduceMotion,
                                                      ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                            child: AnimatedSwitcher(
                              duration: reduceMotion
                                  ? Duration.zero
                                  : AppMotion.fast,
                              switchInCurve: AppMotion.easeOut,
                              switchOutCurve: AppMotion.easeOut,
                              layoutBuilder:
                                  (currentChild, previousChildren) => Stack(
                                    alignment: Alignment.topCenter,
                                    children: [
                                      ...previousChildren,
                                      ?currentChild,
                                    ],
                                  ),
                              transitionBuilder: (child, animation) {
                                final fade = FadeTransition(
                                  opacity: animation,
                                  child: child,
                                );
                                if (reduceMotion) return fade;
                                final isMyReports =
                                    child.key ==
                                    const ValueKey(_HomeFeedSection.myReports);
                                final offsetX = isMyReports ? -0.03 : 0.03;
                                return SlideTransition(
                                  position: Tween<Offset>(
                                    begin: Offset(offsetX, 0),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: fade,
                                );
                              },
                              child: _section == _HomeFeedSection.myReports
                                  ? Column(
                                      key: const ValueKey(
                                        _HomeFeedSection.myReports,
                                      ),
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (activeReports.isEmpty)
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(20),
                                            decoration: BoxDecoration(
                                              color: AppColors.paper,
                                              borderRadius:
                                                  BorderRadius.circular(22),
                                              border: Border.all(
                                                color: AppColors.border,
                                              ),
                                            ),
                                            child: Column(
                                              children: [
                                                Container(
                                                  width: 44,
                                                  height: 44,
                                                  decoration:
                                                      const BoxDecoration(
                                                        color:
                                                            AppColors.tealSoft,
                                                        shape: BoxShape.circle,
                                                      ),
                                                  child: const Icon(
                                                    Icons.track_changes_rounded,
                                                    size: 22,
                                                    color: AppColors.teal,
                                                  ),
                                                ),
                                                const SizedBox(height: 10),
                                                Text(
                                                  tr.primary(
                                                    'មិនទាន់មានរបាយការណ៍កំពុងតាមដានទេ',
                                                    'No active reports being tracked yet.',
                                                  ),
                                                  textAlign: TextAlign.center,
                                                  style: const TextStyle(
                                                    color: AppColors.ink,
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                                const SizedBox(height: 12),
                                                OutlinedButton.icon(
                                                  onPressed: widget.onReport,
                                                  style: OutlinedButton.styleFrom(
                                                    minimumSize: const Size(
                                                      48,
                                                      48,
                                                    ),
                                                    foregroundColor:
                                                        AppColors.teal,
                                                    side: const BorderSide(
                                                      color: AppColors.teal,
                                                    ),
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            999,
                                                          ),
                                                    ),
                                                  ),
                                                  icon: const Icon(
                                                    Icons.add_a_photo_outlined,
                                                    size: 16,
                                                  ),
                                                  label: Text(
                                                    tr.primary(
                                                      'រាយការណ៍បញ្ហាដំបូង',
                                                      'Report first issue',
                                                    ),
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 12.5,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          )
                                        else
                                          for (final report
                                              in activeReports.take(2)) ...[
                                            _TrackingSummaryCard(
                                              report: report,
                                              tr: tr,
                                              onTap: () => Navigator.push<void>(
                                                context,
                                                MaterialPageRoute<void>(
                                                  builder: (_) => TrackingPage(
                                                    reportId: report.id,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 12),
                                          ],
                                      ],
                                    )
                                  : Column(
                                      key: const ValueKey(
                                        _HomeFeedSection.areaNews,
                                      ),
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          alignment:
                                              WrapAlignment.spaceBetween,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 11,
                                                    vertical: 5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: AppColors.tealSoft,
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(
                                                    Icons.location_city_rounded,
                                                    size: 13,
                                                    color: AppColors.teal,
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Flexible(
                                                    child: Text(
                                                      tr.primary(
                                                        newsAreaLabel.khmer,
                                                        newsAreaLabel.english,
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color:
                                                            AppColors.tealDark,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            TextButton(
                                              key: const Key(
                                                'open-area-news-btn',
                                              ),
                                              onPressed: () =>
                                                  Navigator.push<void>(
                                                    context,
                                                    MaterialPageRoute<void>(
                                                      builder: (_) =>
                                                          const AreaNewsPage(),
                                                    ),
                                                  ),
                                              style: TextButton.styleFrom(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 8,
                                                    ),
                                                minimumSize: const Size(48, 48),
                                              ),
                                              child: Text(
                                                tr.primary(
                                                  'ប្តូរខណ្ឌ/សង្កាត់',
                                                  'Change district',
                                                ),
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.teal,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 10),
                                        if (areaNewsReports.isEmpty)
                                          _AreaNewsPreviewCard(
                                            areaKhmer: newsAreaLabel.khmer,
                                            areaEnglish: newsAreaLabel.english,
                                            tr: tr,
                                            onOpenNews: () =>
                                                Navigator.push<void>(
                                                  context,
                                                  MaterialPageRoute<void>(
                                                    builder: (_) =>
                                                        const AreaNewsPage(),
                                                  ),
                                                ),
                                          )
                                        else
                                          for (final report
                                              in areaNewsReports.take(2)) ...[
                                            _TrackingSummaryCard(
                                              report: report,
                                              tr: tr,
                                              showMineBadge: report.isMine,
                                              heroPrefix: 'home-news-photo',
                                              onTap: () => Navigator.push<void>(
                                                context,
                                                MaterialPageRoute<void>(
                                                  builder: (_) => TrackingPage(
                                                    reportId: report.id,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 12),
                                          ],
                                      ],
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ),
          ),
        ),
        ),
      ],
    );
  }
}

/// Illustrated curved Khmer backdrop for the `Tracking | Area News` card,
/// smoothly morphing between Mekong Teal (`My Reports`) and Riverfront Dawn (`Area News`).
class _FeedSectionBackdropPainter extends CustomPainter {
  _FeedSectionBackdropPainter({
    required Animation<double> animation,
    required this.reduceMotion,
  }) : _animation = animation,
       super(repaint: animation);

  final Animation<double> _animation;
  final bool reduceMotion;

  @override
  void paint(Canvas canvas, Size size) {
    final t = _animation.value;
    final motionT = reduceMotion ? 0.0 : t;
    final rect = Offset.zero & size;

    // 1. Background gradient morphing Mekong Teal <-> Riverfront Dawn
    final topColor = Color.lerp(
      const Color(0xFF005F51),
      const Color(0xFF0A4E55),
      t,
    )!;
    final bottomColor = Color.lerp(
      const Color(0xFF138270),
      const Color(0xFF1A716A),
      t,
    )!;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [topColor, bottomColor],
        ).createShader(rect),
    );

    // Warm dawn saffron glow entering for Area News
    if (t > 0.01) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0.82, 0.25),
            radius: 0.9,
            colors: [
              AppColors.saffron.withValues(alpha: 0.24 * t),
              Colors.transparent,
            ],
          ).createShader(rect),
      );
    }

    // 2. Hanging Khmer lanterns on top-left (shift depth on transition)
    _drawLantern(
      canvas,
      x: 28,
      cordLength: 18 - (motionT * 6),
      radius: 11,
      bodyColor: Colors.white.withValues(alpha: 0.16),
      glowColor: AppColors.saffron.withValues(alpha: 0.55),
    );
    _drawLantern(
      canvas,
      x: 62,
      cordLength: 10 + (motionT * 7),
      radius: 8,
      bodyColor: Colors.white.withValues(alpha: 0.12),
      glowColor: AppColors.saffron.withValues(alpha: 0.42),
    );

    // 3. Minimalist tracking clock / sun disc on top-right
    final clockCenter = Offset(size.width - 38 - (motionT * 10), 28);
    canvas.drawCircle(
      clockCenter,
      14,
      Paint()..color = Colors.white.withValues(alpha: 0.15),
    );
    final handPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      clockCenter,
      Offset(clockCenter.dx, clockCenter.dy - 7),
      handPaint,
    );
    canvas.drawLine(
      clockCenter,
      Offset(clockCenter.dx + 5, clockCenter.dy + 2),
      handPaint,
    );

    // 4. Phnom Penh skyline silhouette rising gently when switching to Area News
    if (t > 0.02) {
      final skyY = size.height * 0.72 + (1.0 - motionT) * 8;
      final skyPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.14 * t);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(size.width * 0.28, skyY - 26, 16, 36),
          const Radius.circular(3),
        ),
        skyPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(size.width * 0.34, skyY - 38, 18, 48),
          const Radius.circular(3),
        ),
        skyPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(size.width * 0.42, skyY - 20, 22, 30),
          const Radius.circular(3),
        ),
        skyPaint,
      );
    }

    // 5. Soft botanical foliage tucked into lower-right wave
    final leafPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14);
    final leafBase = Offset(size.width - 28, size.height * 0.78);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(leafBase.dx - 8, leafBase.dy - 14),
        width: 14,
        height: 28,
      ),
      leafPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(leafBase.dx + 6, leafBase.dy - 10),
        width: 12,
        height: 22,
      ),
      leafPaint,
    );

    // 6. Sweeping white curved wave along the bottom rolling left <-> right
    final waveY = size.height * 0.72;
    final ctrl1Y = lerpDouble(waveY - 20, waveY + 14, motionT)!;
    final ctrl2Y = lerpDouble(waveY + 14, waveY - 20, motionT)!;
    final wavePath = Path()
      ..moveTo(0, waveY + 4)
      ..cubicTo(
        size.width * 0.32,
        ctrl1Y,
        size.width * 0.68,
        ctrl2Y,
        size.width,
        waveY,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(wavePath, Paint()..color = Colors.white);
  }

  void _drawLantern(
    Canvas canvas, {
    required double x,
    required double cordLength,
    required double radius,
    required Color bodyColor,
    required Color glowColor,
  }) {
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, cordLength),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.28)
        ..strokeWidth = 1.4,
    );
    final domeRect = Rect.fromCenter(
      center: Offset(x, cordLength + radius * 0.6),
      width: radius * 2,
      height: radius * 1.4,
    );
    canvas.drawArc(domeRect, 3.14159, 3.14159, true, Paint()..color = bodyColor);
    canvas.drawCircle(
      Offset(x, cordLength + radius * 0.7),
      radius * 0.34,
      Paint()..color = glowColor,
    );
  }

  @override
  bool shouldRepaint(covariant _FeedSectionBackdropPainter oldDelegate) =>
      oldDelegate._animation != _animation ||
      oldDelegate.reduceMotion != reduceMotion;
}

class _FeedSegmentButton extends StatelessWidget {
  const _FeedSegmentButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? AppColors.teal : AppColors.muted,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.ink : AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AreaNewsPreviewCard extends StatelessWidget {
  const _AreaNewsPreviewCard({
    required this.areaKhmer,
    required this.areaEnglish,
    required this.tr,
    required this.onOpenNews,
  });

  final String areaKhmer;
  final String areaEnglish;
  final Bilingual tr;
  final VoidCallback onOpenNews;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.cardShadow,
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.tealSoft,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.location_city_rounded,
                  size: 14,
                  color: AppColors.teal,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    tr.primary(areaKhmer, areaEnglish),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.tealDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Icon(Icons.newspaper_rounded, size: 32, color: AppColors.teal),
          const SizedBox(height: 10),
          BilingualText(
            bilingual: tr,
            khmer: 'មិនទាន់មានព័ត៌មានរបាយការណ៍ក្នុងសង្កាត់/ខណ្ឌនេះទេ',
            english: 'No community reports in this Sangkat/Khan yet',
            fontSize: 14,
            crossAxisAlignment: CrossAxisAlignment.center,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            key: const Key('open-area-news-btn'),
            onPressed: onOpenNews,
            icon: const Icon(Icons.explore_outlined, size: 18),
            label: Text(tr.paired('បើកទំព័រព័ត៌មាន', 'Open Area News')),
          ),
        ],
      ),
    );
  }
}

class _TrackingSummaryCard extends StatelessWidget {
  const _TrackingSummaryCard({
    required this.report,
    required this.tr,
    required this.onTap,
    this.showMineBadge = false,
    this.heroPrefix = 'report-photo',
  });

  final CivicReport report;
  final Bilingual tr;
  final VoidCallback onTap;
  final bool showMineBadge;
  final String heroPrefix;

  @override
  Widget build(BuildContext context) {
    final stage = report.status.stageNumber;
    return Semantics(
      button: true,
      child: MergeSemantics(
        child: PressableScale(
          pressedScale: 0.985,
          duration: AppMotion.press,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(24),
            child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
            boxShadow: AppColors.cardShadow,
          ),
          child: Row(
            children: [
              Hero(
                tag: '$heroPrefix-${report.id}',
                child: ReportPhoto(
                  category: report.category,
                  localPhotoPath: report.localPhotoPath,
                  assetPath: report.status == ReportStatus.resolved
                      ? (report.resolvedAfterAssetPath ?? report.photoAssetPath)
                      : report.photoAssetPath,
                  width: 70,
                  height: 70,
                  borderRadius: 16,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BilingualText(
                      bilingual: tr,
                      khmer: report.khmerTitle,
                      english:
                          '${report.englishTitle} · ${report.englishLocation.split('·').first.trim()}',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      maxLines: 2,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (showMineBadge)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.tealSoft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              tr.primary('របស់ខ្ញុំ', 'Mine'),
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: AppColors.tealDark,
                              ),
                            ),
                          ),
                        if (report.syncStatus != SyncStatus.synced)
                          SyncStatusBadge(
                            status: report.syncStatus,
                            bilingual: tr,
                          ),
                        PriorityBadge(
                          breakdown: report.priority,
                          bilingual: tr,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Semantics(
                      label: tr.primary(
                        'ដំណាក់កាល $stage នៃ 4៖ ${tr.statusPrimary(report.status)}',
                        'Stage $stage of 4: ${tr.statusPrimary(report.status)}',
                      ),
                      child: Row(
                        children: [
                          for (var i = 1; i <= 4; i++) ...[
                            Expanded(
                              child: Container(
                                height: 4.5,
                                decoration: BoxDecoration(
                                  color: i <= stage
                                      ? (i == stage &&
                                                report.status ==
                                                    ReportStatus.crewDispatched
                                            ? const Color(0xFFB36B00)
                                            : AppColors.teal)
                                      : const Color(0xFF8C867B),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                            if (i < 4) const SizedBox(width: 4),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Icon(
                          report.status == ReportStatus.crewDispatched
                              ? Icons.construction_rounded
                              : Icons.schedule_rounded,
                          size: 13,
                          color: AppColors.teal,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            tr.primary(
                              report.status.khmerLabel,
                              report.status.englishLabel,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.teal,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        LiveRelativeTimeText(
                          timestamp: report.createdAt,
                          englishFirst: tr.englishFirst,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      ),
      ),
    );
  }
}
