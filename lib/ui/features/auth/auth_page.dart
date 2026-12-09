import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/report_repository.dart';
import '../../core/assistant/assistant_bubble_suppressor.dart';
import '../../core/l10n.dart';
import '../../core/report_scope.dart';
import '../../core/theme.dart';
import '../../core/widgets/atmospheric_top_backdrop.dart';
import '../../core/widgets/bottom_padding.dart';
import '../shell/main_shell.dart';
import '../staff/staff_console_page.dart';

enum AuthAudience { citizen, authority }

enum CitizenAuthTab { signIn, signUp, phoneOtp }

class AuthPage extends StatefulWidget {
  const AuthPage({
    super.key,
    this.initialAudience = AuthAudience.citizen,
    this.initialCitizenTab = CitizenAuthTab.signIn,
    this.returnOnSuccess = false,
  });

  final AuthAudience initialAudience;
  final CitizenAuthTab initialCitizenTab;

  /// When `true` (e.g. launched from `ProfilePage` inside `MainShell`), pops
  /// back to the caller after authentication rather than replacing with a new
  /// `MainShell`.
  final bool returnOnSuccess;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  // Citizen Password Sign In / Sign Up controllers
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _registerNameController = TextEditingController();

  // Citizen SMS OTP controllers
  final _phoneController = TextEditingController();
  final _nameController = TextEditingController();
  final _otpController = TextEditingController();
  final _otpFocusNode = FocusNode();

  // Authority Staff controllers
  final _staffEmailController = TextEditingController();
  final _staffPasswordController = TextEditingController();
  final _staffTotpController = TextEditingController();
  final _staffTotpFocusNode = FocusNode();

  late AuthAudience _audience;
  late CitizenAuthTab _citizenTab;
  bool _prefilledFromGuest = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _obscureStaffPassword = true;
  bool _showStaffTotp = false;

  bool _otpRequested = false;
  bool _otpServiceUnconfigured = false;
  int _otpCooldownRemaining = 0;
  Timer? _otpCooldownTimer;

