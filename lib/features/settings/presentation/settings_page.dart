import 'dart:async';
import 'dart:typed_data';

import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/constants/app_spacing.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/platform/logo_picker.dart';
import 'package:invoicevelo/core/utils/uuid.dart';
import 'package:invoicevelo/features/settings/application/settings_controller.dart';
import 'package:invoicevelo/features/auth/application/auth_controller.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/customers/application/customers_controller.dart';
import 'package:invoicevelo/features/materials/application/materials_controller.dart';
import 'package:invoicevelo/features/estimates/application/estimate_pdf_service.dart';
import 'package:invoicevelo/features/estimates/application/estimates_controller.dart';
import 'package:invoicevelo/features/products/application/products_controller.dart';
import 'package:invoicevelo/features/users/application/users_controller.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_rich_text_editor.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:invoicevelo/shared/widgets/us_fields.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:invoicevelo/features/billing/application/subscription_controller.dart';
import 'package:invoicevelo/features/billing/presentation/upgrade_widgets.dart';
import 'package:invoicevelo/shared/widgets/searchable_dropdown.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

List<({String value, String label})> localizationCurrencyOptions = [
  (value: 'USD', label: 'USD — US dollar (\$)'),
];

List<({String value, String label})> localizationTimezoneOptions = [
  (value: 'America/New_York', label: 'Eastern Time — New York'),
  (value: 'America/Chicago', label: 'Central Time — Chicago'),
  (value: 'America/Denver', label: 'Mountain Time — Denver'),
  (value: 'America/Phoenix', label: 'Mountain Time (no DST) — Phoenix'),
  (value: 'America/Los_Angeles', label: 'Pacific Time — Los Angeles'),
  (value: 'America/Anchorage', label: 'Alaska Time — Anchorage'),
  (value: 'Pacific/Honolulu', label: 'Hawaii Time — Honolulu'),
  (value: 'America/Puerto_Rico', label: 'Atlantic Time — Puerto Rico'),
];

List<({String value, String label})> localizationDateFormatOptions = [
  (value: 'MM/dd/yyyy', label: '12/31/2026'),
  (value: 'MMM d, yyyy', label: 'Dec 31, 2026'),
  (value: 'MMMM d, yyyy', label: 'December 31, 2026'),
  (value: 'yyyy-MM-dd', label: '2026-12-31 (ISO)'),
];

List<({String value, String label})> localizationMoneyFormatOptions = [
  (value: 'symbol_before', label: '\$1,234.56'),
  (value: 'code_before', label: 'USD 1,234.56'),
];

String _resolveLocalizationValue(
  String current,
  List<({String value, String label})> options,
) {
  final trimmed = current.trim();
  if (trimmed.isEmpty) return options.first.value;
  for (final option in options) {
    if (option.value == trimmed || option.label == trimmed) {
      return option.value;
    }
  }
  return options.first.value;
}

class SettingsPage extends ConsumerStatefulWidget {
  SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  /// Template and font changes are Pro.
  Future<void> _gatedDesign(VoidCallback apply) async {
    if (!await requirePro(context, ref, ProFeature.documentDesign)) return;
    if (mounted) setState(apply);
  }

  int _mainTabIndex = 0;
  int _accountTabIndex = 0;
  int _invoiceTabIndex = 0;
  int _companyTabIndex = 0;

  String _invoiceDesign = 'Clean';
  String _documentDesign = 'corporate';
  String _creditDesign = 'Clean';
  String _purchaseOrderDesign = 'Clean';
  String _pageOrientation = 'portrait';
  String _pageSize = 'Letter';
  String _fontSize = '18';
  String _logoSizeMode = 'percent';
  String _primaryFont = 'Arimo';
  String _secondaryFont = 'Arimo';
  String _emptyColumnsMode = 'Show';
  bool _showPaidStamp = false;
  bool _showShippingAddress = false;
  bool _showPageNumber = false;

  late final TextEditingController _logoSizeController;
  late final TextEditingController _primaryColorController;
  late final TextEditingController _secondaryColorController;
  late final TextEditingController _backgroundColorController;
  late final TextEditingController _neutralColorController;
  bool _isSavingDesign = false;
  String? _designSeedVersion;
  Timer? _designPreviewInputDebounce;

  static const _mainTabs = [
    'Account Management',
    'Profile',
    'Company',
    'Localization',
    'Document design',
    'Taxes',
  ];

  static const _mainTabIcons = <IconData>[
    Icons.manage_accounts_outlined,
    Icons.person_outline_rounded,
    Icons.apartment_outlined,
    Icons.language_outlined,
    Icons.design_services_outlined,
    Icons.percent_rounded,
  ];

  static const _accountTabs = ['Overview', 'Appearance', 'Danger Zone'];

  static const _invoiceTabs = ['General Settings', 'Customer'];

  @override
  void initState() {
    super.initState();
    _logoSizeController = TextEditingController(text: '24');
    _primaryColorController = TextEditingController(text: '000000');
    _secondaryColorController = TextEditingController(text: 'F8B142');
    _backgroundColorController = TextEditingController(text: 'F7F9FC');
    _neutralColorController = TextEditingController(text: '1F2937');
    _logoSizeController.addListener(_handleDesignDraftInputChanged);
    unawaited(EstimatePdfService.prewarmDefaultAssets());
  }

  @override
  void dispose() {
    _designPreviewInputDebounce?.cancel();
    _logoSizeController.removeListener(_handleDesignDraftInputChanged);
    _logoSizeController.dispose();
    _primaryColorController.dispose();
    _secondaryColorController.dispose();
    _backgroundColorController.dispose();
    _neutralColorController.dispose();
    super.dispose();
  }

  void _seedDesignStateFromCompany(CompanyProfile company) {
    final version = '${company.id}-${company.updatedAt.microsecondsSinceEpoch}';
    if (_designSeedVersion == version) return;
    _designSeedVersion = version;
    _documentDesign = _normalizeDocumentDesignOption(
      company.selectedTheme.trim().isEmpty
          ? 'corporate'
          : company.selectedTheme.trim(),
    );
    _pageOrientation = company.documentPageOrientation;
    _pageSize = company.documentPageSize;
    _fontSize = company.documentFontSize.toString();
    _logoSizeMode = company.documentLogoSizeMode;
    _logoSizeController.text = company.documentLogoSizeValue.toStringAsFixed(0);
    _primaryFont = company.documentPrimaryFont;
    _secondaryFont = company.documentSecondaryFont;
    _emptyColumnsMode = company.documentEmptyColumnsMode;
    _showPaidStamp = company.documentShowPaidStamp;
    _showShippingAddress = company.documentShowShippingAddress;
    _showPageNumber = company.documentShowPageNumber;
    EstimatePdfService.prewarmFonts(_primaryFont);
    _primaryColorController.text = company.primaryColor.replaceAll('#', '');
    _secondaryColorController.text = company.secondaryColor.replaceAll('#', '');
    _backgroundColorController.text = company.backgroundColor.replaceAll(
      '#',
      '',
    );
    _neutralColorController.text = company.neutralColor.replaceAll('#', '');
  }

  void _handleDesignDraftInputChanged() {
    _designPreviewInputDebounce?.cancel();
    _designPreviewInputDebounce = Timer(const Duration(milliseconds: 180), () {
      if (!mounted || _mainTabIndex != 4) return;
      setState(() {});
    });
  }

  Future<void> _saveDocumentDesign(
    CompanyProfile company, {
    bool showToast = true,
  }) async {
    if (_isSavingDesign) return;
    setState(() => _isSavingDesign = true);
    try {
      await ref
          .read(settingsRepositoryProvider)
          .updateCompany(
            company.copyWith(
              primaryColor:
                  '#${_primaryColorController.text.replaceAll('#', '').trim()}',
              secondaryColor:
                  '#${_secondaryColorController.text.replaceAll('#', '').trim()}',
              backgroundColor:
                  '#${_backgroundColorController.text.replaceAll('#', '').trim()}',
              neutralColor:
                  '#${_neutralColorController.text.replaceAll('#', '').trim()}',
              selectedTheme: _documentDesign.trim().isEmpty
                  ? 'corporate'
                  : _normalizeDocumentDesignOption(_documentDesign.trim()),
              documentPageOrientation: _pageOrientation,
              documentPageSize: _pageSize,
              documentFontSize: int.tryParse(_fontSize) ?? 18,
              documentLogoSizeMode: _logoSizeMode,
              documentLogoSizeValue:
                  double.tryParse(_logoSizeController.text.trim()) ?? 24,
              documentPrimaryFont: _primaryFont,
              documentSecondaryFont: _secondaryFont,
              documentEmptyColumnsMode: _emptyColumnsMode,
              documentShowPaidStamp: _showPaidStamp,
              documentShowShippingAddress: _showShippingAddress,
              documentEmbedAttachments: false,
              documentShowPageNumber: _showPageNumber,
            ),
          );
      ref.invalidate(companyProfileControllerProvider);
      await ref.read(companyProfileControllerProvider.future);
      if (!mounted) return;
      if (showToast) {
        ToastHelper.show(context, 'Document design saved.');
      }
    } finally {
      if (mounted) {
        setState(() => _isSavingDesign = false);
      }
    }
  }

  Future<void> _refreshDocumentDesignPreview() async {
    if (!mounted) return;
    setState(() {});
  }

  void _resetDocumentDesignDraft() {
    if (_isSavingDesign) return;
    setState(() {
      _documentDesign = 'corporate';
      _pageOrientation = 'portrait';
      _pageSize = 'Letter';
      _fontSize = '18';
      _logoSizeMode = 'percent';
      _primaryFont = 'Arimo';
      _secondaryFont = 'Arimo';
      _emptyColumnsMode = 'Show';
      _showPaidStamp = false;
      _showShippingAddress = false;
      _showPageNumber = false;
      assignControllerText(_logoSizeController, '24');
      assignControllerText(_primaryColorController, '000000');
      assignControllerText(_secondaryColorController, 'F8B142');
      assignControllerText(_backgroundColorController, 'F7F9FC');
      assignControllerText(_neutralColorController, '1F2937');
    });
  }

