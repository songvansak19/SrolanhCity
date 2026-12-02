import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/services/photo_picker_service.dart';
import '../../../domain/models/cambodia_locations.dart';
import '../../../domain/models/report_models.dart';
import '../../core/assistant/assistant_bubble_suppressor.dart';
import '../../core/l10n.dart';
import '../../core/report_scope.dart';
import '../../core/theme.dart';
import '../../core/widgets/atmospheric_top_backdrop.dart';
import '../../core/widgets/bilingual_text.dart';
import '../../core/widgets/bottom_padding.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/user_avatar.dart';

/// Optional test/override callback for picking an avatar photo.
typedef AvatarPhotoPickerCallback = Future<PersistedPhotoResult?> Function(
  ImageSource source,
);

/// Allows citizens to edit their local profile information (name, phone,
/// home Sangkat/Khan, and avatar photo).
class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key, this.onPickAvatarPhoto});

  final AvatarPhotoPickerCallback? onPickAvatarPhoto;

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _khmerNameController;
  late final TextEditingController _englishNameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _khmerAreaController;
  late final TextEditingController _englishAreaController;

  ProvinceOption? _selectedProvince;
  String? _avatarPhotoPath;
  bool _isUpdatingAvatar = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _khmerNameController = TextEditingController();
    _englishNameController = TextEditingController();
    _phoneController = TextEditingController();
    _khmerAreaController = TextEditingController();
    _englishAreaController = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final profile = ReportScope.read(context).profile;
      _khmerNameController.text = profile.khmerName;
      _englishNameController.text = profile.englishName;
      _phoneController.text = profile.phoneNumber;
      _khmerAreaController.text = profile.khmerHomeArea;
      _englishAreaController.text = profile.englishHomeArea;
      _selectedProvince = profile.hasHomeArea
          ? CambodiaLocationCatalog.matchFromProfileArea(
              khmerArea: profile.khmerHomeArea,
              englishArea: profile.englishHomeArea,
              provinceCode: profile.homeProvinceCode,
            ).province
          : null;
      _avatarPhotoPath = profile.avatarPhotoPath;
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _khmerNameController.dispose();
    _englishNameController.dispose();
    _phoneController.dispose();
    _khmerAreaController.dispose();
    _englishAreaController.dispose();
    super.dispose();
  }

  UserProfile _buildDraftProfile() => UserProfile(
    khmerName: _khmerNameController.text.trim().isEmpty
        ? 'ភ្ញៀវ'
        : _khmerNameController.text.trim(),
    englishName: _englishNameController.text.trim().isEmpty
        ? 'Guest'
        : _englishNameController.text.trim(),
    phoneNumber: _phoneController.text.trim(),
    khmerHomeArea: _khmerAreaController.text.trim(),
    englishHomeArea: _englishAreaController.text.trim(),
    homeProvinceCode: _selectedProvince?.code,
    avatarPhotoPath: _avatarPhotoPath,
  );

  Future<void> _openProvincePicker(Bilingual tr) async {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    var query = '';
    final picked = await showModalBottomSheet<ProvinceOption>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.paper,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final needle = query.trim().toLowerCase();
          final matches = CambodiaLocationCatalog.provinces
              .where((p) {
                if (needle.isEmpty) return true;
                return p.english.toLowerCase().contains(needle) ||
                    p.khmer.toLowerCase().contains(needle) ||
                    p.aliases.any((a) => a.toLowerCase().contains(needle));
              })
              .toList(growable: false);
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.78,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BilingualText(
                      bilingual: tr,
                      khmer: 'ជ្រើសរើសរាជធានី / ខេត្ត (២៥)',
                      english: 'Choose Capital / Province (25)',
                      fontSize: 17,
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: tr.primary(
                          'ស្វែងរកខេត្ត (ឧ. សៀមរាប, កំពត)...',
                          'Search province (e.g., Siem Reap, Kampot)...',
                        ),
                        prefixIcon: const Icon(Icons.search, size: 20),
                        isDense: true,
                      ),
                      onChanged: (v) => setSheetState(() => query = v),
                    ),
                    const SizedBox(height: 10),
                    Flexible(
                      child: Scrollbar(
                        child: ListView.separated(
                          shrinkWrap: true,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: matches.length,
                          separatorBuilder: (_, _) =>
                              const Divider(height: 1, color: AppColors.border),
                          itemBuilder: (_, index) {
                            final province = matches[index];
                            final selected =
                                province.code == _selectedProvince?.code;
                            return ListTile(
                              key: Key('edit-province-option-${province.code}'),
                              dense: true,
                              selected: selected,
                              leading: Icon(
                                province.isCapital
                                    ? Icons.location_city_rounded
                                    : Icons.map_outlined,
                                color: selected
                                    ? AppColors.teal
                                    : AppColors.muted,
                                size: 20,
                              ),
                              title: Text(
                                tr.primary(province.khmer, province.english),
                                style: TextStyle(
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: selected
                                      ? AppColors.tealDark
                                      : AppColors.ink,
                                ),
                              ),
                              subtitle: Text(
                                tr.secondary(province.khmer, province.english),
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              trailing: selected
                                  ? const Icon(
                                      Icons.check_circle_rounded,
                                      color: AppColors.teal,
                                      size: 19,
                                    )
                                  : null,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                Navigator.pop(sheetCtx, province);
                              },
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (picked == null || !mounted) return;
    HapticFeedback.selectionClick();
    final presets = CambodiaLocationCatalog.presetsForProvince(picked);
    setState(() {
      _selectedProvince = picked;
      if (presets.isNotEmpty) {
        _khmerAreaController.text = presets.first.$1;
        _englishAreaController.text = presets.first.$2;
      } else {
        _khmerAreaController.text = picked.khmer;
        _englishAreaController.text = picked.english;
      }
    });
  }

  Future<void> _pickAvatar(ImageSource source, Bilingual tr) async {
    if (_isUpdatingAvatar) return;
    // IMPORTANT for Mobile Web (Android Brave/Chrome & iOS Safari):
    // Start picking BEFORE calling setState or Navigator.pop so the hidden
    // `<input type="file">.click()` runs synchronously inside the user's tap!
    final pickFuture = widget.onPickAvatarPhoto != null
        ? widget.onPickAvatarPhoto!(source)
        : pickSanitizedPhoto(
            source: source,
            maxDimension: 360,
            jpegQuality: 80,
            preferredCameraDevice: CameraDevice.front,
          );
    if (mounted) {
      setState(() => _isUpdatingAvatar = true);
    }
    try {
      final result = await pickFuture;
      if (!mounted) return;
      if (result == null) return;

      if (result.unsupportedFormat || !result.isValid) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr.primary(
                'ទម្រង់រូបភាពនេះ (ឧ. HEIC) មិនគាំទ្រដោយកម្មវិធីរុករកទេ — សូមជ្រើសរូប JPG ឬ PNG',
                'This photo format (e.g. HEIC) is not supported by your browser — please choose a JPG or PNG photo.',
              ),
            ),
          ),
        );
        return;
      }

      setState(() => _avatarPhotoPath = result.path);
      final repo = ReportScope.read(context);
      repo.updateProfile(repo.profile.copyWith(avatarPhotoPath: result.path));
      HapticFeedback.selectionClick();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            tr.primary('បានប្តូររូបភាពគណនីរួចរាល់!', 'Profile photo updated!'),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr.primary(
              'មិនអាចជ្រើសរូបភាពគណនីបានទេ',
              'Unable to select profile photo.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isUpdatingAvatar = false);
      }
    }
  }

  void _showAvatarSheet(Bilingual tr) {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.paper,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!kIsWeb)
                ListTile(
                  key: const Key('avatar-take-photo-option'),
                  leading: const CircleAvatar(
                    backgroundColor: AppColors.tealSoft,
                    child: Icon(
                      Icons.photo_camera_outlined,
                      color: AppColors.teal,
                    ),
                  ),
                  title: Text(tr.paired('ថតរូបថ្មី', 'Take Photo')),
                  onTap: () {
                    unawaited(_pickAvatar(ImageSource.camera, tr));
                    Navigator.pop(sheetCtx);
                  },
                ),
              ListTile(
                key: const Key('avatar-choose-photo-option'),
                leading: const CircleAvatar(
                  backgroundColor: AppColors.tealSoft,
                  child: Icon(
                    Icons.photo_library_outlined,
                    color: AppColors.teal,
                  ),
                ),
                title: Text(
                  kIsWeb
                      ? tr.paired('ជ្រើសរូបភាពពីឧបករណ៍', 'Choose Photo')
                      : tr.paired('ជ្រើសពីវិចិត្រសាល', 'Choose from Gallery'),
                ),
                onTap: () {
                  // Trigger file picker synchronously BEFORE popping sheet!
                  unawaited(_pickAvatar(ImageSource.gallery, tr));
                  Navigator.pop(sheetCtx);
                },
              ),
              if (kIsWeb)
                ListTile(
                  key: const Key('avatar-take-photo-option'),
                  leading: const CircleAvatar(
                    backgroundColor: AppColors.tealSoft,
                    child: Icon(
                      Icons.photo_camera_outlined,
                      color: AppColors.teal,
                    ),
                  ),
                  title: Text(tr.paired('ថតរូបថ្មី', 'Take Photo')),
                  onTap: () {
                    unawaited(_pickAvatar(ImageSource.camera, tr));
                    Navigator.pop(sheetCtx);
                  },
                ),
              if (_avatarPhotoPath != null)
                ListTile(
                  key: const Key('avatar-remove-photo-option'),
                  leading: const CircleAvatar(
                    backgroundColor: AppColors.dangerSoft,
                    child: Icon(Icons.delete_outline, color: AppColors.danger),
                  ),
                  title: Text(
                    tr.paired('លុបរូបភាពគណនី', 'Remove Photo'),
                    style: const TextStyle(color: AppColors.danger),
                  ),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.pop(sheetCtx);
                    setState(() => _avatarPhotoPath = null);
                    final repo = ReportScope.read(context);
                    repo.updateProfile(
                      repo.profile.copyWith(clearAvatar: true),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _save(Bilingual tr) {
    if (!_formKey.currentState!.validate()) {
      HapticFeedback.heavyImpact();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.mediumImpact();
    final repo = ReportScope.read(context);
    repo.updateProfile(_buildDraftProfile());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr.primary(
            'បានរក្សាទុកព័ត៌មានគណនីរួចរាល់!',
            'Profile information saved!',
          ),
        ),
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final repo = ReportScope.of(context);
    final tr = Bilingual(repo.settings.englishFirst);
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomInset = BottomPadding.of(context, minimum: 16);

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
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Column(
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          18,
                          topInset + 10,
                          18,
                          8,
                        ),
                        child: Row(
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.inputBorder,
                                ),
                                boxShadow: AppColors.cardShadow,
                              ),
                              child: IconButton(
                                tooltip: tr.primary('ត្រឡប់', 'Back'),
                                icon: const Icon(Icons.arrow_back),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  Navigator.pop(context);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: BilingualText(
                                bilingual: tr,
                                khmer: 'កែប្រែព័ត៌មានគណនី',
                                english: 'Edit profile',
                                fontSize: 17.5,
                                isHeader: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Form(
                          key: _formKey,
                          child: Scrollbar(
                            child: ListView(
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: const EdgeInsets.fromLTRB(
                                20,
                                8,
                                20,
                                24,
                              ),
                              children: [
                                // Framed Avatar + Tonal Change Photo Pill
                                Center(
                                  child: Semantics(
                                    button: true,
                                    excludeSemantics: true,
                                    label: tr.primary(
                                      'ប្តូររូបភាពគណនី',
                                      'Change profile photo',
                                    ),
                                    child: InkWell(
                                      key: const Key('edit-avatar-tap-target'),
                                      onTap: _isUpdatingAvatar
                                          ? null
                                          : () => _showAvatarSheet(tr),
                                      customBorder: const CircleBorder(),
                                      child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          shape: BoxShape.circle,
                                          boxShadow: AppColors.cardShadow,
                                        ),
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            AnimatedSwitcher(
                                              duration:
                                                  MediaQuery.disableAnimationsOf(
                                                    context,
                                                  )
                                                  ? Duration.zero
                                                  : AppMotion.fast,
                                              child: UserAvatar(
                                                key: ValueKey(
                                                  _avatarPhotoPath ??
                                                      'initials',
                                                ),
                                                profile: _buildDraftProfile(),
                                                radius: 44,
                                                showEditBadge: true,
                                              ),
                                            ),
                                            if (_isUpdatingAvatar)
                                              Container(
                                                width: 88,
                                                height: 88,
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.42),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Center(
                                                  child: SizedBox(
                                                    width: 24,
                                                    height: 24,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2.5,
                                                          color: Colors.white,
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
                                const SizedBox(height: 10),
                                Center(
                                  child: FilledButton.tonalIcon(
                                    key: const Key('edit-change-photo-btn'),
                                    onPressed: _isUpdatingAvatar
                                        ? null
                                        : () => _showAvatarSheet(tr),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppColors.tealSoft,
                                      foregroundColor: AppColors.tealDark,
                                      minimumSize: const Size(48, 48),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.photo_camera_outlined,
                                      size: 16,
                                    ),
                                    label: Text(
                                      tr.paired('ប្តូររូបភាព', 'Change photo'),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 18),

                                // Card 1: Personal Identity
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(color: AppColors.border),
                                    boxShadow: AppColors.cardShadow,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      BilingualText(
                                        bilingual: tr,
                                        khmer: 'ព័ត៌មានផ្ទាល់ខ្លួន',
                                        english: 'Personal identity',
                                        fontSize: 14.5,
                                        isHeader: true,
                                      ),
                                      const SizedBox(height: 14),
                                      TextFormField(
                                        key: const Key('edit-khmer-name'),
                                        controller: _khmerNameController,
                                        keyboardType: TextInputType.name,
                                        textInputAction: TextInputAction.next,
                                        autofillHints: const [
                                          AutofillHints.name,
                                        ],
                                        autocorrect: false,
                                        onChanged: (_) => setState(() {}),
                                        decoration: InputDecoration(
                                          labelText: tr.paired(
                                            'ឈ្មោះជាភាសាខ្មែរ',
                                            'Khmer name',
                                          ),
                                          prefixIcon: const Icon(
                                            Icons.person_outline,
                                          ),
                                        ),
                                        validator: (value) {
                                          if (value == null ||
                                              value.trim().isEmpty) {
                                            return tr.primary(
                                              'សូមបញ្ចូលឈ្មោះជាភាសាខ្មែរ',
                                              'Please enter your Khmer name',
                                            );
                                          }
                                          return null;
                                        },
                                      ),
                                      const SizedBox(height: 14),
                                      TextFormField(
                                        key: const Key('edit-english-name'),
                                        controller: _englishNameController,
                                        keyboardType: TextInputType.name,
                                        textInputAction: TextInputAction.next,
                                        textCapitalization:
                                            TextCapitalization.words,
                                        autofillHints: const [
                                          AutofillHints.name,
                                        ],
                                        autocorrect: false,
                                        onChanged: (_) => setState(() {}),
                                        decoration: InputDecoration(
                                          labelText: tr.paired(
                                            'ឈ្មោះជាភាសាអង់គ្លេស',
                                            'English name',
                                          ),
                                          prefixIcon: const Icon(
                                            Icons.badge_outlined,
                                          ),
                                        ),
                                        validator: (value) {
                                          if (value == null ||
                                              value.trim().isEmpty) {
                                            return tr.primary(
                                              'សូមបញ្ចូលឈ្មោះជាភាសាអង់គ្លេស',
                                              'Please enter your English name',
                                            );
                                          }
                                          return null;
                                        },
                                      ),
                                      const SizedBox(height: 14),
                                      TextFormField(
                                        key: const Key('edit-phone'),
                                        controller: _phoneController,
                                        keyboardType: TextInputType.phone,
                                        textInputAction: TextInputAction.next,
                                        autofillHints: const [
                                          AutofillHints.telephoneNumber,
                                        ],
                                        autocorrect: false,
                                        decoration: InputDecoration(
                                          labelText: tr.paired(
                                            'លេខទូរស័ព្ទ',
                                            'Phone number',
                                          ),
                                          prefixIcon: const Icon(
                                            Icons.phone_outlined,
                                          ),
                                        ),
                                        validator: (value) {
                                          final trimmed = value?.trim() ?? '';
                                          if (trimmed.isNotEmpty &&
                                              trimmed.length < 6) {
                                            return tr.primary(
                                              'សូមបញ្ចូលលេខទូរស័ព្ទត្រឹមត្រូវ',
                                              'Please enter a valid phone number',
                                            );
                                          }
                                          return null;
                                        },
                                      ),
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.tealSoft.withValues(
                                            alpha: 0.6,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.lock_outline_rounded,
                                              size: 14,
                                              color: AppColors.tealDark,
                                            ),
                                            const SizedBox(width: 7),
                                            Expanded(
                                              child: Text(
                                                tr.primary(
                                                  'រក្សាទុកជាឯកជន — មិនបង្ហាញលើផែនទីសាធារណៈឡើយ',
                                                  'Kept private — never shown on the public map',
                                                ),
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.tealDark,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 16),

                                // Card 2: Home Area
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(color: AppColors.border),
                                    boxShadow: AppColors.cardShadow,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      BilingualText(
                                        bilingual: tr,
                                        khmer: 'រាជធានី / ខេត្ត និងតំបន់រស់នៅ',
                                        english: 'Home province & district',
                                        fontSize: 14.5,
                                        isHeader: true,
                                      ),
                                      const SizedBox(height: 12),
                                      Semantics(
                                        button: true,
                                        excludeSemantics: true,
                                        label: tr.primary(
                                          'រាជធានី / ខេត្ត',
                                          'Capital / Province',
                                        ),
                                        value: _selectedProvince == null
                                            ? tr.primary(
                                                'មិនទាន់ជ្រើសរើស',
                                                'Not selected',
                                              )
                                            : tr.primary(
                                                _selectedProvince!.khmer,
                                                _selectedProvince!.english,
                                              ),
                                        child: InkWell(
                                          key: const Key(
                                            'edit-province-picker-btn',
                                          ),
                                          onTap: () => _openProvincePicker(tr),
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          child: Container(
                                            constraints: const BoxConstraints(
                                              minHeight: 56,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 10,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.paper,
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              border: Border.all(
                                                color: AppColors.inputBorder,
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.public_rounded,
                                                  color: AppColors.teal,
                                                  size: 20,
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        tr.primary(
                                                          'រាជធានី / ខេត្ត',
                                                          'Capital / Province',
                                                        ),
                                                        style: const TextStyle(
                                                          fontSize: 10.5,
                                                          color:
                                                              AppColors.muted,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                      Text(
                                                        _selectedProvince ==
                                                                null
                                                            ? tr.primary(
                                                                'មិនទាន់ជ្រើសរើស (ស្រេចចិត្ត)',
                                                                'Not selected (optional)',
                                                              )
                                                            : tr.primary(
                                                                _selectedProvince!
                                                                    .khmer,
                                                                _selectedProvince!
                                                                    .english,
                                                              ),
                                                        style: TextStyle(
                                                          fontSize: 14,
                                                          fontWeight:
                                                              _selectedProvince ==
                                                                  null
                                                              ? FontWeight.w500
                                                              : FontWeight.w700,
                                                          color:
                                                              _selectedProvince ==
                                                                  null
                                                              ? AppColors.muted
                                                              : AppColors.ink,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                const Icon(
                                                  Icons
                                                      .keyboard_arrow_down_rounded,
                                                  color: AppColors.teal,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (_selectedProvince != null) ...[
                                        const SizedBox(height: 10),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 8,
                                          children: [
                                            for (final (kh, en)
                                                in CambodiaLocationCatalog.presetsForProvince(
                                                  _selectedProvince!,
                                                ))
                                              ChoiceChip(
                                                label: Text(tr.primary(kh, en)),
                                                selected:
                                                    _englishAreaController
                                                        .text ==
                                                    en,
                                                onSelected: (_) {
                                                  HapticFeedback.selectionClick();
                                                  setState(() {
                                                    _khmerAreaController.text =
                                                        kh;
                                                    _englishAreaController
                                                            .text =
                                                        en;
                                                  });
                                                },
                                              ),
                                          ],
                                        ),
                                      ],
                                      const SizedBox(height: 14),
                                      TextFormField(
                                        key: const Key('edit-khmer-area'),
                                        controller: _khmerAreaController,
                                        textInputAction: TextInputAction.next,
                                        autofillHints: const [
                                          AutofillHints.fullStreetAddress,
                                        ],
                                        decoration: InputDecoration(
                                          labelText: tr.primary(
                                            'សង្កាត់/ឃុំ និងខណ្ឌ (ខ្មែរ)',
                                            'Commune / District (Khmer)',
                                          ),
                                          prefixIcon: const Icon(
                                            Icons.location_on_outlined,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      TextFormField(
                                        key: const Key('edit-english-area'),
                                        controller: _englishAreaController,
                                        textInputAction: TextInputAction.done,
                                        onFieldSubmitted: (_) => _save(tr),
                                        autofillHints: const [
                                          AutofillHints.fullStreetAddress,
                                        ],
                                        decoration: InputDecoration(
                                          labelText: tr.primary(
                                            'សង្កាត់/ឃុំ និងខណ្ឌ (អង់គ្លេស)',
                                            'Commune / District (English)',
                                          ),
                                          prefixIcon: const Icon(
                                            Icons.map_outlined,
                                          ),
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
                      Container(
                        padding: EdgeInsets.fromLTRB(20, 10, 20, bottomInset),
                        decoration: const BoxDecoration(
                          color: AppColors.paper,
                          border: Border(
                            top: BorderSide(color: AppColors.border),
                          ),
                        ),
                        child: PressableScale(
                          pressedScale: 0.98,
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
                              key: const Key('save-profile-btn'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(double.infinity, 54),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              onPressed: () => _save(tr),
                              child: Text(
                                tr.paired(
                                  'រក្សាទុកការផ្លាស់ប្តូរ',
                                  'Save changes',
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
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
            ],
          ),
        ),
      ),
    );
  }
}