  bool _submitting = false;
  bool _googleSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _audience = widget.initialAudience;
    _citizenTab = widget.initialCitizenTab;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_prefilledFromGuest) {
      _prefilledFromGuest = true;
      final repo = ReportScope.read(context);
      final customName = repo.profile.realDisplayName(
        englishFirst: repo.settings.englishFirst,
      );
      if (customName != null && customName.isNotEmpty) {
        _registerNameController.text = customName;
        _nameController.text = customName;
      }
      if (repo.profile.phoneNumber.trim().isNotEmpty) {
        _phoneController.text = repo.profile.phoneNumber.trim();
      }
    }
  }

  @override
  void dispose() {
    _otpCooldownTimer?.cancel();
    _identifierController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _registerNameController.dispose();
    _phoneController.dispose();
    _nameController.dispose();
    _otpController.dispose();
    _otpFocusNode.dispose();
    _staffEmailController.dispose();
    _staffPasswordController.dispose();
    _staffTotpController.dispose();
    _staffTotpFocusNode.dispose();
    super.dispose();
  }

  void _startOtpCooldown([int seconds = 60]) {
    _otpCooldownTimer?.cancel();
    setState(() => _otpCooldownRemaining = seconds);
    _otpCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_otpCooldownRemaining <= 1) {
        timer.cancel();
        setState(() => _otpCooldownRemaining = 0);
      } else {
        setState(() => _otpCooldownRemaining -= 1);
      }
    });
  }

  void _switchAudience(AuthAudience next) {
    if (_submitting || _audience == next) return;
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _audience = next;
      _errorMessage = null;
    });
  }

  void _switchCitizenTab(CitizenAuthTab next) {
    if (_submitting || _citizenTab == next) return;
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _citizenTab = next;
      _errorMessage = null;
    });
  }

  Future<void> _handleCitizenSignIn(Bilingual tr) async {
    final repo = ReportScope.read(context);
    final identifier = _identifierController.text.trim();
    final password = _passwordController.text;
    if (identifier.isEmpty || password.isEmpty) {
      setState(() {
        _errorMessage = tr.primary(
          'សូមបញ្ចូលលេខទូរស័ព្ទ ឬអ៊ីមែល និងពាក្យសម្ងាត់។',
          'Please enter your phone number or email and password.',
        );
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final outcome = await repo.signInWithPassword(
      identifier: identifier,
      password: password,
    );
    if (!mounted) return;
    if (!outcome.success) {
      if (outcome.requiresTotp) {
        setState(() {
          _submitting = false;
          _audience = AuthAudience.authority;
          _staffEmailController.text = identifier;
          _staffPasswordController.text = password;
          _showStaffTotp = true;
          _errorMessage = outcome.errorFor(
            englishFirst: repo.settings.englishFirst,
          );
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _staffTotpFocusNode.requestFocus();
        });
        return;
      }
      setState(() {
        _submitting = false;
        _errorMessage = outcome.errorFor(
          englishFirst: repo.settings.englishFirst,
        );
      });
      return;
    }

    _completeAuthNavigation(openStaffConsole: outcome.role.isAuthority);
  }

  Future<void> _handleCitizenSignUp(Bilingual tr) async {
    final repo = ReportScope.read(context);
    final name = _registerNameController.text.trim();
    final identifier = _identifierController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmPasswordController.text;

    if (name.isEmpty) {
      setState(() {
        _errorMessage = tr.primary(
          'សូមបញ្ចូលឈ្មោះបង្ហាញរបស់អ្នក។',
          'Please enter your display name.',
        );
      });
      return;
    }
    if (identifier.isEmpty) {
      setState(() {
        _errorMessage = tr.primary(
          'សូមបញ្ចូលលេខទូរស័ព្ទ ឬអាសយដ្ឋានអ៊ីមែល។',
          'Please enter a phone number or email address.',
        );
      });
      return;
    }
    if (password.trim().length < 8) {
      setState(() {
        _errorMessage = tr.primary(
          'ពាក្យសម្ងាត់ត្រូវមានយ៉ាងតិច ៨ តួអក្សរ។',
          'Password must be at least 8 characters long.',
        );
      });
      return;
    }
    if (password != confirm) {
      setState(() {
        _errorMessage = tr.primary(
          'ពាក្យសម្ងាត់បញ្ជាក់មិនត្រូវគ្នាទេ។',
          'Passwords do not match.',
        );
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final outcome = await repo.signUpWithPassword(
      identifier: identifier,
      password: password,
      displayName: name,
    );
    if (!mounted) return;
    if (!outcome.success) {
      setState(() {
        _submitting = false;
        _errorMessage = outcome.errorFor(
          englishFirst: repo.settings.englishFirst,
        );
      });
      return;
    }

    _completeAuthNavigation();
  }

  Future<void> _handlePhoneOtpSubmit(Bilingual tr, {bool resend = false}) async {
    final repo = ReportScope.read(context);
    final phone = _phoneController.text.trim();
    if (phone.length < 6) {
      setState(() {
        _errorMessage = tr.primary(
          'សូមបញ្ចូលលេខទូរស័ព្ទយ៉ាងតិច ៦ ខ្ទង់',
          'Please enter a phone number with at least 6 digits.',
        );
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
      _otpServiceUnconfigured = false;
    });

    if (!_otpRequested || resend) {
      final outcome = await repo.requestOtpCode(phone);
      if (!mounted) return;
      if (!outcome.success) {
        setState(() {
          _submitting = false;
          _otpServiceUnconfigured = outcome.unconfigured;
          _errorMessage = outcome.errorFor(
            englishFirst: repo.settings.englishFirst,
          );
        });
        return;
      }
      setState(() {
        _otpRequested = true;
        _submitting = false;
      });
      _startOtpCooldown(60);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _otpFocusNode.requestFocus();
      });
      return;
    }

    final otp = _otpController.text.trim();
    if (otp.length < 4 || int.tryParse(otp) == null) {
      setState(() {
        _submitting = false;
        _errorMessage = tr.primary(
          'សូមបញ្ចូលលេខកូដ OTP ៤–៨ ខ្ទង់',
          'Please enter a 4–8 digit OTP code.',
        );
      });
      return;
    }

    final name = _nameController.text.trim();
    final outcome = await repo.signInWithPhone(
      phoneNumber: phone,
      otpCode: otp,
      displayName: name,
    );
    if (!mounted) return;
    if (!outcome.success) {
      setState(() {
        _submitting = false;
        _otpServiceUnconfigured = outcome.unconfigured;
        _errorMessage = outcome.errorFor(
          englishFirst: repo.settings.englishFirst,
        );
      });
      return;
    }
    _completeAuthNavigation();
  }

  Future<void> _handleGoogleSignIn() async {
    final repo = ReportScope.read(context);
    setState(() {
      _submitting = true;
      _googleSubmitting = true;
      _errorMessage = null;
    });

    final outcome = await repo.signInWithGoogle();
    if (!mounted) return;
    if (!outcome.success) {
      setState(() {
        _submitting = false;
        _googleSubmitting = false;
        _errorMessage = outcome.cancelled
            ? null
            : outcome.errorFor(englishFirst: repo.settings.englishFirst);
      });
      return;
    }
    _completeAuthNavigation();
  }

  Future<void> _handleAuthoritySubmit(Bilingual tr) async {
    final repo = ReportScope.read(context);
    final email = _staffEmailController.text.trim();
    final password = _staffPasswordController.text;
    final totp = _staffTotpController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      setState(() {
        _errorMessage = tr.primary(
          'សូមបញ្ចូលអ៊ីមែលផ្លូវការ និងពាក្យសម្ងាត់មន្ត្រី។',
          'Please enter your official email and password.',
        );
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final outcome = await repo.signInAsAuthority(
      email: email,
      password: password,
      totpCode: totp.isEmpty ? null : totp,
    );
    if (!mounted) return;
    if (!outcome.success) {
      final revealTotp = outcome.requiresTotp || _showStaffTotp;
      setState(() {
        _submitting = false;
        _showStaffTotp = revealTotp;
        _errorMessage = outcome.errorFor(
          englishFirst: repo.settings.englishFirst,
        );
      });
      if (outcome.requiresTotp) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _staffTotpFocusNode.requestFocus();
        });
      }
      return;
    }

    _completeAuthNavigation(openStaffConsole: true);
  }

  Future<void> _handleGuestSignIn() async {
    final repo = ReportScope.read(context);
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    await repo.signInAsGuest();
    if (!mounted) return;
    _completeAuthNavigation();
  }

  void _completeAuthNavigation({bool openStaffConsole = false}) {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.mediumImpact();
    if (widget.returnOnSuccess) {
      if (openStaffConsole) {
        Navigator.pushReplacement<void, void>(
          context,
          MaterialPageRoute<void>(builder: (_) => const StaffConsolePage()),
        );
      } else {
        Navigator.pop<bool>(context, true);
      }
      return;
    }

    Navigator.pushAndRemoveUntil<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => const MainShell()),
      (_) => false,
    );
    if (openStaffConsole) {
      Navigator.push<void>(
        context,
        MaterialPageRoute<void>(builder: (_) => const StaffConsolePage()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final tr = Bilingual(repo.settings.englishFirst);
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomInset = BottomPadding.of(context, minimum: 28);
    final canPop = Navigator.canPop(context);

    return AssistantBubbleSuppressor(
      child: GestureDetector(
        excludeFromSemantics: true,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: Scaffold(
          backgroundColor: AppColors.paper,
          body: Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(
                child: AtmosphericTopBackdrop(showSaffronBloom: false),
              ),
              Scrollbar(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isDesktop =
                        constraints.maxWidth >= kDesktopWebBreakpoint;
                    final topBar = Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (canPop)
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.inputBorder),
                              boxShadow: AppColors.cardShadow,
                            ),
                            child: IconButton(
                              tooltip: tr.primary('ត្រឡប់', 'Back'),
                              icon: const Icon(
                                Icons.arrow_back,
                                color: AppColors.ink,
                              ),
                              onPressed: () {
                                if (_googleSubmitting) {
                                  repo.cancelPendingGoogleSignIn();
                                }
                                Navigator.pop(context);
                              },
                            ),
                          )
                        else
                          const SizedBox(width: 48, height: 48),
                        ActionChip(
                          tooltip: tr.primary('ប្តូរភាសា', 'Switch language'),
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: AppColors.inputBorder),
                          materialTapTargetSize: MaterialTapTargetSize.padded,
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
                                englishFirst: !repo.settings.englishFirst,
                              ),
                            );
                          },
                        ),
                      ],
                    );

                    final audienceSwitcher = _AccessiblePillToggle<AuthAudience>(
                      selected: _audience,
                      onSelected: _switchAudience,
                      items: [
                        _PillToggleItem(
                          key: const Key('auth-audience-citizen'),
                          value: AuthAudience.citizen,
                          icon: Icons.person_outline_rounded,
                          label: tr.primary('ពលរដ្ឋ', 'Citizen'),
                        ),
                        _PillToggleItem(
                          key: const Key('auth-audience-authority'),
                          value: AuthAudience.authority,
                          icon: Icons.shield_outlined,
                          label: tr.primary(
                            'មន្ត្រីអាជ្ញាធរ',
                            'Authority Staff',
                          ),
                        ),
                      ],
                    );

                    final surfaceCard = Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppColors.border),
                        boxShadow: AppColors.cardShadow,
                      ),
                      child: _audience == AuthAudience.citizen
                          ? _buildCitizenContent(repo, tr)
                          : _buildAuthorityContent(tr),
                    );

                    if (isDesktop) {
                      return SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(
                          32,
                          topInset + 16,
                          32,
                          bottomInset,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight:
                                (constraints.maxHeight -
                                        topInset -
                                        16 -
                                        bottomInset)
                                    .clamp(0.0, double.infinity),
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              key: const Key('auth-desktop-split'),
                              constraints: const BoxConstraints(maxWidth: 1040),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  topBar,
                                  const SizedBox(height: 18),
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        flex: 5,
                                        child: Container(
                                          padding: const EdgeInsets.all(30),
                                          decoration: BoxDecoration(
                                            gradient: AppColors.heroGradient,
                                            borderRadius:
                                                BorderRadius.circular(28),
                                            boxShadow: AppColors.fabShadow,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.all(
                                                  10,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.white,
                                                  borderRadius:
                                                      BorderRadius.circular(18),
                                                ),
                                                child: Image.asset(
                                                  'assets/srolanhcity-logo.png',
                                                  width: 48,
                                                  height: 48,
                                                  fit: BoxFit.contain,
                                                  errorBuilder: (_, _, _) =>
                                                      Icon(
                                                        _audience ==
                                                                AuthAudience
                                                                    .authority
                                                            ? Icons
                                                                  .admin_panel_settings_outlined
                                                            : Icons
                                                                  .verified_user_rounded,
                                                        size: 30,
                                                        color: AppColors.teal,
                                                      ),
                                                ),
                                              ),
                                              const SizedBox(height: 20),
                                              Semantics(
                                                header: true,
                                                child: Text(
                                                  _audience ==
                                                          AuthAudience.authority
                                                      ? tr.primary(
                                                          'ចូលផ្ទាំងមន្ត្រីអាជ្ញាធរ',
                                                          'Authority Staff Portal',
                                                        )
                                                      : tr.primary(
                                                          'គណនី SrolanhCity',
                                                          'SrolanhCity Account',
                                                        ),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 26,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 8),
                                              Text(
                                                _audience ==
                                                        AuthAudience.authority
                                                    ? tr.primary(
                                                        'សម្រាប់មន្ត្រីស្ថាប័ន និងក្រសួងដើម្បីពិនិត្យ និងចាត់ក្រុមជួសជុល',
                                                        'Official sign-in for agency officers & ministry admins to dispatch and verify repairs.',
                                                      )
                                                    : tr.primary(
                                                        'រក្សាទុករបាយការណ៍ និងតាមដានការជួសជុលនៅគ្រប់ឧបករណ៍របស់អ្នក',
                                                        'Back up your civic reports and track repair progress across your devices.',
                                                      ),
                                                style: TextStyle(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.88),
                                                  fontSize: 14,
                                                  height: 1.55,
                                                ),
                                              ),
                                              const SizedBox(height: 24),
                                              _DesktopAuthAssuranceRow(
                                                icon: Icons
                                                    .photo_filter_outlined,
                                                text: tr.primary(
                                                  'លុបទិន្នន័យ EXIF រូបថតដោយស្វ័យប្រវត្តិ',
                                                  'Automatic camera EXIF stripping on upload',
                                                ),
                                              ),
                                              const SizedBox(height: 12),
                                              _DesktopAuthAssuranceRow(
                                                icon: Icons.public_off_outlined,
                                                text: tr.primary(
                                                  'ផែនទីសាធារណៈមិនបង្ហាញលេខទូរស័ព្ទ ឬអត្តសញ្ញាណឡើយ',
                                                  'Public map pins never expose personal contact details',
                                                ),
                                              ),
                                              const SizedBox(height: 12),
                                              _DesktopAuthAssuranceRow(
                                                icon: Icons.devices_rounded,
                                                text: tr.primary(
                                                  'ធ្វើសមកាលកម្មទិន្នន័យរវាងគេហទំព័រ និងទូរស័ព្ទ',
                                                  'Synced seamlessly across Web & Android',
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 28),
                                      Expanded(
                                        flex: 6,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            audienceSwitcher,
                                            const SizedBox(height: 16),
                                            surfaceCard,
                                            if (_audience ==
                                                AuthAudience.citizen) ...[
                                              const SizedBox(height: 16),
                                              _buildSocialAndGuestSection(
                                                repo,
                                                tr,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }

                    return SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        20,
                        topInset + 10,
                        20,
                        bottomInset,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              topBar,
                              const SizedBox(height: 14),

                              // Branded Header
                              Center(
                                child: Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: AppColors.border),
                                    boxShadow: AppColors.cardShadow,
                                  ),
                                  child: Icon(
                                    _audience == AuthAudience.authority
                                        ? Icons.admin_panel_settings_outlined
                                        : Icons.verified_user_rounded,
                                    size: 32,
                                    color: AppColors.teal,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Semantics(
                                header: true,
                                child: Text(
                                  _audience == AuthAudience.authority
                                      ? tr.primary(
                                          'ចូលផ្ទាំងមន្ត្រីអាជ្ញាធរ',
                                          'Authority Staff Portal',
                                        )
                                      : tr.primary(
                                          'គណនី SrolanhCity',
                                          'SrolanhCity Account',
                                        ),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.ink,
                                      ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _audience == AuthAudience.authority
                                    ? tr.primary(
                                        'សម្រាប់មន្ត្រីស្ថាប័ន និងក្រសួងដើម្បីពិនិត្យ និងចាត់ក្រុមជួសជុល',
                                        'Official sign-in for agency officers & ministry admins to dispatch and verify repairs.',
                                      )
                                    : tr.primary(
                                        'រក្សាទុករបាយការណ៍ និងតាមដានការជួសជុលនៅគ្រប់ឧបករណ៍របស់អ្នក',
                                        'Back up your civic reports and track repair progress across your devices.',
                                      ),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 13.5,
                                  height: 1.42,
                                ),
                              ),
                              const SizedBox(height: 18),

                              // Audience Switcher: Citizen vs Authority Staff
                              audienceSwitcher,
                              const SizedBox(height: 16),

                              // Main Authentication Surface Card
                              surfaceCard,

                              if (_audience == AuthAudience.citizen) ...[
                                const SizedBox(height: 16),
                                _buildSocialAndGuestSection(repo, tr),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCitizenContent(ReportRepository repo, Bilingual tr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AccessiblePillToggle<CitizenAuthTab>(
          selected: _citizenTab,
          onSelected: _switchCitizenTab,
          items: [
            _PillToggleItem(
              key: const Key('auth-tab-signin'),
              value: CitizenAuthTab.signIn,
              label: tr.primary('ចូលគណនី', 'Sign In'),
            ),
            _PillToggleItem(
              key: const Key('auth-tab-signup'),
              value: CitizenAuthTab.signUp,
              label: tr.primary('បង្កើតគណនី', 'Sign Up'),
            ),
            _PillToggleItem(
              key: const Key('auth-tab-otp'),
              value: CitizenAuthTab.phoneOtp,
              label: tr.primary('កូដ OTP', 'SMS OTP'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        switch (_citizenTab) {
          CitizenAuthTab.signIn => _buildCitizenPasswordSignIn(tr),
          CitizenAuthTab.signUp => _buildCitizenPasswordSignUp(repo, tr),
          CitizenAuthTab.phoneOtp => _buildCitizenPhoneOtp(tr),
        },
      ],
    );
  }

  Widget _buildCitizenPasswordSignIn(Bilingual tr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('auth-identifier-field'),
          controller: _identifierController,
          enabled: !_submitting,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          autofillHints: const [
            AutofillHints.username,
            AutofillHints.email,
            AutofillHints.telephoneNumber,
          ],
          decoration: InputDecoration(
            labelText: tr.primary(
              'លេខទូរស័ព្ទ ឬ អ៊ីមែល',
              'Phone number or Email',
            ),
            hintText: '012 345 678 / sokha@email.com',
            prefixIcon: const Icon(Icons.alternate_email_rounded),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('auth-password-field'),
          controller: _passwordController,
          enabled: !_submitting,
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => unawaited(_handleCitizenSignIn(tr)),
          decoration: InputDecoration(
            labelText: tr.primary('ពាក្យសម្ងាត់', 'Password'),
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              key: const Key('auth-toggle-password-visibility'),
              tooltip: _obscurePassword
                  ? tr.primary('បង្ហាញពាក្យសម្ងាត់', 'Show password')
                  : tr.primary('លាក់ពាក្យសម្ងាត់', 'Hide password'),
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
            ),
          ),
        ),
        ..._buildErrorBanner(tr),
        const SizedBox(height: 18),
        _PrimarySubmitButton(
          buttonKey: const Key('auth-submit-btn'),
          submitting: _submitting && !_googleSubmitting,
          label: tr.primary('ចូលគណនី', 'Sign In'),
          onPressed: _submitting
              ? null
              : () => unawaited(_handleCitizenSignIn(tr)),
        ),
      ],
    );
  }

  Widget _buildCitizenPasswordSignUp(ReportRepository repo, Bilingual tr) {
    final hasGuestWork = !repo.isSignedIn &&
        (repo.myReports.isNotEmpty || repo.draftCount > 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasGuestWork) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.tealSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_done_outlined,
                  size: 18,
                  color: AppColors.tealDark,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr.primary(
                      'របាយការណ៍ និងសេចក្តីព្រាងបច្ចុប្បន្នរបស់អ្នកនឹងត្រូវភ្ជាប់ទៅគណនីថ្មីនេះ។',
                      'Your existing reports and drafts on this device will stay linked to your new account.',
                    ),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.tealDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        TextField(
          key: const Key('auth-register-name-field'),
          controller: _registerNameController,
          enabled: !_submitting,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.name],
          decoration: InputDecoration(
            labelText: tr.primary('ឈ្មោះបង្ហាញ', 'Full display name'),
            hintText: tr.primary('សុខា ដារ៉ា', 'Sokha Dara'),
            prefixIcon: const Icon(Icons.person_outline_rounded),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('auth-identifier-field'),
          controller: _identifierController,
          enabled: !_submitting,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          autofillHints: const [
            AutofillHints.email,
            AutofillHints.telephoneNumber,
          ],
          decoration: InputDecoration(
            labelText: tr.primary(
              'លេខទូរស័ព្ទ ឬ អ៊ីមែល',
              'Phone number or Email',
            ),
            hintText: '012 345 678 / sokha@email.com',
            prefixIcon: const Icon(Icons.alternate_email_rounded),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('auth-password-field'),
          controller: _passwordController,
          enabled: !_submitting,
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.newPassword],
          decoration: InputDecoration(
            labelText: tr.primary(
              'ពាក្យសម្ងាត់ (យ៉ាងតិច ៨ តួអក្សរ)',
              'Password (min 8 characters)',
            ),
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              key: const Key('auth-toggle-password-visibility'),
              tooltip: _obscurePassword
                  ? tr.primary('បង្ហាញពាក្យសម្ងាត់', 'Show password')
                  : tr.primary('លាក់ពាក្យសម្ងាត់', 'Hide password'),
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('auth-confirm-password-field'),
          controller: _confirmPasswordController,
          enabled: !_submitting,
          obscureText: _obscureConfirmPassword,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.newPassword],
          onSubmitted: (_) => unawaited(_handleCitizenSignUp(tr)),
          decoration: InputDecoration(
            labelText: tr.primary('បញ្ជាក់ពាក្យសម្ងាត់', 'Confirm password'),
            prefixIcon: const Icon(Icons.verified_user_outlined),
            suffixIcon: IconButton(
              tooltip: _obscureConfirmPassword
                  ? tr.primary('បង្ហាញពាក្យសម្ងាត់', 'Show password')
                  : tr.primary('លាក់ពាក្យសម្ងាត់', 'Hide password'),
              icon: Icon(
                _obscureConfirmPassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () => setState(
                () => _obscureConfirmPassword = !_obscureConfirmPassword,
              ),
            ),
          ),
        ),
        ..._buildErrorBanner(tr),
        const SizedBox(height: 18),
        _PrimarySubmitButton(
          buttonKey: const Key('auth-submit-btn'),
          submitting: _submitting && !_googleSubmitting,
          label: tr.primary('បង្កើតគណនី', 'Create Account'),
          onPressed: _submitting
              ? null
              : () => unawaited(_handleCitizenSignUp(tr)),
        ),
      ],
    );
  }

  Widget _buildCitizenPhoneOtp(Bilingual tr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('auth-phone-field'),
          controller: _phoneController,
          enabled: !_submitting && !_otpRequested,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.telephoneNumber],
          decoration: InputDecoration(
            labelText: tr.primary('លេខទូរស័ព្ទ', 'Phone number'),
            hintText: '012 345 678',
            prefixIcon: const Icon(Icons.phone_outlined),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('auth-name-field'),
          controller: _nameController,
          enabled: !_submitting,
          textInputAction: _otpRequested
              ? TextInputAction.next
              : TextInputAction.done,
          autofillHints: const [AutofillHints.name],
          onSubmitted: _otpRequested
              ? null
              : (_) => unawaited(_handlePhoneOtpSubmit(tr)),
          decoration: InputDecoration(
            labelText: tr.primary(
              'ឈ្មោះបង្ហាញ (ជម្រើស)',
              'Display name (optional)',
            ),
            hintText: tr.primary('សុខា', 'Sokha'),
            prefixIcon: const Icon(Icons.person_outline_rounded),
          ),
        ),
        if (_otpRequested) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('auth-otp-field'),
            controller: _otpController,
            focusNode: _otpFocusNode,
            enabled: !_submitting,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.oneTimeCode],
            maxLength: 8,
            onSubmitted: (_) => unawaited(_handlePhoneOtpSubmit(tr)),
            decoration: InputDecoration(
              labelText: tr.primary('លេខកូដ OTP', 'OTP code'),
              hintText: '123456',
              prefixIcon: const Icon(Icons.sms_outlined),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton.icon(
                key: const Key('auth-otp-change-phone-btn'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: AppColors.tealDark,
                ),
                onPressed: _submitting
                    ? null
                    : () {
                        _otpCooldownTimer?.cancel();
                        setState(() {
                          _otpRequested = false;
                          _otpCooldownRemaining = 0;
                          _otpController.clear();
                          _errorMessage = null;
                        });
                      },
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: Text(
                  tr.primary('ប្តូរលេខទូរស័ព្ទ', 'Change number'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton.icon(
                key: const Key('auth-otp-resend-btn'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: AppColors.tealDark,
                ),
                onPressed: (_submitting || _otpCooldownRemaining > 0)
                    ? null
                    : () => unawaited(_handlePhoneOtpSubmit(tr, resend: true)),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(
                  _otpCooldownRemaining > 0
                      ? tr.primary(
                          'ផ្ញើម្តងទៀត (${_otpCooldownRemaining}s)',
                          'Resend (${_otpCooldownRemaining}s)',
                        )
                      : tr.primary('ផ្ញើកូដម្តងទៀត', 'Resend OTP'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
        ..._buildErrorBanner(tr),
        if (_otpServiceUnconfigured) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('auth-otp-fallback-password-btn'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: AppColors.tealDark,
              ),
              onPressed: () {
                if (_identifierController.text.trim().isEmpty) {
                  _identifierController.text = _phoneController.text.trim();
                }
                _switchCitizenTab(CitizenAuthTab.signUp);
              },
              icon: const Icon(Icons.key_rounded, size: 17),
              label: Text(
                tr.primary(
                  'ប្រើពាក្យសម្ងាត់ជំនួស SMS OTP',
                  'Use Password instead of SMS OTP',
                ),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _PrimarySubmitButton(
          buttonKey: const Key('auth-submit-btn'),
          submitting: _submitting && !_googleSubmitting,
          label: _otpRequested
              ? tr.primary('បញ្ជាក់ និងចូល', 'Verify & Sign in')
              : tr.primary('ផ្ញើលេខកូដ OTP', 'Send OTP'),
          onPressed: _submitting
              ? null
              : () => unawaited(_handlePhoneOtpSubmit(tr)),
        ),
      ],
    );
  }

  Widget _buildAuthorityContent(Bilingual tr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('auth-staff-email-field'),
          controller: _staffEmailController,
          enabled: !_submitting,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          autofillHints: const [AutofillHints.email, AutofillHints.username],
          decoration: InputDecoration(
            labelText: tr.primary('អ៊ីមែលផ្លូវការ', 'Official Email'),
            hintText: 'officer@mpwt.gov.kh',
            prefixIcon: const Icon(Icons.account_balance_outlined),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('auth-staff-password-field'),
          controller: _staffPasswordController,
          enabled: !_submitting,
          obscureText: _obscureStaffPassword,
          textInputAction: _showStaffTotp
              ? TextInputAction.next
              : TextInputAction.done,
          autofillHints: const [AutofillHints.password],
          onSubmitted: _showStaffTotp
              ? null
              : (_) => unawaited(_handleAuthoritySubmit(tr)),
          decoration: InputDecoration(
            labelText: tr.primary('ពាក្យសម្ងាត់មន្ត្រី', 'Password'),
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              tooltip: _obscureStaffPassword
                  ? tr.primary('បង្ហាញពាក្យសម្ងាត់', 'Show password')
                  : tr.primary('លាក់ពាក្យសម្ងាត់', 'Hide password'),
              icon: Icon(
                _obscureStaffPassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () => setState(
                () => _obscureStaffPassword = !_obscureStaffPassword,
              ),
            ),
          ),
        ),
        if (_showStaffTotp) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('auth-staff-totp-field'),
            controller: _staffTotpController,
            focusNode: _staffTotpFocusNode,
            enabled: !_submitting,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.oneTimeCode],
            maxLength: 6,
            onSubmitted: (_) => unawaited(_handleAuthoritySubmit(tr)),
            decoration: InputDecoration(
              labelText: tr.primary(
                'លេខកូដ 2FA (TOTP ៦ ខ្ទង់)',
                '6-digit 2FA (TOTP) code',
              ),
              hintText: '123456',
              prefixIcon: const Icon(Icons.phonelink_lock_outlined),
            ),
          ),
        ] else ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('auth-staff-toggle-totp-btn'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: AppColors.tealDark,
              ),
              onPressed: _submitting
                  ? null
                  : () {
                      setState(() => _showStaffTotp = true);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _staffTotpFocusNode.requestFocus();
                      });
                    },
              icon: const Icon(Icons.security_rounded, size: 16),
              label: Text(
                tr.primary(
                  'មានលេខកូដផ្ទៀងផ្ទាត់ 2FA (TOTP)?',
                  'Have a 2FA (TOTP) code?',
                ),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
        ..._buildErrorBanner(tr),
        const SizedBox(height: 16),
        _PrimarySubmitButton(
          buttonKey: const Key('auth-submit-btn'),
          submitting: _submitting,
          label: tr.primary('ចូលផ្ទាំងមន្ត្រី', 'Sign in to Staff Console'),
          onPressed: _submitting
              ? null
              : () => unawaited(_handleAuthoritySubmit(tr)),
        ),
      ],
    );
  }

  Widget _buildSocialAndGuestSection(ReportRepository repo, Bilingual tr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Divider(color: AppColors.border)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                tr.primary('ឬបន្តតាមរយៈ', 'or continue with'),
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Expanded(child: Divider(color: AppColors.border)),
          ],
        ),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: double.infinity,
            minHeight: 50,
          ),
          child: OutlinedButton.icon(
            key: const Key('auth-google-btn'),
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: AppColors.ink,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              side: const BorderSide(color: AppColors.inputBorder),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: _submitting ? null : () => unawaited(_handleGoogleSignIn()),
            icon: _googleSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: AppColors.teal,
                    ),
                  )
                : const _GoogleMonogramBadge(),
            label: Text(
              _googleSubmitting
                  ? tr.primary(
                      'កំពុងភ្ជាប់ជាមួយ Google...',
                      'Connecting with Google...',
                    )
                  : tr.primary('បន្តជាមួយ Google', 'Continue with Google'),
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        if (_googleSubmitting) ...[
          const SizedBox(height: 6),
          Center(
            child: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: AppColors.danger,
              ),
              onPressed: () {
                repo.cancelPendingGoogleSignIn();
                setState(() {
                  _submitting = false;
                  _googleSubmitting = false;
                });
              },
              child: Text(
                tr.primary('បោះបង់', 'Cancel'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
        if (!widget.returnOnSuccess) ...[
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: double.infinity,
              minHeight: 50,
            ),
            child: OutlinedButton.icon(
              key: const Key('auth-guest-btn'),
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppColors.tealDark,
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 16,
                ),
                side: const BorderSide(color: AppColors.teal),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: _submitting
                  ? null
                  : () => unawaited(_handleGuestSignIn()),
              icon: const Icon(Icons.person_outline_rounded),
              label: Text(
                tr.primary('បន្តជាភ្ញៀវ', 'Continue as Guest'),
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildErrorBanner(Bilingual tr) {
    final msg = _errorMessage;
    if (msg == null || msg.isEmpty) return const [];
    return [
      const SizedBox(height: 12),
      Semantics(
        container: true,
        liveRegion: true,
        child: Container(
          key: const Key('auth-error-banner'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.dangerSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ExcludeSemantics(
                child: Icon(
                  Icons.error_outline_rounded,
                  size: 18,
                  color: AppColors.danger,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  msg,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontSize: 12.8,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }
}

class _PrimarySubmitButton extends StatelessWidget {
  const _PrimarySubmitButton({
    required this.buttonKey,
    required this.submitting,
    required this.label,
    required this.onPressed,
  });

  final Key buttonKey;
  final bool submitting;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: double.infinity,
        minHeight: 52,
      ),
      child: FilledButton(
        key: buttonKey,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.teal,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        onPressed: onPressed,
        child: submitting
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: Colors.white,
                ),
              )
            : Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
      ),
    );
  }
}

class _PillToggleItem<T> {
  const _PillToggleItem({
    this.key,
    required this.value,
    required this.label,
    this.icon,
  });

  final Key? key;
  final T value;
  final String label;
  final IconData? icon;
}

class _AccessiblePillToggle<T> extends StatelessWidget {
  const _AccessiblePillToggle({
    required this.selected,
    required this.items,
    required this.onSelected,
  });

  final T selected;
  final List<_PillToggleItem<T>> items;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.mutedSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: _PillSegmentButton<T>(
                item: item,
                isSelected: item.value == selected,
                onTap: () => onSelected(item.value),
              ),
            ),
        ],
      ),
    );
  }
}

class _PillSegmentButton<T> extends StatelessWidget {
  const _PillSegmentButton({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  final _PillToggleItem<T> item;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      excludeSemantics: true,
      label: item.label,
      child: Material(
        color: isSelected ? AppColors.teal : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: item.key,
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (item.icon != null) ...[
                    Icon(
                      item.icon,
                      size: 16,
                      color: isSelected ? Colors.white : AppColors.ink,
                    ),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.8,
                        fontWeight: FontWeight.w800,
                        color: isSelected ? Colors.white : AppColors.ink,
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

class _DesktopAuthAssuranceRow extends StatelessWidget {
  const _DesktopAuthAssuranceRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 16, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              text,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.94),
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GoogleMonogramBadge extends StatelessWidget {
  const _GoogleMonogramBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.mutedSurface,
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        'G',
        style: AppFonts.displayStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: AppColors.tealDark,
        ),
      ),
    );
  }
}
