import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/models/cambodia_locations.dart';
import '../../../domain/models/report_models.dart';
import '../../core/assistant/assistant_chat_panel.dart';
import '../../core/assistant/assistant_scope.dart';
import '../../core/l10n.dart';
import '../../core/report_scope.dart';
import '../../core/theme.dart';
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
  const HomePage({super.key, required this.onReport, required this.onOpenMap});

  final VoidCallback onReport;
  final VoidCallback onOpenMap;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  _HomeFeedSection _section = _HomeFeedSection.myReports;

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
        const Positioned.fill(child: _HomeAtmosphericBackdrop()),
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
                child: SingleChildScrollView(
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
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.78),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: AppColors.border),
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Tracking & Area News Section Header
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: BilingualText(
                          bilingual: tr,
                          khmer: _section == _HomeFeedSection.myReports
                              ? 'កំពុងតាមដាន'
                              : 'ព័ត៌មានតំបន់',
                          english: _section == _HomeFeedSection.myReports
                              ? 'Tracking'
                              : 'Area news',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          isHeader: true,
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: () => Navigator.push<void>(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                _section == _HomeFeedSection.myReports
                                ? const MyReportsPage(
                                    initialTab: ReportsHubTab.myReports,
                                  )
                                : const AreaNewsPage(),
                          ),
                        ),
                        child: Text(
                          tr.primary('មើលទាំងអស់', 'See all'),
                          style: const TextStyle(
                            color: AppColors.teal,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Side-by-side My Reports | Area News Switcher with sliding pill
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppColors.mutedSurface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: AnimatedAlign(
                            alignment: _section == _HomeFeedSection.myReports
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
                                  borderRadius: BorderRadius.circular(13),
                                  boxShadow: AppColors.cardShadow,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: _FeedSegmentButton(
                                key: const Key('home-tab-my-reports'),
                                icon: Icons.assignment_outlined,
                                label: tr.primary(
                                  'របាយការណ៍ខ្ញុំ',
                                  'My Reports',
                                ),
                                selected:
                                    _section == _HomeFeedSection.myReports,
                                onTap: () {
                                  if (_section == _HomeFeedSection.myReports) {
                                    return;
                                  }
                                  HapticFeedback.selectionClick();
                                  setState(
                                    () => _section = _HomeFeedSection.myReports,
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _FeedSegmentButton(
                                key: const Key('home-tab-area-news'),
                                icon: Icons.newspaper_outlined,
                                label: tr.primary('ព័ត៌មានតំបន់', 'News'),
                                selected: _section == _HomeFeedSection.areaNews,
                                onTap: () {
                                  if (_section == _HomeFeedSection.areaNews) {
                                    return;
                                  }
                                  HapticFeedback.selectionClick();
                                  setState(
                                    () => _section = _HomeFeedSection.areaNews,
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  AnimatedSwitcher(
                    duration: reduceMotion ? Duration.zero : AppMotion.fast,
                    switchInCurve: AppMotion.easeOut,
                    switchOutCurve: AppMotion.easeOut,
                    layoutBuilder: (currentChild, previousChildren) => Stack(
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
                            key: const ValueKey(_HomeFeedSection.myReports),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (activeReports.isEmpty)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(color: AppColors.border),
                                    boxShadow: AppColors.cardShadow,
                                  ),
                                  child: Column(
                                    children: [
                                      Container(
                                        width: 44,
                                        height: 44,
                                        decoration: const BoxDecoration(
                                          color: AppColors.tealSoft,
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
                                          minimumSize: const Size(48, 48),
                                          foregroundColor: AppColors.teal,
                                          side: const BorderSide(
                                            color: AppColors.teal,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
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
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                for (final report in activeReports.take(2)) ...[
                                  _TrackingSummaryCard(
                                    report: report,
                                    tr: tr,
                                    onTap: () => Navigator.push<void>(
                                      context,
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            TrackingPage(reportId: report.id),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                ],
                            ],
                          )
                        : Column(
                            key: const ValueKey(_HomeFeedSection.areaNews),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                alignment: WrapAlignment.spaceBetween,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.tealSoft,
                                      borderRadius: BorderRadius.circular(999),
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
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.tealDark,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  TextButton(
                                    key: const Key('open-area-news-btn'),
                                    onPressed: () => Navigator.push<void>(
                                      context,
                                      MaterialPageRoute<void>(
                                        builder: (_) => const AreaNewsPage(),
                                      ),
                                    ),
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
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
                                  onOpenNews: () => Navigator.push<void>(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => const AreaNewsPage(),
                                    ),
                                  ),
                                )
                              else
                                for (final report in areaNewsReports.take(
                                  2,
                                )) ...[
                                  _TrackingSummaryCard(
                                    report: report,
                                    tr: tr,
                                    showMineBadge: report.isMine,
                                    heroPrefix: 'home-news-photo',
                                    onTap: () => Navigator.push<void>(
                                      context,
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            TrackingPage(reportId: report.id),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                ],
                            ],
                          ),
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
        ),
      ],
    );
  }
}

/// Subtle layered Mekong Teal & Warm Saffron atmospheric background behind HomePage.
class _HomeAtmosphericBackdrop extends StatelessWidget {
  const _HomeAtmosphericBackdrop();

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(painter: const _HomeAtmosphericBackdropPainter()),
    );
  }
}

class _HomeAtmosphericBackdropPainter extends CustomPainter {
  const _HomeAtmosphericBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = AppColors.paper);

    // Top mint-teal atmospheric wash behind Greeting & Hero Card.
    final topWash = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.24, 0.44],
        colors: [Color(0xFFD6F1EA), Color(0xFFEDF8F4), AppColors.paper],
      ).createShader(rect);
    canvas.drawRect(rect, topWash);

    // Soft organic mint curve behind the Hero Card.
    final arcPath = Path()
      ..moveTo(0, size.height * 0.16)
      ..quadraticBezierTo(
        size.width * 0.45,
        size.height * 0.24,
        size.width,
        size.height * 0.12,
      )
      ..lineTo(size.width, 0)
      ..lineTo(0, 0)
      ..close();
    canvas.drawPath(
      arcPath,
      Paint()..color = AppColors.tealSoft.withValues(alpha: 0.45),
    );

    // Warm saffron-cream glow behind the carousel band.
    final saffronBloom = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.65, -0.08),
        radius: 0.8,
        colors: [
          const Color(0xFFFCEBD0).withValues(alpha: 0.55),
          AppColors.paper.withValues(alpha: 0.0),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, saffronBloom);
  }

  @override
  bool shouldRepaint(covariant _HomeAtmosphericBackdropPainter oldDelegate) =>
      false;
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
