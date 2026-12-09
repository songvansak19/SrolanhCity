import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/assistant/assistant_bubble_suppressor.dart';
import '../../core/l10n.dart';
import '../../core/report_scope.dart';
import '../../core/theme.dart';
import '../../core/widgets/bottom_padding.dart';
import '../../core/widgets/motion.dart';
import '../auth/auth_page.dart';
import '../shell/main_shell.dart';
import 'widgets/welcome_khmer_backdrop.dart';

class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key, this.forceAnimateBackdropForTest = false});

  /// Passes through to [WelcomeKhmerBackdrop.forceAnimateForTest] for motion tests.
  final bool forceAnimateBackdropForTest;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entranceController;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _entranceController.value = 1.0;
    } else if (_entranceController.status == AnimationStatus.dismissed) {
      _entranceController.forward();
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    super.dispose();
  }

  Widget _staggered({
    required double start,
    required double end,
    required bool reduceMotion,
    required Widget child,
  }) {
    final curve = CurvedAnimation(
      parent: _entranceController,
      curve: Interval(start, end, curve: AppMotion.easeOut),
    );
    return AnimatedBuilder(
      animation: curve,
      builder: (context, content) {
        final t = curve.value;
        if (reduceMotion) {
          return Opacity(opacity: t, child: content);
        }
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * 10.0),
            child: Transform.scale(
              scale: 0.96 + (0.04 * t),
              child: content,
            ),
          ),
        );
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final tr = Bilingual(repo.settings.englishFirst);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomInset = BottomPadding.of(context, minimum: 28);

    return AssistantBubbleSuppressor(
      child: Scaffold(
        backgroundColor: AppColors.paper,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: WelcomeKhmerBackdrop(
                forceAnimateForTest: widget.forceAnimateBackdropForTest,
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxHeight < 680;
                final isDesktop =
                    constraints.maxWidth >= kDesktopWebBreakpoint;
                final languageChip = ActionChip(
                  tooltip: tr.primary('ប្តូរភាសា', 'Switch language'),
                  backgroundColor: Colors.white.withValues(alpha: 0.9),
                  side: const BorderSide(color: AppColors.inputBorder),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  avatar: const Icon(
                    Icons.language,
                    size: 16,
                    color: AppColors.teal,
                  ),
                  label: Text(
                    repo.settings.englishFirst ? 'EN · ខ្មែរ' : 'ខ្មែរ · EN',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: AppColors.ink,
                    ),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    repo.updateSettings(
                      repo.settings.copyWith(
                        englishFirst: !repo.settings.englishFirst,
                      ),
                    );
                  },
                );

                final getStartedBtn = PressableScale(
                  pressedScale: 0.97,
                  duration: AppMotion.press,
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: double.infinity,
                      minHeight: 54,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: AppColors.fabShadow,
                    ),
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.teal,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 54),
                        padding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const MainShell(),
                          ),
                        );
                      },
                      child: Text(
                        tr.primary('ចាប់ផ្តើម', 'Get started'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                );

                final signInBtn = PressableScale(
                  pressedScale: 0.98,
                  duration: AppMotion.press,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: double.infinity,
                      minHeight: 50,
                    ),
                    child: OutlinedButton(
                      key: const Key('welcome-sign-in-btn'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.88),
                        foregroundColor: AppColors.tealDark,
                        padding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 16,
                        ),
                        side: const BorderSide(color: AppColors.teal),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        Navigator.push<void>(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const AuthPage(),
                          ),
                        );
                      },
                      child: Text(
                        tr.primary(
                          'ចូលគណនី ឬបន្តជាភ្ញៀវ',
                          'Sign in or continue as guest',
                        ),
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                );

                if (isDesktop) {
                  return Scrollbar(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        36,
                        topInset + 24,
                        36,
                        bottomInset,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight:
                              (constraints.maxHeight -
                                      topInset -
                                      24 -
                                      bottomInset)
                                  .clamp(0.0, double.infinity),
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            key: const Key('welcome-desktop-split'),
                            constraints: const BoxConstraints(maxWidth: 1120),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  flex: 7,
                                  child: _staggered(
                                    start: 0.0,
                                    end: 0.65,
                                    reduceMotion: reduceMotion,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.all(10),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(20),
                                                border: Border.all(
                                                  color: AppColors.teal
                                                      .withValues(alpha: 0.16),
                                                ),
                                                boxShadow: AppColors.cardShadow,
                                              ),
                                              child: Image.asset(
                                                'assets/srolanhcity-logo.png',
                                                width: 64,
                                                height: 64,
                                                fit: BoxFit.contain,
                                                semanticLabel: tr.primary(
                                                  'និមិត្តសញ្ញា ស្រឡាញ់ស៊ីធី',
                                                  'SrolanhCity crest',
                                                ),
                                                errorBuilder: (_, _, _) =>
                                                    const Icon(
                                                      Icons
                                                          .location_city_rounded,
                                                      size: 40,
                                                      color: AppColors.teal,
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(width: 14),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 10,
                                                          vertical: 4,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.tealSoft,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            999,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      tr.primary(
                                                        'ប្រព័ន្ធរាយការណ៍ពលរដ្ឋ ២៥ រាជធានី-ខេត្ត',
                                                        'Cambodia 25-Province Civic Platform',
                                                      ),
                                                      style: const TextStyle(
                                                        color:
                                                            AppColors.tealDark,
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    tr.paired(
                                                      'ស្រឡាញ់ទីក្រុង',
                                                      'SrolanhCity',
                                                    ),
                                                    style: const TextStyle(
                                                      color: AppColors.ink,
                                                      fontSize: 18,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 24),
                                        Semantics(
                                          header: true,
                                          child: Text(
                                            tr.primary(
                                              'ថតរូប · រាយការណ៍ · តាមដានការជួសជុល',
                                              'Snap · Report · Track Repairs',
                                            ),
                                            style: const TextStyle(
                                              color: AppColors.ink,
                                              fontSize: 34,
                                              fontWeight: FontWeight.w800,
                                              height: 1.24,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          tr.primary(
                                            'AI ជួយកំណត់ប្រភេទបញ្ហា រាយការណ៍ទៅអាជ្ញាធរត្រឹមត្រូវ និងតាមដានការជួសជុលប្រកបដោយតម្លាភាព',
                                            'AI classifies road issues, routes directly to the right Cambodian authority, and tracks every repair with photo proof.',
                                          ),
                                          style: const TextStyle(
                                            color: AppColors.muted,
                                            fontSize: 15.5,
                                            height: 1.58,
                                          ),
                                        ),
                                        const SizedBox(height: 24),
                                        _DesktopFeatureHighlightCard(
                                          icon: Icons.auto_awesome,
                                          title: tr.primary(
                                            'AI បែងចែកអាជ្ញាធរស្វ័យប្រវត្តិ',
                                            'AI Photo Triage & Auto-Routing',
                                          ),
                                          subtitle: tr.primary(
                                            'កំណត់ប្រភេទបញ្ហាផ្លូវ ភ្លើងបំភ្លឺ លូ និងសំរាមទៅកាន់ស្ថាប័នពាក់ព័ន្ធ',
                                            'Detects potholes, streetlights, drains, and waste and routes to MPWT, EDC, or local Khans.',
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        _DesktopFeatureHighlightCard(
                                          icon: Icons.mic_none_rounded,
                                          title: tr.primary(
                                            'រាយការណ៍ជាសំឡេងខ្មែរ និងតាមដានផ្ទាល់',
                                            'Khmer Voice Notes & Live Proof',
                                          ),
                                          subtitle: tr.primary(
                                            'បញ្ជូនព័ត៌មានរហ័ស និងមើលរូបភាពមុន-ក្រោយពេលជួសជុលរួច',
                                            'Dictate notes in Khmer or English and verify completed repairs with Before/After photos.',
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        _DesktopFeatureHighlightCard(
                                          icon: Icons.shield_outlined,
                                          title: tr.primary(
                                            'ឯកជនភាពជាអាទិភាព',
                                            'Privacy-by-Design Protection',
                                          ),
                                          subtitle: tr.primary(
                                            'លុបទិន្នន័យ EXIF រូបថតស្វ័យប្រវត្តិ និងការពារអត្តសញ្ញាណលើផែនទីសាធារណៈ',
                                            'Automatically strips camera EXIF GPS metadata and keeps public map pins anonymous.',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 40),
                                Expanded(
                                  flex: 5,
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 430,
                                      ),
                                      child: _staggered(
                                        start: 0.2,
                                        end: 1.0,
                                        reduceMotion: reduceMotion,
                                        child: Container(
                                          padding: const EdgeInsets.all(28),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius:
                                                BorderRadius.circular(28),
                                            border: Border.all(
                                              color: AppColors.border,
                                            ),
                                            boxShadow: AppColors.cardShadow,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      tr.primary(
                                                        'ចាប់ផ្តើមប្រើប្រាស់',
                                                        'Civic Portal',
                                                      ),
                                                      style: const TextStyle(
                                                        color: AppColors.ink,
                                                        fontSize: 17,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                  ),
                                                  languageChip,
                                                ],
                                              ),
                                              const SizedBox(height: 8),
                                              Text(
                                                tr.primary(
                                                  'រាយការណ៍បញ្ហាសាធារណៈ ឬចូលគណនីដើម្បីតាមដាននៅគ្រប់ឧបករណ៍។',
                                                  'Explore live civic reports right away or sign in to sync across devices.',
                                                ),
                                                style: const TextStyle(
                                                  color: AppColors.muted,
                                                  fontSize: 13.5,
                                                  height: 1.5,
                                                ),
                                              ),
                                              const SizedBox(height: 22),
                                              getStartedBtn,
                                              const SizedBox(height: 12),
                                              signInBtn,
                                              const SizedBox(height: 18),
                                              const Divider(
                                                height: 1,
                                                color: AppColors.border,
                                              ),
                                              const SizedBox(height: 14),
                                              Text(
                                                tr.primary(
                                                  'រៀបចំសម្រាប់ប្រជាពលរដ្ឋកម្ពុជា · SrolanhCity',
                                                  'Built for Cambodian Citizens · SrolanhCity',
                                                ),
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  color: AppColors.muted,
                                                  fontSize: 12,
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
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }

                return Scrollbar(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      topInset + 12,
                      24,
                      bottomInset,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight:
                            (constraints.maxHeight -
                                    topInset -
                                    12 -
                                    bottomInset)
                                .clamp(0.0, double.infinity),
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // Top bar: frosted language switch
                              Align(
                                alignment: Alignment.centerRight,
                                child: languageChip,
                              ),

                              // Hero Crest + Bilingual Value Proposition
                              Column(
                                children: [
                                  SizedBox(height: isCompact ? 10 : 20),
                                  _staggered(
                                    start: 0.0,
                                    end: 0.55,
                                    reduceMotion: reduceMotion,
                                    child: Container(
                                      padding: EdgeInsets.all(
                                        isCompact ? 14 : 20,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.94,
                                        ),
                                        borderRadius: BorderRadius.circular(32),
                                        border: Border.all(
                                          color: AppColors.teal.withValues(
                                            alpha: 0.14,
                                          ),
                                        ),
                                        boxShadow: AppColors.cardShadow,
                                      ),
                                      child: Image.asset(
                                        'assets/srolanhcity-logo.png',
                                        width: isCompact ? 116 : 168,
                                        height: isCompact ? 116 : 168,
                                        fit: BoxFit.contain,
                                        semanticLabel: tr.primary(
                                          'និមិត្តសញ្ញា ស្រឡាញ់ស៊ីធី',
                                          'SrolanhCity crest',
                                        ),
                                        errorBuilder: (_, _, _) =>
                                            const CircleAvatar(
                                              radius: 52,
                                              backgroundColor:
                                                  AppColors.tealSoft,
                                              child: Icon(
                                                Icons.location_city_rounded,
                                                size: 48,
                                                color: AppColors.teal,
                                              ),
                                            ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(height: isCompact ? 16 : 22),
                                  _staggered(
                                    start: 0.15,
                                    end: 0.70,
                                    reduceMotion: reduceMotion,
                                    child: Column(
                                      children: [
                                        Semantics(
                                          header: true,
                                          child: Text(
                                            tr.primary(
                                              'ថតរូប · រាយការណ៍ · តាមដានការជួសជុល',
                                              'Snap · Report · Track Repairs',
                                            ),
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              color: AppColors.ink,
                                              fontSize: 21,
                                              fontWeight: FontWeight.w800,
                                              height: 1.32,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          tr.primary(
                                            'AI ជួយកំណត់ប្រភេទបញ្ហា រាយការណ៍ទៅអាជ្ញាធរត្រឹមត្រូវ និងតាមដានការជួសជុលប្រកបដោយតម្លាភាព',
                                            'AI classifies road issues, routes directly to the right Phnom Penh authority, and tracks every repair with photo proof.',
                                          ),
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: AppColors.muted,
                                            fontSize: 13.8,
                                            height: 1.55,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  _staggered(
                                    start: 0.30,
                                    end: 0.85,
                                    reduceMotion: reduceMotion,
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      alignment: WrapAlignment.center,
                                      children: [
                                        _FeaturePill(
                                          icon: Icons.auto_awesome,
                                          label: tr.primary(
                                            'AI បែងចែកអាជ្ញាធរ',
                                            'AI Auto-Routing',
                                          ),
                                        ),
                                        _FeaturePill(
                                          icon: Icons.mic_none_rounded,
                                          label: tr.primary(
                                            'រាយការណ៍ជាសំឡេងខ្មែរ',
                                            'Khmer Voice Note',
                                          ),
                                        ),
                                        _FeaturePill(
                                          icon: Icons.shield_outlined,
                                          label: tr.primary(
                                            'ឯកជនភាពជាអាទិភាព',
                                            'Privacy-by-Design',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),

                              // Tactile CTA Dock
                              _staggered(
                                start: 0.45,
                                end: 1.0,
                                reduceMotion: reduceMotion,
                                child: Column(
                                  children: [
                                    SizedBox(height: isCompact ? 18 : 28),
                                    getStartedBtn,
                                    const SizedBox(height: 10),
                                    signInBtn,
                                    const SizedBox(height: 12),
                                    Text(
                                      tr.primary(
                                        'រៀបចំសម្រាប់ប្រជាពលរដ្ឋកម្ពុជា',
                                        'Built for Cambodian Citizens · SrolanhCity',
                                      ),
                                      style: const TextStyle(
                                        color: AppColors.muted,
                                        fontSize: 12,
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
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopFeatureHighlightCard extends StatelessWidget {
  const _DesktopFeatureHighlightCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.tealSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: AppColors.teal),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 12.2,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturePill extends StatelessWidget {
  const _FeaturePill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.teal.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: AppColors.teal),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.tealDark,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