  @override
  Widget build(BuildContext context) {
    final uri = GoRouterState.of(context).uri;
    final mainTabParam = uri.queryParameters['main'];
    final companyTabParam = uri.queryParameters['company'];
    if (mainTabParam != null) {
      final normalizedMain = mainTabParam.trim().toLowerCase();
      final desiredTab = switch (normalizedMain) {
        'account' => 0,
        'profile' || 'user' => 1,
        'company' => 2,
        'localization' || 'locale' => 3,
        'design' => 4,
        'tax' || 'taxes' => 5,
        _ => null,
      };
      if (desiredTab != null && desiredTab != _mainTabIndex) {
        _mainTabIndex = desiredTab;
      }
    }
    if (companyTabParam == 'defaults' && _companyTabIndex != 3) {
      _companyTabIndex = 3;
    } else if (companyTabParam == 'logo' && _companyTabIndex != 2) {
      _companyTabIndex = 2;
    } else if (companyTabParam == 'invoicing' && _companyTabIndex != 1) {
      _companyTabIndex = 1;
    } else if (companyTabParam == 'details' && _companyTabIndex != 0) {
      _companyTabIndex = 0;
    }
    if (_invoiceTabIndex >= _invoiceTabs.length) {
      _invoiceTabIndex = _invoiceTabs.length - 1;
    }

    final profile = ref.watch(companyProfileControllerProvider);
    final currentUser = ref.watch(currentUserControllerProvider);

    return ListView(
      children: [
        PageHeader(title: 'Settings', subtitle: ''),
        SizedBox(height: 12),
        profile.when(
          loading: LoadingSkeleton.new,
          error: (_, __) => ErrorStateWidget(
            message: 'Could not load settings.',
            onRetry: () {
              ref.invalidate(companyProfileControllerProvider);
              ref.invalidate(currentUserControllerProvider);
            },
          ),
          data: (company) => currentUser.when(
            loading: LoadingSkeleton.new,
            error: (_, __) => ErrorStateWidget(
              message: 'Could not load settings.',
              onRetry: () {
                ref.invalidate(companyProfileControllerProvider);
                ref.invalidate(currentUserControllerProvider);
              },
            ),
            data: (user) {
              _seedDesignStateFromCompany(company);
              final wideSettings = MediaQuery.sizeOf(context).width >= 1100;
              final settingsNav = wideSettings
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: List.generate(
                        _mainTabs.length,
                        (index) => Padding(
                          padding: EdgeInsets.only(bottom: 2),
                          child: _SettingsNavTile(
                            label: _mainTabs[index],
                            icon: _mainTabIcons[index],
                            selected: _mainTabIndex == index,
                            onTap: () => setState(() => _mainTabIndex = index),
                          ),
                        ),
                      ),
                    )
                  : AppTabTrack(
                      children: List.generate(
                        _mainTabs.length,
                        (index) => _TopConfigTab(
                          label: _mainTabs[index],
                          selected: _mainTabIndex == index,
                          onTap: () => setState(() => _mainTabIndex = index),
                        ),
                      ),
                    );
              final settingsBody = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (wideSettings) ...[
                    Text(
                      trText(_mainTabs[_mainTabIndex]),
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 20),
                  ],
                  if (_mainTabIndex == 0) ...[
                    const PlanSettingsCard(),
                    SizedBox(height: 16),
                  ],
                  if (_mainTabIndex == 4 &&
                      ref.watch(isProProvider) == false) ...[
                    const ProLockHint(feature: ProFeature.documentDesign),
                    SizedBox(height: 16),
                  ],
                  if (_mainTabIndex == 0)
                    _AccountManagementSection(
                      company: company,
                      user: user,
                      tabIndex: _accountTabIndex,
                      tabs: _accountTabs,
                      onTabChanged: (index) =>
                          setState(() => _accountTabIndex = index),
                    ),
                  if (_mainTabIndex == 1) _UserProfileSection(user: user),
                  if (_mainTabIndex == 2)
                    _CompanySettingsSection(
                      key: ValueKey(
                        'company-${company.updatedAt.microsecondsSinceEpoch}-${user.updatedAt.microsecondsSinceEpoch}-$_companyTabIndex',
                      ),
                      company: company,
                      initialTabIndex: _companyTabIndex,
                      onTabChanged: (index) =>
                          setState(() => _companyTabIndex = index),
                    ),
                  if (_mainTabIndex == 3)
                    _LocalizationSettingsSection(
                      key: ValueKey(
                        'localizacion-${company.updatedAt.microsecondsSinceEpoch}',
                      ),
                      company: company,
                    ),
                  if (_mainTabIndex == 4)
                    _InvoiceDesignSection(
                      company: company,
                      tabIndex: _invoiceTabIndex,
                      tabs: _invoiceTabs,
                      invoiceDesign: _invoiceDesign,
                      documentDesign: _documentDesign,
                      creditDesign: _creditDesign,
                      purchaseOrderDesign: _purchaseOrderDesign,
                      pageOrientation: _pageOrientation,
                      pageSize: _pageSize,
                      fontSize: _fontSize,
                      logoSizeMode: _logoSizeMode,
                      logoSizeController: _logoSizeController,
                      primaryColorController: _primaryColorController,
                      secondaryColorController: _secondaryColorController,
                      backgroundColorController: _backgroundColorController,
                      neutralColorController: _neutralColorController,
                      primaryFont: _primaryFont,
                      secondaryFont: _secondaryFont,
                      showPageNumber: _showPageNumber,
                      onTabChanged: (index) =>
                          setState(() => _invoiceTabIndex = index),
                      onInvoiceDesignChanged: (value) =>
                          setState(() => _invoiceDesign = value),
                      onDocumentDesignChanged: (value) =>
                          _gatedDesign(() => _documentDesign = value),
                      onCreditDesignChanged: (value) =>
                          setState(() => _creditDesign = value),
                      onPurchaseOrderDesignChanged: (value) =>
                          setState(() => _purchaseOrderDesign = value),
                      onPageOrientationChanged: (value) =>
                          setState(() => _pageOrientation = value),
                      onPageSizeChanged: (value) =>
                          setState(() => _pageSize = value),
                      onFontSizeChanged: (value) =>
                          setState(() => _fontSize = value),
                      onLogoSizeModeChanged: (value) =>
                          setState(() => _logoSizeMode = value),
                      onPrimaryFontChanged: (value) =>
                          _gatedDesign(() => _primaryFont = value),
                      onSecondaryFontChanged: (value) =>
                          _gatedDesign(() => _secondaryFont = value),
                      onShowPageNumberChanged: (value) =>
                          setState(() => _showPageNumber = value),
                      isSaving: _isSavingDesign,
                      onColorApplied: _refreshDocumentDesignPreview,
                      onReset: _resetDocumentDesignDraft,
                      onSave: () => _saveDocumentDesign(company),
                    ),
                  if (_mainTabIndex == 5)
                    _TaxSettingsSection(
                      key: ValueKey(
                        'impuestos-${company.updatedAt.microsecondsSinceEpoch}',
                      ),
                      company: company,
                    ),
                ],
              );
              return SectionCard(
                child: wideSettings
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 248, child: settingsNav),
                          Container(
                            width: 1,
                            height: 520,
                            margin: EdgeInsets.symmetric(horizontal: 24),
                            color: AppColors.border,
                          ),
                          Expanded(child: settingsBody),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          settingsNav,
                          SizedBox(height: 20),
                          settingsBody,
                        ],
                      ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SettingsNavTile extends StatefulWidget {
  const _SettingsNavTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SettingsNavTile> createState() => _SettingsNavTileState();
}

class _SettingsNavTileState extends State<_SettingsNavTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          height: 46,
          padding: EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: widget.selected
                ? AppColors.muted
                : _hovered
                ? AppColors.hover
                : AppColors.hover.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(widget.icon, size: 20, color: AppColors.textPrimary),
              SizedBox(width: 14),
              Expanded(
                child: Text(
                  trText(widget.label),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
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

class _TopConfigTab extends StatelessWidget {
  _TopConfigTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppTabPill(label: label, selected: selected, onTap: onTap);
  }
}

class _AccountManagementSection extends ConsumerWidget {
  _AccountManagementSection({
    required this.company,
    required this.user,
    required this.tabIndex,
    required this.tabs,
    required this.onTabChanged,
  });

  final CompanyProfile company;
  final CurrentUser user;
  final int tabIndex;
  final List<String> tabs;
  final ValueChanged<int> onTabChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppTabTrack(
          children: List.generate(
            tabs.length,
            (index) => _TopConfigTab(
              label: tabs[index],
              selected: tabIndex == index,
              onTap: () => onTabChanged(index),
            ),
          ),
        ),
        SizedBox(height: 20),
        if (tabIndex == 0) _GeneralAccountPanel(company: company),
        if (tabIndex == 1)
          _AppearanceAccountPanel(initialDarkMode: user.darkMode),
        if (tabIndex == 2) _DangerZonePanel(),
      ],
    );
  }
}

class _AppearanceAccountPanel extends ConsumerStatefulWidget {
  _AppearanceAccountPanel({required this.initialDarkMode});

  final bool initialDarkMode;

  @override
  ConsumerState<_AppearanceAccountPanel> createState() =>
      _AppearanceAccountPanelState();
}

class _AppearanceAccountPanelState
    extends ConsumerState<_AppearanceAccountPanel> {
  late bool _darkMode;

  @override
  void initState() {
    super.initState();
    _darkMode = widget.initialDarkMode;
  }

  @override
  void didUpdateWidget(covariant _AppearanceAccountPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialDarkMode != widget.initialDarkMode &&
        !ref.read(themeChangeInProgressProvider)) {
      _darkMode = widget.initialDarkMode;
    }
  }

  Future<void> _handleDarkModeChanged(bool value) async {
    if (_darkMode == value || ref.read(themeChangeInProgressProvider)) {
      return;
    }

    final previousValue = _darkMode;
    final nextThemeMode = value ? ThemeMode.dark : ThemeMode.light;
    final previousThemeMode = previousValue ? ThemeMode.dark : ThemeMode.light;

    setState(() => _darkMode = value);
    ref.read(themeChangeInProgressProvider.notifier).state = true;
    await WidgetsBinding.instance.endOfFrame;
    ref.read(themeModeOverrideProvider.notifier).state = nextThemeMode;
    await WidgetsBinding.instance.endOfFrame;

    try {
      await ref
          .read(settingsRepositoryProvider)
          .updateCurrentUserThemeMode(value);
      ref.invalidate(currentUserControllerProvider);
      await ref.read(currentUserControllerProvider.future);
      ref.read(themeModeOverrideProvider.notifier).state = null;

      if (!mounted) return;
      ToastHelper.show(context, 'Dark mode updated.');
    } catch (_) {
      ref.read(themeModeOverrideProvider.notifier).state = previousThemeMode;
      if (mounted) {
        setState(() => _darkMode = previousValue);
        ToastHelper.show(context, 'Could not update dark mode.');
      }
    } finally {
      ref.read(themeChangeInProgressProvider.notifier).state = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FormShellCard(
      title: 'Appearance',
      icon: Icons.dark_mode_outlined,
      child: Column(
        children: [
          _DesignToggleRow(
            label: 'Dark mode',
            value: _darkMode,
            helper: 'Use the dark theme across the app for your user.',
            onChanged: _handleDarkModeChanged,
          ),
        ],
      ),
    );
  }
}

class _UserProfileSection extends ConsumerStatefulWidget {
  _UserProfileSection({required this.user});

  final CurrentUser user;

