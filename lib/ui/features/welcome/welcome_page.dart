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

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key, this.forceAnimateBackdropForTest = false});

  /// Passes through to [WelcomeKhmerBackdrop.forceAnimateForTest] for motion tests.
  final bool forceAnimateBackdropForTest;

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final tr = Bilingual(repo.settings.englishFirst);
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
                forceAnimateForTest: forceAnimateBackdropForTest,
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxHeight < 680;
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
                              // Top bar: Civic brand pill + frosted language switch
                              SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.84,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        border: Border.all(
                                          color: AppColors.border,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.location_city_rounded,
                                            size: 14,
                                            color: AppColors.teal,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            tr.primary(
                                              'ស្រឡាញ់ស៊ីធី',
                                              'SrolanhCity',
                                            ),
                                            style: const TextStyle(
                                              color: AppColors.tealDark,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    ActionChip(
                                      tooltip: tr.primary(
                                        'ប្តូរភាសា',
                                        'Switch language',
                                      ),
                                      backgroundColor: Colors.white.withValues(
                                        alpha: 0.9,
                                      ),
                                      side: const BorderSide(
                                        color: AppColors.border,
                                      ),
                                      avatar: const Icon(
                                        Icons.language,
                                        size: 16,
                                        color: AppColors.teal,
                                      ),
                                      label: Text(
                                        repo.settings.englishFirst
                                            ? 'EN · ខ្មែរ'
                                            : 'ខ្មែរ · EN',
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
                                            englishFirst:
                                                !repo.settings.englishFirst,
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),

                              // Hero Crest + Bilingual Value Proposition
                              Column(
                                children: [
                                  SizedBox(height: isCompact ? 10 : 20),
                                  Container(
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
                                            backgroundColor: AppColors.tealSoft,
                                            child: Icon(
                                              Icons.location_city_rounded,
                                              size: 48,
                                              color: AppColors.teal,
                                            ),
                                          ),
                                    ),
                                  ),
                                  SizedBox(height: isCompact ? 16 : 22),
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
                                  const SizedBox(height: 20),
                                  Wrap(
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
                                ],
                              ),

                              // Tactile CTA Dock
                              Column(
                                children: [
                                  SizedBox(height: isCompact ? 18 : 28),
                                  PressableScale(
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
                                          minimumSize: const Size(
                                            double.infinity,
                                            54,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 12,
                                            horizontal: 16,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              18,
                                            ),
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
                                          tr.primary(
                                            'ចាប់ផ្តើម',
                                            'Get started',
                                          ),
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  PressableScale(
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
                                          backgroundColor: Colors.white
                                              .withValues(alpha: 0.88),
                                          foregroundColor: AppColors.tealDark,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 12,
                                            horizontal: 16,
                                          ),
                                          side: const BorderSide(
                                            color: AppColors.teal,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              18,
                                            ),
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
                                  ),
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
