import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/motion.dart';

class _KhmerBannerItem {
  const _KhmerBannerItem({
    required this.keyValue,
    required this.eyebrowKhmer,
    required this.eyebrowEnglish,
    required this.eyebrowIcon,
    required this.titleKhmer,
    required this.titleEnglish,
    required this.subtitleKhmer,
    required this.subtitleEnglish,
    required this.ctaKhmer,
    required this.ctaEnglish,
    required this.assetPath,
    required this.backdropColor,
    required this.eyebrowColor,
    required this.fallbackIcon,
    required this.onTap,
  });

  final String keyValue;
  final String eyebrowKhmer;
  final String eyebrowEnglish;
  final IconData eyebrowIcon;
  final String titleKhmer;
  final String titleEnglish;
  final String subtitleKhmer;
  final String subtitleEnglish;
  final String ctaKhmer;
  final String ctaEnglish;
  final String assetPath;
  final Color backdropColor;
  final Color eyebrowColor;
  final IconData fallbackIcon;
  final VoidCallback onTap;
}

/// Full-bleed swipeable 4-slide Khmer + JAKI editorial promo banner carousel
/// placed directly below the Home Hero Report Card.
class HomePromoBannerCarousel extends StatefulWidget {
  const HomePromoBannerCarousel({
    super.key,
    required this.tr,
    required this.onReport,
    required this.onOpenMap,
    required this.onOpenAreaNews,
    required this.onOpenHotlines,
    this.fullWidthCards = false,
  });

  final Bilingual tr;
  final VoidCallback onReport;
  final VoidCallback onOpenMap;
  final VoidCallback onOpenAreaNews;
  final VoidCallback onOpenHotlines;
  final bool fullWidthCards;

  @override
  State<HomePromoBannerCarousel> createState() =>
      _HomePromoBannerCarouselState();
}

class _HomePromoBannerCarouselState extends State<HomePromoBannerCarousel> {
  PageController? _controller;
  double _activeViewportFraction = 0.88;
  int _currentPage = 0;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  PageController _ensureController(double viewportFraction) {
    if (_controller != null &&
        (_activeViewportFraction - viewportFraction).abs() < 0.01) {
      return _controller!;
    }
    final oldController = _controller;
    _activeViewportFraction = viewportFraction;
    _controller = PageController(
      initialPage: _currentPage,
      viewportFraction: viewportFraction,
    );
    oldController?.dispose();
    return _controller!;
  }

  List<_KhmerBannerItem> _buildItems() => [
    _KhmerBannerItem(
      keyValue: 'home-banner-newbie',
      eyebrowKhmer: 'គួរសាកល្បង',
      eyebrowEnglish: 'Must-Try',
      eyebrowIcon: Icons.auto_awesome_rounded,
      titleKhmer: 'អ្នកប្រើថ្មីក្នុង SrolanhCity',
      titleEnglish: 'New to SrolanhCity',
      subtitleKhmer: 'ថតរូប និងរាយការណ៍បញ្ហាក្នុង ៣០ វិនាទី',
      subtitleEnglish: 'Snap a photo & report in 30s',
      ctaKhmer: 'រាយការណ៍ឥឡូវ',
      ctaEnglish: 'Report now',
      assetPath: 'assets/banners/banner_newbie_khmer.jpg',
      backdropColor: const Color(0xFFDFF4EE),
      eyebrowColor: AppColors.teal,
      fallbackIcon: Icons.camera_alt_outlined,
      onTap: widget.onReport,
    ),
    _KhmerBannerItem(
      keyValue: 'home-banner-explore',
      eyebrowKhmer: 'មគ្គុទ្ទេសក៍',
      eyebrowEnglish: 'Guide',
      eyebrowIcon: Icons.explore_outlined,
      titleKhmer: 'រុករកផែនទីកម្ពុជា',
      titleEnglish: 'Explore Cambodia Map',
      subtitleKhmer: 'តាមដានរបាយការណ៍ផ្ទាល់ជុំវិញតំបន់អ្នក',
      subtitleEnglish: 'Live civic reports & status near you',
      ctaKhmer: 'បើកផែនទី',
      ctaEnglish: 'Open map',
      assetPath: 'assets/banners/banner_explore_cambodia.jpg',
      backdropColor: const Color(0xFFFCEBD0),
      eyebrowColor: const Color(0xFF9A5B00),
      fallbackIcon: Icons.map_outlined,
      onTap: widget.onOpenMap,
    ),
    _KhmerBannerItem(
      keyValue: 'home-banner-rainy',
      eyebrowKhmer: 'រដូវវស្សា',
      eyebrowEnglish: 'Seasonal',
      eyebrowIcon: Icons.water_drop_outlined,
      titleKhmer: 'រដូវវស្សា និងទីក្រុងស្អាត',
      titleEnglish: 'Rainy Season & Clean City',
      subtitleKhmer: 'ព័ត៌មានលិចទឹក និងដំណឹងសហគមន៍ថ្មីៗ',
      subtitleEnglish: 'Flood alerts & neighborhood updates',
      ctaKhmer: 'មើលព័ត៌មាន',
      ctaEnglish: 'Area updates',
      assetPath: 'assets/banners/banner_rainy_clean_city.jpg',
      backdropColor: const Color(0xFFDDF0F2),
      eyebrowColor: AppColors.tealDark,
      fallbackIcon: Icons.water_drop_outlined,
      onTap: widget.onOpenAreaNews,
    ),
    _KhmerBannerItem(
      keyValue: 'home-banner-hotlines',
      eyebrowKhmer: 'សេវាបន្ទាន់ 24/7',
      eyebrowEnglish: '24/7 Hotlines',
      eyebrowIcon: Icons.local_police_outlined,
      titleKhmer: 'លេខបន្ទាន់ និងសេវាសាធារណៈ',
      titleEnglish: 'Emergency & Utility Hotlines',
      subtitleKhmer: 'SOS 117 · 118 · 119 · EDC 1298 · 1190',
      subtitleEnglish: 'SOS 117 · 118 · 119 · EDC 1298 · 1190',
      ctaKhmer: 'បើក SOS',
      ctaEnglish: 'Open SOS',
      assetPath: 'assets/banners/banner_hotlines_khmer.jpg',
      backdropColor: const Color(0xFFFDECE8),
      eyebrowColor: AppColors.danger,
      fallbackIcon: Icons.emergency_outlined,
      onTap: widget.onOpenHotlines,
    ),
  ];