  @override
  ConsumerState<_UserProfileSection> createState() =>
      _UserProfileSectionState();
}

class _UserProfileSectionState extends ConsumerState<_UserProfileSection> {
  late final TextEditingController _nameController;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.user.name);
  }

  @override
  void didUpdateWidget(covariant _UserProfileSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.updatedAt != widget.user.updatedAt && !_isSaving) {
      _nameController.text = widget.user.name;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final nextName = _nameController.text.trim();
    if (nextName.isEmpty) {
      ToastHelper.showWarning(context, 'Enter your name.');
      return;
    }

    setState(() => _isSaving = true);
    try {
      await ref
          .read(settingsRepositoryProvider)
          .updateCurrentUserName(nextName);
      ref.invalidate(currentUserControllerProvider);
      ref.invalidate(usersControllerProvider);
      if (!mounted) return;
      ToastHelper.showSuccess(context, 'Name updated.');
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not update your name.'),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FormShellCard(
          title: 'Profile',
          icon: Icons.person_outline_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _EditableFieldRow(
                label: trText('User name'),
                controller: _nameController,
              ),
              SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${trText('Rol')}: ${userRoleLabel(widget.user.role)}',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _save,
                    icon: _isSaving
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(Icons.save_rounded),
                    label: Text(trText('Save')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GeneralAccountPanel extends ConsumerWidget {
  _GeneralAccountPanel({required this.company});

  final CompanyProfile company;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customers =
        ref.watch(customersControllerProvider).value ?? const <Customer>[];
    final products =
        ref.watch(productsControllerProvider).value ?? const <Product>[];
    final materials =
        ref.watch(materialsControllerProvider).value ?? const <MaterialItem>[];
    final estimates =
        ref.watch(estimatesControllerProvider).value ?? const <SalesDocument>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FormShellCard(
          title: 'Account summary',
          icon: Icons.badge_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final stacked = constraints.maxWidth < 860;
                  final metrics = Wrap(
                    spacing: 18,
                    runSpacing: 16,
                    children: [
                      _AccountMetricCard(
                        icon: Icons.apartment_rounded,
                        label: 'Plan',
                        value: 'InvoiceVelo',
                      ),
                      _AccountMetricCard(
                        icon: Icons.all_inclusive_rounded,
                        label: 'Capacity',
                        value: 'Unlimited',
                      ),
                      _AccountMetricCard(
                        icon: Icons.group_rounded,
                        label: 'Companies per account',
                        value: '1',
                      ),
                      _AccountMetricCard(
                        icon: Icons.verified_rounded,
                        label: 'State',
                        value: 'Active',
                      ),
                    ],
                  );

                  final companySummary = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        company.tradeName,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Main account and company contact details.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      SizedBox(height: 16),
                      _AccountDetailLine(
                        icon: Icons.mail_outline_rounded,
                        label: 'Primary email',
                        value: company.email,
                      ),
                      _AccountDetailLine(
                        icon: Icons.call_outlined,
                        label: 'Phone',
                        value: company.phone,
                      ),
                      _AccountDetailLine(
                        icon: Icons.language_rounded,
                        label: 'Website',
                        value: company.website,
                      ),
                    ],
                  );

                  if (stacked) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [companySummary, SizedBox(height: 16), metrics],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: companySummary),
                      SizedBox(width: 18),
                      Expanded(flex: 4, child: metrics),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        SizedBox(height: 12),
        _FormShellCard(
          title: 'Current activity',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Current data volume for your company. There are no usage limits.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(height: 16),
              Wrap(
                spacing: 18,
                runSpacing: 16,
                children: [
                  _AccountMetricCard(
                    icon: Icons.people_alt_rounded,
                    label: 'Customers',
                    value: '${customers.length}',
                  ),
                  _AccountMetricCard(
                    icon: Icons.inventory_2_rounded,
                    label: 'Products',
                    value: '${products.length}',
                  ),
                  _AccountMetricCard(
                    icon: Icons.precision_manufacturing_rounded,
                    label: 'Materials',
                    value: '${materials.length}',
                  ),
                  _AccountMetricCard(
                    icon: Icons.request_quote_rounded,
                    label: 'Estimates',
                    value: '${estimates.length}',
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DangerZonePanel extends ConsumerWidget {
  _DangerZonePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> eraseAll() async {
      final confirmed = await showDeleteConfirmation(
        context,
        entityLabel: 'company data',
        title: 'Erase all company data?',
        message:
            'This permanently deletes every customer, vendor, product, estimate, invoice, payment and expense, then signs you out. Export anything you need for your records first (the IRS generally expects records to be kept for at least 3 years).',
      );
      if (!confirmed) return;
      try {
        await ref.read(settingsRepositoryProvider).deleteCompany();
        await ref.read(authControllerProvider.notifier).signOut();
        if (context.mounted) context.go(RoutePaths.login);
      } catch (error) {
        if (context.mounted) {
          ToastHelper.showError(
            context,
            buildActionErrorMessage(error, 'Could not erase the data.'),
          );
        }
      }
    }

    return _FormShellCard(
      title: 'Danger Zone',
      icon: Icons.warning_amber_rounded,
      child: Column(
        children: [
          _DangerActionCard(
            icon: Icons.delete_forever_outlined,
            label: 'Erase all company data',
            onTap: eraseAll,
          ),
        ],
      ),
    );
  }
}

class _CompanySettingsSection extends ConsumerStatefulWidget {
  _CompanySettingsSection({
    super.key,
    required this.company,
    required this.initialTabIndex,
    required this.onTabChanged,
  });

  final CompanyProfile company;
  final int initialTabIndex;
  final ValueChanged<int> onTabChanged;

  @override
  ConsumerState<_CompanySettingsSection> createState() =>
      _CompanySettingsSectionState();
}

class _CompanySettingsSectionState
    extends ConsumerState<_CompanySettingsSection> {
  static const _tabs = ['Company details', 'Invoicing', 'Logo', 'Defaults'];

  int _tabIndex = 0;
  late final TextEditingController _tradeNameController;
  late final TextEditingController _legalNameController;
  late final TextEditingController _taxIdController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneController;
  late final TextEditingController _websiteController;
  late final TextEditingController _salesTaxPermitController;
  late final TextEditingController _paymentInstructionsController;
  late final TextEditingController _estimatePrefixController;
  late final TextEditingController _invoicePrefixController;
  late final TextEditingController _lateFeeController;
  late final TextEditingController _estimateValidDaysController;
  late final AddressControllers _address;
  late PaymentTerms _defaultTerms;
  late int _fiscalYearStartMonth;
  late AccountingBasis _accountingBasis;
  late final quill.QuillController _notesDefaultController;
  late final quill.QuillController _privateNotesDefaultController;
  late final quill.QuillController _termsDefaultController;
  late final quill.QuillController _footerDefaultController;
  late String _logoDataUrl;
  bool _isSaving = false;

  CompanyProfile get _company => widget.company;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTabIndex;
    _tradeNameController = TextEditingController(text: _company.tradeName);
    _legalNameController = TextEditingController(text: _company.legalName);
    _taxIdController = TextEditingController(text: _company.taxId);
    _emailController = TextEditingController(text: _company.email);
    _phoneController = TextEditingController(text: _company.phone);
    _websiteController = TextEditingController(text: _company.website);
    _salesTaxPermitController = TextEditingController(
      text: _company.salesTaxPermit,
    );
    _paymentInstructionsController = TextEditingController(
      text: _company.paymentInstructions,
    );
    _estimatePrefixController = TextEditingController(
      text: _company.estimatePrefix,
    );
    _invoicePrefixController = TextEditingController(
      text: _company.invoicePrefix,
    );
    _lateFeeController = TextEditingController(
      text: _company.lateFeePercent == 0
          ? ''
          : _company.lateFeePercent.toString(),
    );
    _estimateValidDaysController = TextEditingController(
      text: _company.estimateValidDays.toString(),
    );
    _address = AddressControllers(_company.postalAddress);
    _defaultTerms = _company.defaultPaymentTerms;
    _fiscalYearStartMonth = _company.fiscalYearStartMonth;
    _accountingBasis = _company.accountingBasis;
    _notesDefaultController = buildRichTextController(_company.notesDefault);
    _privateNotesDefaultController = buildRichTextController(
      _company.privateNotesDefault,
    );
    _termsDefaultController = buildRichTextController(_company.termsDefault);
    _footerDefaultController = buildRichTextController(_company.footerDefault);
    _logoDataUrl = _company.logoUrl;
  }

  @override
  void didUpdateWidget(covariant _CompanySettingsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTabIndex != widget.initialTabIndex &&
        widget.initialTabIndex != _tabIndex) {
      _tabIndex = widget.initialTabIndex;
    }
    if (oldWidget.company.logoUrl != widget.company.logoUrl &&
        _logoDataUrl == oldWidget.company.logoUrl) {
      _logoDataUrl = widget.company.logoUrl;
    }
  }

  @override
  void dispose() {
    _tradeNameController.dispose();
    _legalNameController.dispose();
    _taxIdController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _websiteController.dispose();
    _salesTaxPermitController.dispose();
    _paymentInstructionsController.dispose();
    _estimatePrefixController.dispose();
    _invoicePrefixController.dispose();
    _lateFeeController.dispose();
    _estimateValidDaysController.dispose();
    _address.dispose();
    _notesDefaultController.dispose();
    _privateNotesDefaultController.dispose();
    _termsDefaultController.dispose();
    _footerDefaultController.dispose();
    super.dispose();
  }

  Future<void> _saveCompanyDetails() async {
    final tradeName = _tradeNameController.text.trim();
    final legalName = _legalNameController.text.trim();
    final address = _address.value;
    final einError = validateEin(_taxIdController.text);
    final zipError = _address.isUs ? validateUsZip(address.postalCode) : null;
    if (einError != null || zipError != null) {
      ToastHelper.showWarning(context, einError ?? zipError!);
      return;
    }

    if (tradeName.isEmpty || legalName.isEmpty) {
      ToastHelper.show(context, 'Business name and legal name are required.');
      return;
    }

    setState(() => _isSaving = true);

    try {
      await ref
          .read(settingsRepositoryProvider)
          .updateCompanyData(
            _company.copyWith(
              tradeName: tradeName,
              legalName: legalName,
              taxId: _taxIdController.text.trim(),
              email: _emailController.text.trim(),
              phone: _phoneController.text.trim(),
              website: _websiteController.text.trim(),
              salesTaxPermit: _salesTaxPermitController.text.trim(),
              address: address.singleLine,
              street: address.street,
              apartmentSuite: address.apartmentSuite,
              city: address.city,
              stateProvince: address.state,
              postalCode: address.postalCode,
              country: address.country,
              logoUrl: _logoDataUrl.trim(),
            ),
          );
      EstimatePdfService.invalidateCompanyCache();
      ref.invalidate(companyProfileControllerProvider);

      if (!mounted) return;
      ToastHelper.show(context, 'Company details saved.');
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not save the company details.'),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _pickLogo() async {
    final selected = await pickLogoDataUrl();
    if (!mounted || selected == null || selected.trim().isEmpty) return;
    setState(() => _logoDataUrl = selected);
  }

  Future<void> _saveLogo() async {
    if (_logoDataUrl.trim().isEmpty) {
      ToastHelper.show(context, 'Upload a logo before saving.');
      return;
    }

    setState(() => _isSaving = true);

    try {
      await ref
          .read(settingsRepositoryProvider)
          .updateCompany(_company.copyWith(logoUrl: _logoDataUrl.trim()));
      ref.invalidate(companyProfileControllerProvider);

      if (!mounted) return;
      ToastHelper.show(context, 'Logo updated.');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _saveDocumentDefaults() async {
    setState(() => _isSaving = true);

    try {
      await ref
          .read(settingsRepositoryProvider)
          .updateCompany(
            _company.copyWith(
              notesDefault: serializeRichTextController(
                _notesDefaultController,
              ),
              privateNotesDefault: serializeRichTextController(
                _privateNotesDefaultController,
              ),
              termsDefault: serializeRichTextController(
                _termsDefaultController,
              ),
              footerDefault: serializeRichTextController(
                _footerDefaultController,
              ),
            ),
          );
      ref.invalidate(companyProfileControllerProvider);

      if (!mounted) return;
      ToastHelper.show(context, 'Document defaults saved.');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Widget _buildCompanyDetailsTab() {
    return _FormShellCard(
      title: 'Company details',
      icon: Icons.apartment_rounded,
      child: Column(
        children: [
          _EditableFieldRow(
            label: 'Trade name',
            controller: _tradeNameController,
          ),
          _EditableFieldRow(
            label: 'Legal name',
            controller: _legalNameController,
          ),
          _EditableFieldRow(
            label: 'EIN',
            controller: _taxIdController,
            hintText: '12-3456789',
            inputFormatters: const [EinInputFormatter()],
          ),
          _EditableFieldRow(
            label: 'Sales tax permit #',
            controller: _salesTaxPermitController,
            hintText: 'State seller\'s permit / sales tax ID',
          ),
          _EditableFieldRow(
            label: 'Email',
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
          ),
          _EditableFieldRow(
            label: 'Phone',
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            inputFormatters: const [UsPhoneInputFormatter()],
          ),
          _EditableFieldRow(
            label: 'Website',
            controller: _websiteController,
            keyboardType: TextInputType.url,
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: UsAddressFields(controllers: _address),
          ),
          _SettingsActionBar(
            label: 'Save company',
            isSaving: _isSaving,
            onPressed: _saveCompanyDetails,
          ),
        ],
      ),
    );
  }

  Widget _buildLogoTab() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            trText('Logo'),
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 6),
          Text(
            trText(
              'Update your logo and save it to use it across the app and on PDFs.',
            ),
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: _isSaving ? null : _pickLogo,
                icon: Icon(Icons.upload_rounded, size: 16),
                label: Text(
                  trText(
                    _logoDataUrl.trim().isEmpty ? 'Upload logo' : 'Change logo',
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 14),
          if (_logoDataUrl.trim().isNotEmpty)
            Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                _LogoPreviewCard(
                  background: AppColors.border,
                  imagePath: _logoDataUrl,
                ),
                _LogoPreviewCard(
                  background: AppColors.darkPalette.container,
                  imagePath: _logoDataUrl,
                ),
              ],
            ),
          if (_logoDataUrl.trim().isEmpty)
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                trText('You have not uploaded a logo yet.'),
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          SizedBox(height: 16),
          _SettingsActionBar(
            label: 'Save logo',
            isSaving: _isSaving,
            onPressed: _saveLogo,
          ),
        ],
      ),
    );
  }

  Future<void> _saveInvoicing() async {
    final estimatePrefix = _estimatePrefixController.text.trim();
    final invoicePrefix = _invoicePrefixController.text.trim();
    if (invoicePrefix.isEmpty || estimatePrefix.isEmpty) {
      ToastHelper.showWarning(context, 'Number prefixes cannot be empty.');
      return;
    }
    final lateFee = double.tryParse(_lateFeeController.text.trim()) ?? 0;
    if (lateFee < 0 || lateFee > 25) {
      ToastHelper.showWarning(
        context,
        'Enter a late fee between 0% and 25% per month.',
      );
      return;
    }
    setState(() => _isSaving = true);
    try {
      await ref
          .read(settingsRepositoryProvider)
          .updateCompany(
            _company.copyWith(
              defaultPaymentTerms: _defaultTerms,
              estimateValidDays:
                  int.tryParse(_estimateValidDaysController.text.trim()) ?? 30,
              estimatePrefix: estimatePrefix,
              invoicePrefix: invoicePrefix,
              lateFeePercent: lateFee,
              paymentInstructions: _paymentInstructionsController.text.trim(),
              fiscalYearStartMonth: _fiscalYearStartMonth,
              accountingBasis: _accountingBasis,
            ),
          );
      EstimatePdfService.invalidateCompanyCache();
      ref.invalidate(companyProfileControllerProvider);
      if (!mounted) return;
      ToastHelper.show(context, 'Invoicing settings saved.');
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not save the settings.'),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _buildInvoicingTab() {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return _FormShellCard(
      title: 'Invoicing & accounting',
      icon: Icons.receipt_long_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CustomFieldRow(
            label: 'Default payment terms',
            child: DropdownButtonFormField<PaymentTerms>(
              initialValue: _defaultTerms,
              isExpanded: true,
              items: [
                for (final t in PaymentTerms.values)
                  DropdownMenuItem(value: t, child: Text(t.label)),
              ],
              onChanged: (v) =>
                  setState(() => _defaultTerms = v ?? _defaultTerms),
            ),
          ),
          _EditableFieldRow(
            label: 'Estimates valid for (days)',
            controller: _estimateValidDaysController,
            keyboardType: TextInputType.number,
          ),
          _EditableFieldRow(
            label: 'Estimate number prefix',
            controller: _estimatePrefixController,
            hintText: 'EST-',
          ),
          _EditableFieldRow(
            label: 'Invoice number prefix',
            controller: _invoicePrefixController,
            hintText: 'INV-',
          ),
          _EditableFieldRow(
            label: 'Late fee (% per month)',
            controller: _lateFeeController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            hintText: '1.5',
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              'Late fees must be disclosed on the invoice and are capped by state law (often 1–1.5% per month). Check your state before charging one.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ),
          _EditableFieldRow(
            label: 'Payment instructions',
            controller: _paymentInstructionsController,
            maxLines: 4,
            hintText:
                'ACH: Bank name, routing #, account #\nChecks payable to ...\nZelle: billing@company.com',
          ),
          _CustomFieldRow(
            label: 'Fiscal year starts',
            child: DropdownButtonFormField<int>(
              initialValue: _fiscalYearStartMonth.clamp(1, 12),
              isExpanded: true,
              items: [
                for (var m = 1; m <= 12; m++)
                  DropdownMenuItem(value: m, child: Text(months[m - 1])),
              ],
              onChanged: (v) => setState(() => _fiscalYearStartMonth = v ?? 1),
            ),
          ),
          _CustomFieldRow(
            label: 'Accounting basis',
            child: DropdownButtonFormField<AccountingBasis>(
              initialValue: _accountingBasis,
              isExpanded: true,
              items: const [
                DropdownMenuItem(
                  value: AccountingBasis.cash,
                  child: Text('Cash (income when paid)'),
                ),
                DropdownMenuItem(
                  value: AccountingBasis.accrual,
                  child: Text('Accrual (income when invoiced)'),
                ),
              ],
              onChanged: (v) =>
                  setState(() => _accountingBasis = v ?? _accountingBasis),
            ),
          ),
          _SettingsActionBar(
            label: 'Save invoicing settings',
            isSaving: _isSaving,
            onPressed: _saveInvoicing,
          ),
        ],
      ),
    );
  }

  Widget _buildDocumentDefaultsTab() {
    return _FormShellCard(
      title: 'Document defaults',
      icon: Icons.text_snippet_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'These texts are prefilled on every new estimate and invoice.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 16),
          _RichEditableFieldRow(
            label: 'Notes',
            controller: _notesDefaultController,
            placeholder: 'Default notes',
          ),
          _RichEditableFieldRow(
            label: 'Private notes',
            controller: _privateNotesDefaultController,
            placeholder: 'Default private notes',
          ),
          _RichEditableFieldRow(
            label: 'Terms',
            controller: _termsDefaultController,
            placeholder: 'Default terms',
          ),
          _RichEditableFieldRow(
            label: 'Footer',
            controller: _footerDefaultController,
            placeholder: 'Default footer',
          ),
          _SettingsActionBar(
            label: 'Save defaults',
            isSaving: _isSaving,
            onPressed: _saveDocumentDefaults,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          trText('Company'),
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: 14),
        AppTabTrack(
          children: List.generate(
            _tabs.length,
            (index) => _TopConfigTab(
              label: _tabs[index],
              selected: _tabIndex == index,
              onTap: () {
                setState(() => _tabIndex = index);
                widget.onTabChanged(index);
              },
            ),
          ),
        ),
        SizedBox(height: 20),
        if (_tabIndex == 0) _buildCompanyDetailsTab(),
        if (_tabIndex == 1) _buildInvoicingTab(),
        if (_tabIndex == 2) _buildLogoTab(),
        if (_tabIndex == 3) _buildDocumentDefaultsTab(),
      ],
    );
  }
}

class _LocalizationSettingsSection extends ConsumerStatefulWidget {
  _LocalizationSettingsSection({super.key, required this.company});

  final CompanyProfile company;

  @override
  ConsumerState<_LocalizationSettingsSection> createState() =>
      _LocalizationSettingsSectionState();
}

class _LocalizationSettingsSectionState
    extends ConsumerState<_LocalizationSettingsSection> {
  late String _currency;
  late String _language;
  late String _timeZone;
  late String _dateFormat;
  late String _currencyFormat;
  bool _isSaving = false;

  LocalizationSettings get _localization => widget.company.localization;

  @override
  void initState() {
    super.initState();
    _currency = _resolveLocalizationValue(
      _localization.currency,
      localizationCurrencyOptions,
    );
    _language = normalizeSupportedLanguageTag(_localization.language);
    _timeZone = _resolveLocalizationValue(
      _localization.timeZone,
      localizationTimezoneOptions,
    );
    _dateFormat = _resolveLocalizationValue(
      _localization.dateFormat,
      localizationDateFormatOptions,
    );
    _currencyFormat = _resolveLocalizationValue(
      _localization.currencyFormat,
      localizationMoneyFormatOptions,
    );
  }

  Future<void> _save() async {
    setState(() => _isSaving = true);

    try {
      await ref
          .read(settingsRepositoryProvider)
          .updateCompany(
            widget.company.copyWith(
              localization: _localization.copyWith(
                currency: _currency,
                language: _language,
                timeZone: _timeZone,
                dateFormat: _dateFormat,
                currencyFormat: _currencyFormat,
              ),
            ),
          );
      ref.invalidate(companyProfileControllerProvider);

      if (!mounted) return;
      ToastHelper.show(context, 'Localization settings saved.');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FormShellCard(
      title: 'Localization',
      icon: Icons.public_rounded,
      child: Column(
        children: [
          _SelectableFieldRow(
            label: 'Currency',
            value: _currency,
            options: localizationCurrencyOptions,
            onChanged: (value) => setState(() => _currency = value),
          ),
          _SelectableFieldRow(
            label: 'Time zone',
            value: _timeZone,
            options: localizationTimezoneOptions,
            onChanged: (value) => setState(() => _timeZone = value),
          ),
          _SelectableFieldRow(
            label: 'Date format',
            value: _dateFormat,
            options: localizationDateFormatOptions,
            onChanged: (value) => setState(() => _dateFormat = value),
          ),
          _SelectableFieldRow(
            label: 'Currency format',
            value: _currencyFormat,
            options: localizationMoneyFormatOptions,
            onChanged: (value) => setState(() => _currencyFormat = value),
          ),
          _SettingsActionBar(
            label: 'Save localization',
            isSaving: _isSaving,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}

class _InvoiceDesignSection extends ConsumerWidget {
  _InvoiceDesignSection({
    required this.company,
    required this.tabIndex,
    required this.tabs,
    required this.invoiceDesign,
    required this.documentDesign,
    required this.creditDesign,
    required this.purchaseOrderDesign,
    required this.pageOrientation,
    required this.pageSize,
    required this.fontSize,
    required this.logoSizeMode,
    required this.logoSizeController,
    required this.primaryColorController,
    required this.secondaryColorController,
    required this.backgroundColorController,
    required this.neutralColorController,
    required this.primaryFont,
    required this.secondaryFont,
    required this.showPageNumber,
    required this.onTabChanged,
    required this.onInvoiceDesignChanged,
    required this.onDocumentDesignChanged,
    required this.onCreditDesignChanged,
    required this.onPurchaseOrderDesignChanged,
    required this.onPageOrientationChanged,
    required this.onPageSizeChanged,
    required this.onFontSizeChanged,
    required this.onLogoSizeModeChanged,
    required this.onPrimaryFontChanged,
    required this.onSecondaryFontChanged,
    required this.onShowPageNumberChanged,
    required this.isSaving,
    required this.onColorApplied,
    required this.onReset,
    required this.onSave,
  });

  final CompanyProfile company;
  final int tabIndex;
  final List<String> tabs;
  final String invoiceDesign;
  final String documentDesign;
  final String creditDesign;
  final String purchaseOrderDesign;
  final String pageOrientation;
  final String pageSize;
  final String fontSize;
  final String logoSizeMode;
  final TextEditingController logoSizeController;
  final TextEditingController primaryColorController;
  final TextEditingController secondaryColorController;
  final TextEditingController backgroundColorController;
  final TextEditingController neutralColorController;
  final String primaryFont;
  final String secondaryFont;
  final bool showPageNumber;
  final ValueChanged<int> onTabChanged;
  final ValueChanged<String> onInvoiceDesignChanged;
  final ValueChanged<String> onDocumentDesignChanged;
  final ValueChanged<String> onCreditDesignChanged;
  final ValueChanged<String> onPurchaseOrderDesignChanged;
  final ValueChanged<String> onPageOrientationChanged;
  final ValueChanged<String> onPageSizeChanged;
  final ValueChanged<String> onFontSizeChanged;
  final ValueChanged<String> onLogoSizeModeChanged;
  final ValueChanged<String> onPrimaryFontChanged;
  final ValueChanged<String> onSecondaryFontChanged;
  final ValueChanged<bool> onShowPageNumberChanged;
  final bool isSaving;
  final Future<void> Function() onColorApplied;
  final VoidCallback onReset;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final previewEstimate = _buildFakePreviewEstimate();
    final previewCustomer = _buildFakePreviewCustomer();
    final previewDetails = _buildFakePreviewDetails();
    final previewCompany = company.copyWith(
      primaryColor:
          '#${primaryColorController.text.replaceAll('#', '').trim()}',
      secondaryColor:
          '#${secondaryColorController.text.replaceAll('#', '').trim()}',
      backgroundColor:
          '#${backgroundColorController.text.replaceAll('#', '').trim()}',
      neutralColor:
          '#${neutralColorController.text.replaceAll('#', '').trim()}',
      selectedTheme: documentDesign.trim().isEmpty
          ? 'corporate'
          : _normalizeDocumentDesignOption(documentDesign.trim()),
      documentPageOrientation: pageOrientation,
      documentPageSize: pageSize,
      documentFontSize: int.tryParse(fontSize) ?? 18,
      documentLogoSizeMode: logoSizeMode,
      documentLogoSizeValue:
          double.tryParse(logoSizeController.text.trim()) ?? 24,
      documentPrimaryFont: primaryFont,
      documentSecondaryFont: secondaryFont,
      documentEmbedAttachments: false,
      documentShowPageNumber: showPageNumber,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ConfigSectionTitle(
          title: 'Document design',
          icon: Icons.palette_rounded,
        ),
        SizedBox(height: 14),
        AppTabTrack(
          children: List.generate(
            tabs.length,
            (index) => _TopConfigTab(
              label: tabs[index],
              selected: tabIndex == index,
              onTap: () => onTabChanged(index),
            ),
          ),
        ),
        SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final stacked = constraints.maxWidth < 1240;
            final controls = _InvoiceControlsPanel(
              tabIndex: tabIndex,
              invoiceDesign: invoiceDesign,
              documentDesign: documentDesign,
              creditDesign: creditDesign,
              purchaseOrderDesign: purchaseOrderDesign,
              pageOrientation: pageOrientation,
              pageSize: pageSize,
              fontSize: fontSize,
              logoSizeMode: logoSizeMode,
              logoSizeController: logoSizeController,
              primaryColorController: primaryColorController,
              secondaryColorController: secondaryColorController,
              backgroundColorController: backgroundColorController,
              neutralColorController: neutralColorController,
              primaryFont: primaryFont,
              secondaryFont: secondaryFont,
              showPageNumber: showPageNumber,
              onInvoiceDesignChanged: onInvoiceDesignChanged,
              onDocumentDesignChanged: onDocumentDesignChanged,
              onCreditDesignChanged: onCreditDesignChanged,
              onPurchaseOrderDesignChanged: onPurchaseOrderDesignChanged,
              onPageOrientationChanged: onPageOrientationChanged,
              onPageSizeChanged: onPageSizeChanged,
              onFontSizeChanged: onFontSizeChanged,
              onLogoSizeModeChanged: onLogoSizeModeChanged,
              onPrimaryFontChanged: onPrimaryFontChanged,
              onSecondaryFontChanged: onSecondaryFontChanged,
              onShowPageNumberChanged: onShowPageNumberChanged,
              isSaving: isSaving,
              onColorApplied: onColorApplied,
              onReset: onReset,
              onSave: onSave,
            );
            final preview = _InvoicePreviewPanel(
              estimate: previewEstimate,
              customer: previewCustomer,
              details: previewDetails,
              company: previewCompany,
            );

            if (stacked) {
              final previewHeight = constraints.maxWidth < 640 ? 520.0 : 640.0;
              return Column(
                children: [
                  controls,
                  SizedBox(height: 14),
                  SizedBox(height: previewHeight, child: preview),
                ],
              );
            }

            final controlsWidth = constraints.maxWidth >= 1400 ? 560.0 : 500.0;
            final previewHeight = constraints.maxWidth >= 1400 ? 900.0 : 780.0;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: controlsWidth, child: controls),
                SizedBox(width: 16),
                Expanded(
                  child: SizedBox(height: previewHeight, child: preview),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

SalesDocument _buildFakePreviewEstimate() {
  final now = DateTime(2026, 4, 1, 10, 30);
  return SalesDocument(
    id: 'preview-invoice',
    kind: DocumentKind.invoice,
    number: 'INV-1042',
    customerId: 'preview-client',
    issueDate: now,
    dueDate: now.add(const Duration(days: 30)),
    paymentTerms: PaymentTerms.net30,
    poNumber: 'PO-55821',
    taxRateName: 'Austin, TX',
    taxPercent: 8.25,
    subtotal: 2459.94,
    discountTotal: 0,
    taxableSubtotal: 419.88,
    taxTotal: 34.64,
    total: 2494.58,
    notes:
        'Thank you for your business! Please include the invoice number '
        'with your payment.',
    privateNotes: 'Internal sample text.',
    terms:
        '1. Payment due within 30 days (Net 30).\n'
        '2. Make checks payable to Velo Home Services LLC.\n'
        '3. Workmanship warranty: 12 months.',
    footer: 'Sample invoice used to preview your document design.',
    status: DocumentStatus.sent,
    userId: 'preview-user',
    companyId: 'preview-company',
    createdAt: now,
    updatedAt: now,
    balanceTotal: 2494.58,
  );
}

Customer _buildFakePreviewCustomer() {
  final now = DateTime.now();
  return Customer(
    id: 'preview-client',
    number: 'C-0001',
    name: 'Michael Chen',
    company: 'Lone Star Property Management',
    contact: 'Michael Chen',
    phone: '(512) 555-0188',
    email: 'ap@lonestarpm.example.com',
    street: '9800 N Lamar Blvd',
    apartmentSuite: 'Suite 300',
    city: 'Austin',
    stateProvince: 'TX',
    postalCode: '78753',
    notes: '',
    active: true,
    createdAt: now,
    updatedAt: now,
  );
}

List<DocumentLine> _buildFakePreviewDetails() {
  final now = DateTime.now();
  DocumentLine line(
    int order,
    String concept,
    String description,
    double price,
    String unit,
    double qty, {
    bool taxable = true,
  }) {
    return DocumentLine(
      id: 'preview-line-$order',
      documentId: 'preview-invoice',
      productId: 'preview-prod-$order',
      concept: concept,
      description: description,
      unitPrice: price,
      unit: unit,
      quantity: qty,
      taxable: taxable,
      amount: price * qty,
      order: order,
      createdAt: now,
      updatedAt: now,
    );
  }

  return <DocumentLine>[
    line(
      1,
      'Licensed electrician',
      'Hourly labor',
      125,
      'hr',
      8,
      taxable: false,
    ),
    line(
      2,
      'LED recessed light 6"',
      'Dimmable, 3000K, IC rated',
      34.99,
      'ea',
      12,
    ),
    line(
      3,
      'Trip / service call',
      'Flat fee within city limits',
      65,
      'ea',
      1,
      taxable: false,
    ),
    line(
      4,
      'Drywall repair',
      'Patch, tape and texture',
      850,
      'ea',
      1,
      taxable: false,
    ),
  ];
}

class _InvoiceControlsPanel extends StatelessWidget {
  _InvoiceControlsPanel({
    required this.tabIndex,
    required this.invoiceDesign,
    required this.documentDesign,
    required this.creditDesign,
    required this.purchaseOrderDesign,
    required this.pageOrientation,
    required this.pageSize,
    required this.fontSize,
    required this.logoSizeMode,
    required this.logoSizeController,
    required this.primaryColorController,
    required this.secondaryColorController,
    required this.backgroundColorController,
    required this.neutralColorController,
    required this.primaryFont,
    required this.secondaryFont,
    required this.showPageNumber,
    required this.onInvoiceDesignChanged,
    required this.onDocumentDesignChanged,
    required this.onCreditDesignChanged,
    required this.onPurchaseOrderDesignChanged,
    required this.onPageOrientationChanged,
    required this.onPageSizeChanged,
    required this.onFontSizeChanged,
    required this.onLogoSizeModeChanged,
    required this.onPrimaryFontChanged,
    required this.onSecondaryFontChanged,
    required this.onShowPageNumberChanged,
    required this.isSaving,
    required this.onColorApplied,
    required this.onReset,
    required this.onSave,
  });

  final int tabIndex;
  final String invoiceDesign;
  final String documentDesign;
  final String creditDesign;
  final String purchaseOrderDesign;
  final String pageOrientation;
  final String pageSize;
  final String fontSize;
  final String logoSizeMode;
  final TextEditingController logoSizeController;
  final TextEditingController primaryColorController;
  final TextEditingController secondaryColorController;
  final TextEditingController backgroundColorController;
  final TextEditingController neutralColorController;
  final String primaryFont;
  final String secondaryFont;
  final bool showPageNumber;
  final ValueChanged<String> onInvoiceDesignChanged;
  final ValueChanged<String> onDocumentDesignChanged;
  final ValueChanged<String> onCreditDesignChanged;
  final ValueChanged<String> onPurchaseOrderDesignChanged;
  final ValueChanged<String> onPageOrientationChanged;
  final ValueChanged<String> onPageSizeChanged;
  final ValueChanged<String> onFontSizeChanged;
  final ValueChanged<String> onLogoSizeModeChanged;
  final ValueChanged<String> onPrimaryFontChanged;
  final ValueChanged<String> onSecondaryFontChanged;
  final ValueChanged<bool> onShowPageNumberChanged;
  final bool isSaving;
  final Future<void> Function() onColorApplied;
  final VoidCallback onReset;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    if (tabIndex == 1) {
      return _FormShellCard(
        title: 'Customer',
        child: Column(
          children: [
            _DesignToggleRow(
              label: 'Show customer summary',
              value: true,
              enabled: true,
            ),
          ],
        ),
      );
    }

    return _FormShellCard(
      title: 'General Settings',
      child: Column(
        children: [
          _DesignSelectRow(
            label: 'Document design',
            value: documentDesign,
            options: const [
              'corporate',
              'industrial',
              'minimal',
              'featured',
              'editorial',
            ],
            optionLabelBuilder: _documentDesignLabel,
            onChanged: onDocumentDesignChanged,
          ),
          _DesignSelectRow(
            label: 'Page orientation',
            value: pageOrientation,
            options: const ['portrait', 'landscape'],
            optionLabelBuilder: (v) =>
                v == 'landscape' ? 'Landscape' : 'Portrait',
            onChanged: onPageOrientationChanged,
          ),
          _DesignSelectRow(
            label: 'Page size',
            value: pageSize,
            options: const ['Letter', 'Legal', 'Tabloid', 'A4'],
            optionLabelBuilder: (v) => switch (v) {
              'Letter' => 'Letter (8.5 × 11 in)',
              'Legal' => 'Legal (8.5 × 14 in)',
              'Tabloid' => 'Tabloid (11 × 17 in)',
              _ => 'A4 (international)',
            },
            onChanged: onPageSizeChanged,
          ),
          _DesignSelectRow(
            label: 'Font size',
            value: fontSize,
            options: const [
              '10',
              '11',
              '12',
              '13',
              '14',
              '16',
              '18',
              '20',
              '24',
            ],
            onChanged: onFontSizeChanged,
          ),
          _DesignDoubleInputRow(
            label: 'Logo size',
            leftValue: logoSizeMode,
            leftOptions: const ['percent', 'px'],
            rightController: logoSizeController,
            onLeftChanged: onLogoSizeModeChanged,
          ),
          _DesignDivider(),
          _DesignSelectRow(
            label: 'Primary font',
            value: primaryFont,
            options: const [
              'Arimo',
              'Montserrat',
              'Lora',
              'Poppins',
              'Playfair Display',
              'Merriweather',
              'Open Sans',
            ],
            onChanged: onPrimaryFontChanged,
          ),
          _DesignColorRow(
            label: 'Primary color',
            controller: primaryColorController,
            onApplied: onColorApplied,
          ),
          _DesignColorRow(
            label: 'Background color',
            controller: backgroundColorController,
            onApplied: onColorApplied,
          ),
          _DesignDivider(),
          _DesignSelectRow(
            label: 'Secondary font',
            value: secondaryFont,
            options: const [
              'Arimo',
              'Montserrat',
              'Lora',
              'Poppins',
              'Playfair Display',
              'Merriweather',
              'Open Sans',
            ],
            onChanged: onSecondaryFontChanged,
          ),
          _DesignColorRow(
            label: 'Secondary color',
            controller: secondaryColorController,
            onApplied: onColorApplied,
          ),
          _DesignColorRow(
            label: 'Neutral color',
            controller: neutralColorController,
            onApplied: onColorApplied,
          ),
          _DesignDivider(),
          _DesignToggleRow(
            label: 'Page numbering',
            value: showPageNumber,
            onChanged: onShowPageNumberChanged,
          ),
          Padding(
            padding: EdgeInsets.only(top: 6),
            child: Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: isSaving ? null : onReset,
                    icon: Icon(Icons.restart_alt_rounded, size: 18),
                    label: Text('Reset styles'),
                  ),
                  FilledButton(
                    onPressed: isSaving ? null : onSave,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.textPrimary,
                      foregroundColor: AppColors.white,
                      padding: EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 16,
                      ),
                    ),
                    child: Text(
                      isSaving
                          ? trText('Saving...')
                          : trText('Save document design'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InvoicePreviewPanel extends StatefulWidget {
  _InvoicePreviewPanel({
    required this.company,
    required this.estimate,
    required this.customer,
    required this.details,
  });

  final CompanyProfile company;
  final SalesDocument estimate;
  final Customer customer;
  final List<DocumentLine> details;

  @override
  State<_InvoicePreviewPanel> createState() => _InvoicePreviewPanelState();
}

class _InvoicePreviewPanelState extends State<_InvoicePreviewPanel> {
  static const Duration _previewDebounceDuration = Duration(milliseconds: 260);
  static const Duration _designSwitchDebounceDuration = Duration(
    milliseconds: 90,
  );
  Future<Uint8List>? _pdfFuture;
  Uint8List? _lastRenderedPdfBytes;
  String? _previewSignature;
  Timer? _previewDebounce;
  bool _isDesignSwitching = false;
  bool _isGeneratingPreview = false;
  String? _queuedPreviewSignature;
  SalesDocument? _queuedPreviewEstimate;
  bool _queuedDesignSwitched = false;

  @override
  void initState() {
    super.initState();
    _refreshPreview(force: true);
  }

  @override
  void didUpdateWidget(covariant _InvoicePreviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final designChanged =
        oldWidget.company.selectedTheme != widget.company.selectedTheme;
    _refreshPreview(designSwitched: designChanged);
  }

  @override
  void dispose() {
    _previewDebounce?.cancel();
    super.dispose();
  }

  void _refreshPreview({bool force = false, bool designSwitched = false}) {
    final estimate = widget.estimate;

    final signature = [
      estimate.id,
      estimate.updatedAt.microsecondsSinceEpoch,
      widget.company.selectedTheme,
      widget.company.documentPageOrientation,
      widget.company.documentPageSize,
      widget.company.documentFontSize,
      widget.company.documentLogoSizeValue,
      widget.company.documentPrimaryFont,
      widget.company.documentSecondaryFont,
      widget.company.documentEmbedAttachments,
      widget.company.documentShowPageNumber,
      widget.company.primaryColor,
      widget.company.secondaryColor,
      widget.company.backgroundColor,
      widget.company.neutralColor,
      estimate.paidTotal.toStringAsFixed(2),
      estimate.balanceTotal.toStringAsFixed(2),
      widget.customer.name,
      widget.customer.address,
      widget.details.length,
      widget.details
          .fold<double>(0, (sum, item) => sum + item.amount)
          .toStringAsFixed(2),
    ].join('|');

    if (!force && signature == _previewSignature) return;

    if (designSwitched && mounted && !_isDesignSwitching) {
      setState(() => _isDesignSwitching = true);
    }

    _previewDebounce?.cancel();
    final debounceDuration = force
        ? const Duration(milliseconds: 16)
        : (designSwitched
              ? _designSwitchDebounceDuration
              : _previewDebounceDuration);
    _previewDebounce = Timer(debounceDuration, () {
      if (!mounted) return;
      _applyPreview(signature, estimate, designSwitched: designSwitched);
    });
  }

  void _applyPreview(
    String signature,
    SalesDocument estimate, {
    bool designSwitched = false,
  }) {
    if (_isGeneratingPreview) {
      _queuedPreviewSignature = signature;
      _queuedPreviewEstimate = estimate;
      _queuedDesignSwitched = designSwitched;
      return;
    }

    _isGeneratingPreview = true;
    final future =
        EstimatePdfService.generate(
          estimate,
          useCache: true,
          fastPreview: true,
          companyOverride: widget.company,
          customerOverride: widget.customer,
          detailsOverride: widget.details,
        ).timeout(
          const Duration(seconds: 25),
          onTimeout: () => throw TimeoutException(
            'Generating the PDF took too long. Try again.',
          ),
        );

    setState(() {
      _previewSignature = signature;
      _pdfFuture = future;
      _isDesignSwitching = designSwitched;
    });

    future.whenComplete(() {
      _isGeneratingPreview = false;
      if (!mounted) return;

      final queuedSignature = _queuedPreviewSignature;
      final queuedEstimate = _queuedPreviewEstimate;
      final queuedDesignSwitched = _queuedDesignSwitched;
      _queuedPreviewSignature = null;
      _queuedPreviewEstimate = null;
      _queuedDesignSwitched = false;

      if (queuedSignature != null && queuedEstimate != null) {
        _applyPreview(
          queuedSignature,
          queuedEstimate,
          designSwitched: queuedDesignSwitched,
        );
        return;
      }

      if (_previewSignature == signature && _isDesignSwitching) {
        setState(() => _isDesignSwitching = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final future = _pdfFuture;
    if (future == null) {
      return Center(
        child: SizedBox(
          width: 36,
          height: 36,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: FutureBuilder<Uint8List>(
        future: future,
        builder: (context, snapshot) {
          final hasFreshData = snapshot.hasData;
          if (hasFreshData) {
            _lastRenderedPdfBytes = snapshot.data!;
          }
          final previewBytes = hasFreshData
              ? snapshot.data!
              : _lastRenderedPdfBytes;
          final isLoading =
              _isDesignSwitching ||
              snapshot.connectionState != ConnectionState.done;

          if (snapshot.hasError && previewBytes == null) {
            return ErrorStateWidget(
              message: buildActionErrorMessage(
                snapshot.error ?? 'Could not generate the PDF.',
                'Could not generate the preview.',
              ),
              onRetry: () => _refreshPreview(force: true),
            );
          }
          if (previewBytes == null) {
            return Center(
              child: SizedBox(
                width: 36,
                height: 36,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
            );
          }
          final previewDpi = MediaQuery.of(context).devicePixelRatio >= 2
              ? 112.0
              : 96.0;
          return Stack(
            children: [
              PdfPreview.builder(
                build: (_) async => previewBytes,
                pages: const [0],
                dpi: previewDpi,
                pagesBuilder: (context, pages) {
                  return ListView(
                    padding: EdgeInsets.fromLTRB(8, 6, 8, 12),
                    children: [
                      for (final page in pages)
                        Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: 780),
                            child: Container(
                              margin: EdgeInsets.only(bottom: 12),
                              decoration: BoxDecoration(
                                color: AppColors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppColors.border),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x22000000),
                                    blurRadius: 8,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: AspectRatio(
                                aspectRatio: page.aspectRatio,
                                child: Image(
                                  image: page.image,
                                  fit: BoxFit.contain,
                                  filterQuality: FilterQuality.medium,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
                canChangePageFormat: false,
                canChangeOrientation: false,
                allowSharing: false,
                allowPrinting: false,
                useActions: false,
                maxPageWidth: 800,
                padding: EdgeInsets.zero,
                pdfFileName: '${widget.estimate.folio}.pdf',
              ),
              if (isLoading)
                Positioned(
                  top: 12,
                  right: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.white.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(10),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _TaxSettingsSection extends ConsumerStatefulWidget {
  _TaxSettingsSection({super.key, required this.company});

  final CompanyProfile company;

  @override
  ConsumerState<_TaxSettingsSection> createState() =>
      _TaxSettingsSectionState();
}

class _TaxSettingsSectionState extends ConsumerState<_TaxSettingsSection> {
  final List<_TaxRateDraft> _drafts = [];
  String _defaultRateId = '';
  bool _shippingTaxable = false;
  final Set<String> _nexus = <String>{};
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final taxes = widget.company.taxes;
    for (final rate in taxes.rates) {
      _drafts.add(_TaxRateDraft.fromRate(rate));
    }
    _defaultRateId = taxes.defaultRate;
    _shippingTaxable = taxes.shippingTaxable;
    _nexus.addAll(taxes.nexusStates);
    if (_nexus.isEmpty && widget.company.stateProvince.trim().isNotEmpty) {
      _nexus.add(widget.company.stateProvince.trim().toUpperCase());
    }
  }

  @override
  void dispose() {
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  Future<void> _addDraft() async {
    // Free: one sales tax rate (a single combined rate is still exact).
    final original = widget.company.taxes.rates.length;
    final allowed = original > PlanLimits.freeTaxRates
        ? original
        : PlanLimits.freeTaxRates;
    if (_drafts.length >= allowed &&
        !await requirePro(context, ref, ProFeature.multipleTaxRates)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      final draft = _TaxRateDraft(
        id: generateUuidV4(),
        state: widget.company.stateProvince.trim().toUpperCase(),
      );
      draft.components.add(_TaxComponentDraft(name: 'State'));
      _drafts.add(draft);
      if (_defaultRateId.isEmpty) _defaultRateId = draft.id;
    });
  }

  void _removeDraft(_TaxRateDraft draft) {
    setState(() {
      _drafts.remove(draft);
      if (_defaultRateId == draft.id) {
        _defaultRateId = _drafts.isEmpty ? '' : _drafts.first.id;
      }
    });
    draft.dispose();
  }

  Future<void> _save() async {
    final rates = <CompanyTaxRate>[];
    final names = <String>{};
    for (final d in _drafts) {
      final name = d.name.text.trim();
      if (name.isEmpty) {
        ToastHelper.showWarning(context, 'Every tax rate needs a name.');
        return;
      }
      if (!names.add(name.toLowerCase())) {
        ToastHelper.showWarning(
          context,
          'Two tax rates cannot have the same name.',
        );
        return;
      }
      final components = <TaxComponent>[];
      for (final c in d.components) {
        final percent = double.tryParse(c.percent.text.trim());
        if (percent == null || percent < 0 || percent > 20) {
          ToastHelper.showWarning(
            context,
            'Enter a valid percentage (0–20) for every component of "$name".',
          );
          return;
        }
        components.add(
          TaxComponent(
            name: c.name.text.trim().isEmpty ? 'Tax' : c.name.text.trim(),
            percent: percent,
          ),
        );
      }
      if (components.isEmpty) {
        ToastHelper.showWarning(context, '"$name" needs at least one rate.');
        return;
      }
      final total = components.fold<double>(0, (s, c) => s + c.percent);
      rates.add(
        CompanyTaxRate(
          id: d.id,
          name: name,
          percent: double.parse(total.toStringAsFixed(4)),
          state: d.state,
          components: components,
        ),
      );
    }
    setState(() => _isSaving = true);
    try {
      await ref
          .read(settingsRepositoryProvider)
          .updateCompany(
            widget.company.copyWith(
              taxes: TaxSettings(
                rates: rates,
                defaultRate: rates.any((r) => r.id == _defaultRateId)
                    ? _defaultRateId
                    : (rates.isEmpty ? '' : rates.first.id),
                shippingTaxable: _shippingTaxable,
                nexusStates: _nexus.toList()..sort(),
              ),
            ),
          );
      EstimatePdfService.invalidateCompanyCache();
      ref.invalidate(companyProfileControllerProvider);
      if (!mounted) return;
      ToastHelper.show(context, 'Sales tax settings saved.');
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not save the tax settings.'),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final noTaxState = _nexus.where(noStatewideSalesTaxStates.contains);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FormShellCard(
          title: 'Sales tax',
          icon: Icons.percent_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add the combined rate for each place you collect tax (state + county + city + special district). Lines marked taxable on an estimate or invoice are taxed at the rate you choose; exempt customers are never charged.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              if (_drafts.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'No tax rates yet. Add your first sales tax rate to use it on estimates and invoices.',
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                ),
              for (final draft in _drafts)
                _TaxRateEditorCard(
                  key: draft.key,
                  draft: draft,
                  isDefault: draft.id == _defaultRateId,
                  onMakeDefault: () =>
                      setState(() => _defaultRateId = draft.id),
                  onChanged: () => setState(() {}),
                  onRemove: () => _removeDraft(draft),
                ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _addDraft,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add tax rate'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _FormShellCard(
          title: 'Where you collect',
          icon: Icons.map_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'States where you have sales tax nexus (a physical presence, or sales above the state\'s economic threshold — commonly \$100,000 a year). You must register and hold a permit before collecting.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in usStates)
                    FilterChip(
                      label: Text(s.code),
                      tooltip: s.name,
                      selected: _nexus.contains(s.code),
                      onSelected: (v) => setState(() {
                        if (v) {
                          _nexus.add(s.code);
                        } else {
                          _nexus.remove(s.code);
                        }
                      }),
                    ),
                ],
              ),
              if (noTaxState.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '${noTaxState.join(', ')} ${noTaxState.length == 1 ? 'has' : 'have'} no statewide sales tax (local taxes may still apply, e.g. in Alaska).',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Shipping is taxable by default',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'Many states tax delivery charges when the goods are taxable. You can override this per document.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _shippingTaxable,
                    onChanged: (v) => setState(() => _shippingTaxable = v),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'InvoiceVelo calculates tax from the rates you enter; it does not look up rates by address. Verify rates with your state revenue department or a CPA.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
              _SettingsActionBar(
                label: 'Save sales tax settings',
                isSaving: _isSaving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TaxComponentDraft {
  _TaxComponentDraft({String name = '', double? percent})
    : name = TextEditingController(text: name),
      percent = TextEditingController(
        text: percent == null ? '' : _trimPercent(percent),
      );

  final Key key = UniqueKey();
  final TextEditingController name;
  final TextEditingController percent;

  void dispose() {
    name.dispose();
    percent.dispose();
  }
}

String _trimPercent(double value) => value
    .toStringAsFixed(4)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');

class _TaxRateDraft {
  _TaxRateDraft({required this.id, String name = '', this.state = ''})
    : name = TextEditingController(text: name);

  factory _TaxRateDraft.fromRate(CompanyTaxRate rate) {
    final draft = _TaxRateDraft(
      id: rate.id,
      name: rate.name,
      state: rate.state,
    );
    if (rate.components.isEmpty) {
      draft.components.add(
        _TaxComponentDraft(name: 'Combined', percent: rate.percent),
      );
    } else {
      for (final c in rate.components) {
        draft.components.add(
          _TaxComponentDraft(name: c.name, percent: c.percent),
        );
      }
    }
    return draft;
  }

  final Key key = UniqueKey();
  final String id;
  final TextEditingController name;
  String state;
  final List<_TaxComponentDraft> components = [];

  double get total => components.fold<double>(
    0,
    (s, c) => s + (double.tryParse(c.percent.text.trim()) ?? 0),
  );

  void dispose() {
    name.dispose();
    for (final c in components) {
      c.dispose();
    }
  }
}

class _TaxRateEditorCard extends StatelessWidget {
  const _TaxRateEditorCard({
    required this.draft,
    required this.isDefault,
    required this.onMakeDefault,
    required this.onChanged,
    required this.onRemove,
    super.key,
  });

  final _TaxRateDraft draft;
  final bool isDefault;
  final VoidCallback onMakeDefault;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDefault ? AppColors.primary : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: draft.name,
                  onChanged: (_) => onChanged(),
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    hintText: 'e.g. Austin, TX',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 110,
                child: AppSearchableDropdown<String>(
                  value: usStates.any((s) => s.code == draft.state)
                      ? draft.state
                      : null,
                  options: [for (final s in usStates) s.code],
                  labelOf: usStateName,
                  subtitleOf: (code) => code,
                  selectedLabelOf: (code) => code,
                  hint: 'State',
                  searchHint: 'Search states…',
                  onChanged: (v) {
                    draft.state = v;
                    onChanged();
                  },
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${_trimPercent(draft.total)}%',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              IconButton(
                tooltip: 'Remove rate',
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final c in draft.components)
            Padding(
              key: c.key,
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: c.name,
                      decoration: const InputDecoration(
                        hintText: 'State, County, City, Transit…',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: c.percent,
                      onChanged: (_) => onChanged(),
                      textAlign: TextAlign.end,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      decoration: const InputDecoration(
                        suffixText: '%',
                        isDense: true,
                        hintText: '0.00',
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove component',
                    onPressed: draft.components.length <= 1
                        ? null
                        : () {
                            draft.components.remove(c);
                            c.dispose();
                            onChanged();
                          },
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              TextButton.icon(
                onPressed: () {
                  final next = switch (draft.components.length) {
                    1 => 'County',
                    2 => 'City',
                    _ => 'Special district',
                  };
                  draft.components.add(_TaxComponentDraft(name: next));
                  onChanged();
                },
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add component'),
              ),
              const Spacer(),
              if (isDefault)
                Chip(
                  label: const Text('Default'),
                  avatar: Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                )
              else
                TextButton(
                  onPressed: onMakeDefault,
                  child: const Text('Make default'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConfigSectionTitle extends StatelessWidget {
  _ConfigSectionTitle({required this.title, this.icon});

  final String title;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    if (icon == null) {
      return Text(
        trText(title),
        style: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      );
    }

    return Row(
      children: [
        Icon(icon, size: 18, color: AppColors.textPrimary),
        SizedBox(width: 10),
        Flexible(
          child: Text(
            trText(title),
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _AccountMetricCard extends StatelessWidget {
  _AccountMetricCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.textPrimary),
          SizedBox(height: 12),
          Text(
            trText(label),
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 6),
          Text(
            value.trim().isEmpty ? '-' : value,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountDetailLine extends StatelessWidget {
  _AccountDetailLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(icon, size: 16, color: AppColors.textSecondary),
          ),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trText(label),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  value.trim().isEmpty ? '-' : value,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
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

class _DangerActionCard extends StatelessWidget {
  _DangerActionCard({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      hoverDuration: const Duration(milliseconds: 240),
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: AppColors.softShadow,
        ),
        child: Row(
          children: [
            Icon(icon, color: AppColors.error, size: 32),
            SizedBox(width: 16),
            Text(
              trText(label),
              style: TextStyle(
                color: AppColors.error,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FormShellCard extends StatelessWidget {
  _FormShellCard({required this.title, required this.child, this.icon});

  final String title;
  final Widget child;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final helpText = resolveContainerHelpText(title);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.container,
        borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _ConfigSectionTitle(title: title, icon: icon),
                ),
                if (helpText != null) ...[
                  SizedBox(width: 10),
                  ContainerHelpTooltip(message: helpText),
                ],
              ],
            ),
          ),
          Container(height: 1, color: AppColors.border),
          Padding(padding: EdgeInsets.all(20), child: child),
        ],
      ),
    );
  }
}

class _EditableFieldRow extends StatelessWidget {
  _EditableFieldRow({
    required this.label,
    required this.controller,
    this.keyboardType,
    this.maxLines = 1,
    this.hintText,
    this.inputFormatters,
  });

  final String label;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final int maxLines;
  final String? hintText;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked = constraints.maxWidth < 760;
          final input = TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            maxLines: maxLines,
            minLines: maxLines > 1 ? maxLines : 1,
            inputFormatters: inputFormatters,
            decoration: InputDecoration(hintText: hintText),
          );

          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trText(label),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 8),
                input,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 190,
                child: Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: Text(
                    trText(label),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              Expanded(child: input),
            ],
          );
        },
      ),
    );
  }
}

class _RichEditableFieldRow extends StatelessWidget {
  _RichEditableFieldRow({
    required this.label,
    required this.controller,
    required this.placeholder,
  });

  final String label;
  final quill.QuillController controller;
  final String placeholder;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked = constraints.maxWidth < 760;
          final input = AppRichTextEditor(
            controller: controller,
            placeholder: placeholder,
            editorHeight: 220,
          );

          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trText(label),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 8),
                input,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 190,
                child: Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: Text(
                    trText(label),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              Expanded(child: input),
            ],
          );
        },
      ),
    );
  }
}

class _SelectableFieldRow extends StatelessWidget {
  _SelectableFieldRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<({String value, String label})> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked = constraints.maxWidth < 760;
          final input = DropdownButtonFormField<String>(
            initialValue: value,
            isExpanded: true,
            menuMaxHeight: 320,
            borderRadius: appMenuBorderRadius,
            dropdownColor: AppColors.muted,
            elevation: 0,
            icon: appDropdownIcon,
            style: appDropdownTextStyle,
            decoration: appDropdownDecoration(),
            items: options
                .map(
                  (option) => DropdownMenuItem<String>(
                    value: option.value,
                    child: Text(
                      trText(option.label),
                      overflow: TextOverflow.ellipsis,
                      style: appDropdownTextStyle,
                    ),
                  ),
                )
                .toList(),
            onChanged: (newValue) {
              if (newValue == null) return;
              onChanged(newValue);
            },
          );

          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trText(label),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 8),
                input,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 190,
                child: Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: Text(
                    trText(label),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              Expanded(child: input),
            ],
          );
        },
      ),
    );
  }
}

class _SettingsActionBar extends StatelessWidget {
  _SettingsActionBar({
    required this.label,
    required this.isSaving,
    required this.onPressed,
  });

  final String label;
  final bool isSaving;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: 6),
      child: Align(
        alignment: Alignment.centerRight,
        child: FilledButton(
          onPressed: isSaving ? null : onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.textPrimary,
            foregroundColor: AppColors.white,
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          ),
          child: Text(isSaving ? trText('Saving...') : trText(label)),
        ),
      ),
    );
  }
}

String _documentDesignLabel(String option) {
  switch (option.trim().toLowerCase()) {
    case 'corporate':
      return 'Corporate';
    case 'industrial':
      return 'Industrial';
    case 'minimal':
      return 'Minimal';
    case 'featured':
      return 'Featured';
    case 'editorial':
      return 'Editorial';
    default:
      return option;
  }
}

String _normalizeDocumentDesignOption(String option) {
  switch (option.trim().toLowerCase()) {
    case 'corporativo':
    case 'corporate':
      return 'corporate';
    case 'industrial':
      return 'industrial';
    case 'minimalista':
    case 'minimal':
      return 'minimal';
    case 'destacado':
    case 'featured':
    case 'highlight':
      return 'featured';
    case 'editorial':
      return 'editorial';
    default:
      return 'corporate';
  }
}

class _DesignSelectRow extends StatelessWidget {
  _DesignSelectRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.optionLabelBuilder,
  });

  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;
  final String Function(String option)? optionLabelBuilder;

  @override
  Widget build(BuildContext context) {
    final resolvedValue = options.contains(value) ? value : options.first;
    return Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 190,
            child: Text(
              trText(label),
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: DropdownButtonFormField<String>(
              key: ValueKey('$label|$resolvedValue'),
              initialValue: resolvedValue,
              isExpanded: true,
              menuMaxHeight: 320,
              borderRadius: appMenuBorderRadius,
              dropdownColor: AppColors.muted,
              elevation: 0,
              icon: appDropdownIcon,
              style: appDropdownTextStyle,
              decoration: appDropdownDecoration(),
              items: options
                  .map(
                    (option) => DropdownMenuItem<String>(
                      value: option,
                      child: Text(
                        trText(optionLabelBuilder?.call(option) ?? option),
                        overflow: TextOverflow.ellipsis,
                        style: appDropdownTextStyle,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (newValue) {
                if (newValue == null) return;
                onChanged(newValue);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DesignDoubleInputRow extends StatelessWidget {
  _DesignDoubleInputRow({
    required this.label,
    required this.leftValue,
    required this.leftOptions,
    required this.rightController,
    required this.onLeftChanged,
  });

  final String label;
  final String leftValue;
  final List<String> leftOptions;
  final TextEditingController rightController;
  final ValueChanged<String> onLeftChanged;

  @override
  Widget build(BuildContext context) {
    final resolvedLeftValue = leftOptions.contains(leftValue)
        ? leftValue
        : leftOptions.first;
    return Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 190,
            child: Text(
              trText(label),
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Row(
              children: [
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('$label|$resolvedLeftValue'),
                    initialValue: resolvedLeftValue,
                    isExpanded: true,
                    menuMaxHeight: 320,
                    borderRadius: appMenuBorderRadius,
                    dropdownColor: AppColors.muted,
                    elevation: 0,
                    icon: appDropdownIcon,
                    style: appDropdownTextStyle,
                    decoration: appDropdownDecoration(),
                    items: leftOptions
                        .map(
                          (option) => DropdownMenuItem<String>(
                            value: option,
                            child: Text(
                              option == 'percent'
                                  ? '% of page'
                                  : option == 'px'
                                  ? 'Points'
                                  : option,
                              overflow: TextOverflow.ellipsis,
                              style: appDropdownTextStyle,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (newValue) {
                      if (newValue == null) return;
                      onLeftChanged(newValue);
                    },
                  ),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: rightController,
                    keyboardType: TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: const [
                      NumericTextInputFormatter(maxDecimalDigits: 2),
                    ],
                    decoration: InputDecoration(hintText: '24'),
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

class _DesignColorRow extends StatelessWidget {
  _DesignColorRow({
    required this.label,
    required this.controller,
    required this.onApplied,
  });

  final String label;
  final TextEditingController controller;
  final Future<void> Function() onApplied;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          SizedBox(
            width: 190,
            child: Text(
              trText(label),
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              hoverDuration: const Duration(milliseconds: 240),
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                final nextValue = await showAppDialog<String>(
                  context: context,
                  builder: (_) => _DesignColorDialog(
                    label: label,
                    initialValue: controller.text,
                  ),
                );
                if (nextValue == null) return;
                assignControllerText(controller, nextValue);
                await onApplied();
              },
              child: IgnorePointer(
                child: TextFormField(
                  controller: controller,
                  readOnly: true,
                  decoration: InputDecoration(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    prefixIconConstraints: BoxConstraints(
                      minWidth: 52,
                      maxWidth: 52,
                    ),
                    suffixIcon: Icon(
                      Icons.edit_rounded,
                      color: AppColors.textSecondary,
                    ),
                    suffixIconConstraints: BoxConstraints(
                      minWidth: 40,
                      maxWidth: 40,
                    ),
                    prefixIcon: Align(
                      alignment: Alignment.center,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: _hexToColor(
                            controller.text,
                            fallback: AppColors.textPrimary,
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DesignColorDialog extends StatefulWidget {
  _DesignColorDialog({required this.label, required this.initialValue});

  final String label;
  final String initialValue;

  @override
  State<_DesignColorDialog> createState() => _DesignColorDialogState();
}

class _DesignColorDialogState extends State<_DesignColorDialog> {
  late final TextEditingController _controller;
  late Color _pickerColor;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initialValue.replaceAll('#', '').trim(),
    );
    _pickerColor = _hexToColor(
      _controller.text,
      fallback: AppColors.textPrimary,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final previewColor = _pickerColor;
    return AlertDialog(
      title: Text(trText(widget.label)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            height: 64,
            decoration: BoxDecoration(
              color: previewColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
          ),
          SizedBox(height: 12),
          Text(
            trText('Pick a color'),
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
          SizedBox(height: 8),
          ColorPicker(
            pickerColor: _pickerColor,
            onColorChanged: (nextColor) {
              _pickerColor = nextColor;
              assignControllerText(_controller, _colorToHex(nextColor));
              setState(() {});
            },
            enableAlpha: false,
            displayThumbColor: true,
            portraitOnly: true,
            pickerAreaHeightPercent: 0.72,
            labelTypes: const [],
          ),
          SizedBox(height: 8),
          TextField(
            controller: _controller,
            onChanged: (value) {
              final parsed = _hexToColor(value, fallback: _pickerColor);
              _pickerColor = parsed;
              setState(() {});
            },
            decoration: InputDecoration(
              labelText: trText('Color HEX'),
              prefixText: '#',
              helperText: trText('Example: 3370FF'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(trText('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(
            context,
          ).pop(_controller.text.replaceAll('#', '').trim()),
          child: Text(trText('Apply')),
        ),
      ],
    );
  }
}

String _colorToHex(Color color) {
  final value = color.value.toRadixString(16).padLeft(8, '0');
  return value.substring(2).toUpperCase();
}

class _DesignToggleRow extends StatelessWidget {
  _DesignToggleRow({
    required this.label,
    required this.value,
    this.onChanged,
    this.helper,
    this.enabled = false,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? helper;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final interactive = onChanged != null || enabled;
    return Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 190,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trText(label),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (helper != null) ...[
                  SizedBox(height: 6),
                  Text(
                    trText(helper!),
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          AppSwitch(
            value: value,
            onChanged: interactive
                ? (newValue) => onChanged?.call(newValue)
                : null,
          ),
        ],
      ),
    );
  }
}

class _DesignDivider extends StatelessWidget {
  _DesignDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.symmetric(vertical: 10),
      height: 1,
      color: AppColors.border,
    );
  }
}

class _LogoPreviewCard extends StatelessWidget {
  _LogoPreviewCard({required this.background, required this.imagePath});

  final Color background;
  final String imagePath;

  @override
  Widget build(BuildContext context) {
    final hasImage = imagePath.trim().isNotEmpty;
    return Container(
      width: 250,
      height: 102,
      padding: EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: hasImage
          ? _OptionalAssetImage(
              imagePath: imagePath,
              height: 64,
              fit: BoxFit.contain,
            )
          : SizedBox.shrink(),
    );
  }
}

class _OptionalAssetImage extends StatelessWidget {
  _OptionalAssetImage({
    required this.imagePath,
    this.height,
    this.fit = BoxFit.contain,
  });

  final String imagePath;
  final double? height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final normalizedPath = imagePath.trim();
    if (normalizedPath.isEmpty) {
      return SizedBox.shrink();
    }

    final isAssetPath =
        normalizedPath.startsWith('assets/') ||
        (!normalizedPath.startsWith('http://') &&
            !normalizedPath.startsWith('https://') &&
            !normalizedPath.startsWith('data:') &&
            !normalizedPath.startsWith('blob:'));

    if (isAssetPath) {
      return Image.asset(
        normalizedPath,
        height: height,
        fit: fit,
        errorBuilder: (_, __, ___) => SizedBox.shrink(),
      );
    }

    return Image.network(
      normalizedPath,
      height: height,
      fit: fit,
      errorBuilder: (_, __, ___) => SizedBox.shrink(),
    );
  }
}

Color _hexToColor(String value, {required Color fallback}) {
  final normalized = value.replaceAll('#', '').trim();
  if (normalized.length != 6) return fallback;
  final parsed = int.tryParse('FF$normalized', radix: 16);
  if (parsed == null) return fallback;
  return Color(parsed);
}

class _CustomFieldRow extends StatelessWidget {
  const _CustomFieldRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      style: TextStyle(
        color: AppColors.textSecondary,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 760) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [text, const SizedBox(height: 8), child],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 190,
                child: Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: text,
                ),
              ),
              Expanded(child: child),
            ],
          );
        },
      ),
    );
  }
}
