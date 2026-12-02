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
    required this.titleKhmer,
    required this.titleEnglish,
    required this.subtitleKhmer,
    required this.subtitleEnglish,
    required this.assetPath,
    required this.backdropColor,
    required this.eyebrowColor,
    required this.fallbackIcon,
    required this.onTap,
  });

  final String keyValue;
  final String eyebrowKhmer;
  final String eyebrowEnglish;
  final String titleKhmer;
  final String titleEnglish;
  final String subtitleKhmer;
  final String subtitleEnglish;
  final String assetPath;
  final Color backdropColor;
  final Color eyebrowColor;
  final IconData fallbackIcon;
  final VoidCallback onTap;
}

/// Swipeable 4-slide Khmer + JAKI editorial promo banner carousel placed
/// directly below the Home Hero Report Card.
class HomePromoBannerCarousel extends StatefulWidget {
  const HomePromoBannerCarousel({
    super.key,
    required this.tr,
    required this.onReport,
    required this.onOpenMap,
    required this.onOpenAreaNews,
    required this.onOpenHotlines,
  });

  final Bilingual tr;
  final VoidCallback onReport;
  final VoidCallback onOpenMap;
  final VoidCallback onOpenAreaNews;
  final VoidCallback onOpenHotlines;

  @override
  State<HomePromoBannerCarousel> createState() =>
      _HomePromoBannerCarouselState();
}

class _HomePromoBannerCarouselState extends State<HomePromoBannerCarousel> {
  PageController? _controller;
  double _activeViewportFraction = 0.92;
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
      titleKhmer: 'អ្នកប្រើថ្មីក្នុង SrolanhCity',
      titleEnglish: 'New to SrolanhCity',
      subtitleKhmer: 'ថតរូប និងរាយការណ៍បញ្ហាក្នុង ៣០ វិនាទី',
      subtitleEnglish: 'Snap a photo & report in 30s',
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
      titleKhmer: 'រុករកផែនទីកម្ពុជា',
      titleEnglish: 'Explore Cambodia Map',
      subtitleKhmer: 'តាមដានរបាយការណ៍ផ្ទាល់ជុំវិញតំបន់អ្នក',
      subtitleEnglish: 'Live civic reports & status near you',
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
      titleKhmer: 'រដូវវស្សា និងទីក្រុងស្អាត',
      titleEnglish: 'Rainy Season & Clean City',
      subtitleKhmer: 'ព័ត៌មានលិចទឹក និងដំណឹងសហគមន៍ថ្មីៗ',
      subtitleEnglish: 'Flood alerts & neighborhood updates',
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
      titleKhmer: 'លេខបន្ទាន់ និងសេវាសាធារណៈ',
      titleEnglish: 'Emergency & Utility Hotlines',
      subtitleKhmer: 'SOS 117 · 118 · 119 · EDC 1298 · 1190',
      subtitleEnglish: 'SOS 117 · 118 · 119 · EDC 1298 · 1190',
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
    final cardHeight = (148.0 + ((textScale - 1.0).clamp(0.0, 1.2) * 84.0));

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportFraction = constraints.maxWidth >= 600 ? 0.68 : 0.92;
        final controller = _ensureController(viewportFraction);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: cardHeight,
              child: PageView.builder(
                key: const Key('home-banner-pageview'),
                controller: controller,
                padEnds: false,
                itemCount: items.length,
                onPageChanged: (index) {
                  if (_currentPage == index) return;
                  setState(() => _currentPage = index);
                },
                itemBuilder: (context, index) {
                  final item = items[index];
                  return AnimatedBuilder(
                    animation: controller,
                    builder: (context, child) {
                      double page = _currentPage.toDouble();
                      if (controller.hasClients &&
                          controller.position.haveDimensions) {
                        page = controller.page ?? _currentPage.toDouble();
                      }
                      final signedDelta = (page - index).clamp(-1.0, 1.0);
                      final absDelta = signedDelta.abs();
                      final scale = reduceMotion
                          ? 1.0
                          : 1.0 - (absDelta * 0.04);
                      final opacity = reduceMotion
                          ? 1.0
                          : 1.0 - (absDelta * 0.14);
                      final parallaxX = reduceMotion ? 0.0 : signedDelta * 12.0;

                      return Padding(
                        padding: EdgeInsets.only(
                          right: index == items.length - 1 ? 0 : 12,
                        ),
                        child: Opacity(
                          opacity: opacity.clamp(0.86, 1.0),
                          child: Transform.scale(
                            scale: scale,
                            alignment: Alignment.centerLeft,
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
                      );
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < items.length; i++)
                  _BannerDotIndicator(
                    key: Key('home-banner-dot-$i'),
                    active: i == _currentPage,
                    reduceMotion: reduceMotion,
                    label: widget.tr.primary(
                      'ផ្ទាំង ${i + 1} នៃ ${items.length}',
                      'Banner ${i + 1} of ${items.length}',
                    ),
                    onTap: () => _jumpOrAnimateTo(i, reduceMotion),
                  ),
              ],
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
    final primaryTitle = tr.primary(item.titleKhmer, item.titleEnglish);
    final primarySubtitle = tr.primary(
      item.subtitleKhmer,
      item.subtitleEnglish,
    );
    final primaryEyebrow = tr.primary(item.eyebrowKhmer, item.eyebrowEnglish);

    return Semantics(
      button: true,
      excludeSemantics: true,
      label: '$primaryEyebrow. $primaryTitle. $primarySubtitle',
      child: PressableScale(
        pressedScale: 0.98,
        duration: AppMotion.press,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: AppColors.cardShadow,
          ),
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: const BorderSide(color: AppColors.border),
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
                    flex: 36,
                    child: ColoredBox(
                      color: item.backdropColor,
                      child: ClipRect(
                        child: Transform.translate(
                          offset: Offset(parallaxX, 0),
                          child: Transform.scale(
                            scale: 1.06,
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
                    ),
                  ),
                  Expanded(
                    flex: 64,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(13, 10, 12, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: item.eyebrowColor.withValues(alpha: 0.11),
                              borderRadius: BorderRadius.circular(999),
                            ),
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
                          const SizedBox(height: 6),
                          Text(
                            primaryTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.ink,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 4),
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

class _BannerDotIndicator extends StatelessWidget {
  const _BannerDotIndicator({
    super.key,
    required this.active,
    required this.reduceMotion,
    required this.label,
    required this.onTap,
  });

  final bool active;
  final bool reduceMotion;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      excludeSemantics: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            child: AnimatedContainer(
              duration: reduceMotion ? Duration.zero : AppMotion.fast,
              curve: AppMotion.easeInOut,
              width: active ? 24 : 7,
              height: 7,
              decoration: BoxDecoration(
                color: active ? AppColors.teal : const Color(0xFF8C867B),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