  void _jumpOrAnimateTo(int index, bool reduceMotion) {
    final controller = _controller;
    if (controller == null || !controller.hasClients) return;
    HapticFeedback.selectionClick();
    if (reduceMotion) {
      controller.jumpToPage(index);
    } else {
      controller.animateToPage(
        index,
        duration: AppMotion.standard,
        curve: AppMotion.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _buildItems();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final cardHeight = 158.0 + ((textScale - 1.0).clamp(0.0, 2.0) * 105.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportFraction = widget.fullWidthCards
            ? 1.0
            : (constraints.maxWidth >= 600 ? 0.64 : 0.88);
        final controller = _ensureController(viewportFraction);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: cardHeight + 12,
              child: PageView.builder(
                key: const Key('home-banner-pageview'),
                controller: controller,
                padEnds: true,
                clipBehavior: Clip.none,
                itemCount: items.length,
                onPageChanged: (index) {
                  if (_currentPage == index) return;
                  setState(() => _currentPage = index);
                },
                itemBuilder: (context, index) {
                  final item = items[index];
                  return AnimatedBuilder(
                    animation: controller,
                    builder: (context, _) {
                      double page = _currentPage.toDouble();
                      if (controller.hasClients &&
                          controller.position.haveDimensions) {
                        page = controller.page ?? _currentPage.toDouble();
                      }
                      final signedDelta = (page - index).clamp(-1.0, 1.0);
                      final absDelta = signedDelta.abs();
                      final scale = reduceMotion
                          ? 1.0
                          : 1.0 - (absDelta * 0.07);
                      final translateY = reduceMotion ? 0.0 : absDelta * 4.0;
                      final opacity = reduceMotion
                          ? 1.0
                          : 1.0 - (absDelta * 0.18);
                      final parallaxX = reduceMotion ? 0.0 : signedDelta * 8.0;

                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        child: Opacity(
                          opacity: opacity.clamp(0.82, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, translateY),
                            child: Transform.scale(
                              scale: scale,
                              child: ExcludeSemantics(
                                excluding: index != _currentPage,
                                child: _BannerSplitCard(
                                  item: item,
                                  tr: widget.tr,
                                  parallaxX: parallaxX,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            Center(
              child: Focus(
                onKeyEvent: (_, event) {
                  if (event is! KeyDownEvent) return KeyEventResult.ignored;
                  if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
                      _currentPage < items.length - 1) {
                    _jumpOrAnimateTo(_currentPage + 1, reduceMotion);
                    return KeyEventResult.handled;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
                      _currentPage > 0) {
                    _jumpOrAnimateTo(_currentPage - 1, reduceMotion);
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: Semantics(
                  label: widget.tr.primary(
                    'ផ្ទាំងផ្សព្វផ្សាយ',
                    'Promo banners',
                  ),
                  value: widget.tr.primary(
                    '${_currentPage + 1} នៃ ${items.length}',
                    '${_currentPage + 1} of ${items.length}',
                  ),
                  increasedValue: _currentPage < items.length - 1
                      ? widget.tr.primary(
                          '${_currentPage + 2} នៃ ${items.length}',
                          '${_currentPage + 2} of ${items.length}',
                        )
                      : null,
                  decreasedValue: _currentPage > 0
                      ? widget.tr.primary(
                          '$_currentPage នៃ ${items.length}',
                          '$_currentPage of ${items.length}',
                        )
                      : null,
                  onIncrease: _currentPage < items.length - 1
                      ? () => _jumpOrAnimateTo(_currentPage + 1, reduceMotion)
                      : null,
                  onDecrease: _currentPage > 0
                      ? () => _jumpOrAnimateTo(_currentPage - 1, reduceMotion)
                      : null,
                  onTap: () => _jumpOrAnimateTo(
                    (_currentPage + 1) % items.length,
                    reduceMotion,
                  ),
                  child: ExcludeSemantics(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 96,
                        minHeight: 48,
                      ),
                      child: AnimatedBuilder(
                        animation: controller,
                        builder: (context, _) {
                          double page = _currentPage.toDouble();
                          if (controller.hasClients &&
                              controller.position.haveDimensions) {
                            page = controller.page ?? _currentPage.toDouble();
                          }
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (var i = 0; i < items.length; i++)
                                _BannerPillDot(
                                  key: Key('home-banner-dot-$i'),
                                  activeProgress: reduceMotion
                                      ? (i == _currentPage ? 1.0 : 0.0)
                                      : (1.0 - (page - i).abs()).clamp(
                                          0.0,
                                          1.0,
                                        ),
                                  onTap: () => _jumpOrAnimateTo(i, reduceMotion),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _BannerSplitCard extends StatelessWidget {
  const _BannerSplitCard({
    required this.item,
    required this.tr,
    required this.parallaxX,
  });

  final _KhmerBannerItem item;
  final Bilingual tr;
  final double parallaxX;

  @override
  Widget build(BuildContext context) {
    final primaryEyebrow = tr.primary(item.eyebrowKhmer, item.eyebrowEnglish);
    final primaryTitle = tr.primary(item.titleKhmer, item.titleEnglish);
    final primarySubtitle = tr.primary(
      item.subtitleKhmer,
      item.subtitleEnglish,
    );
    final primaryCta = tr.primary(item.ctaKhmer, item.ctaEnglish);

    return Semantics(
      button: true,
      excludeSemantics: true,
      label: '$primaryEyebrow. $primaryTitle. $primarySubtitle. $primaryCta',
      child: PressableScale(
        pressedScale: 0.98,
        duration: AppMotion.press,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                color: Color(0x140E2A26),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(
                color: item.eyebrowColor.withValues(alpha: 0.16),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: Key(item.keyValue),
              onTap: () {
                HapticFeedback.selectionClick();
                item.onTap();
              },
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 38,
                    child: ColoredBox(
                      color: item.backdropColor,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRect(
                            child: Transform.translate(
                              offset: Offset(parallaxX, 0),
                              child: Transform.scale(
                                scale: 1.14,
                                child: Image.asset(
                                  item.assetPath,
                                  fit: BoxFit.cover,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, _, _) => Center(
                                    child: Icon(
                                      item.fallbackIcon,
                                      size: 40,
                                      color: item.eyebrowColor,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 0,
                            bottom: 0,
                            right: 0,
                            width: 12,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                    colors: [
                                      Colors.white.withValues(alpha: 0.0),
                                      Colors.white.withValues(alpha: 0.85),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 62,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.white,
                            item.backdropColor.withValues(alpha: 0.26),
                          ],
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 14, 11),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: item.eyebrowColor.withValues(
                                      alpha: 0.11,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        item.eyebrowIcon,
                                        size: 11,
                                        color: item.eyebrowColor,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          primaryEyebrow,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: item.eyebrowColor,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.15,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  primaryTitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.ink,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.24,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  primarySubtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.muted,
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w500,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    primaryCta,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: item.eyebrowColor,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 13,
                                  color: item.eyebrowColor,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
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

class _BannerPillDot extends StatelessWidget {
  const _BannerPillDot({
    super.key,
    required this.activeProgress,
    required this.onTap,
  });

  final double activeProgress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final width = lerpDouble(7.0, 24.0, activeProgress)!;
    final color = Color.lerp(
      const Color(0xFF8C867B),
      AppColors.teal,
      activeProgress,
    )!;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 14),
        child: Container(
          width: width,
          height: 7,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
    );
  }
}
