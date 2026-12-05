import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/materials/application/materials_controller.dart';
import 'package:invoicevelo/features/products/application/products_controller.dart';
import 'package:invoicevelo/features/vendors/application/vendors_controller.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class _LocalizedChoice {
  const _LocalizedChoice({required this.canonical, required this.english});

  final String canonical;
  final String english;
}

const List<_LocalizedChoice> _materialTypeChoices = [
  _LocalizedChoice(canonical: 'Raw material', english: 'Raw material'),
  _LocalizedChoice(canonical: 'Base material', english: 'Base material'),
  _LocalizedChoice(
    canonical: 'Auxiliary material',
    english: 'Auxiliary material',
  ),
  _LocalizedChoice(canonical: 'Consumable', english: 'Consumable'),
  _LocalizedChoice(canonical: 'Packaging', english: 'Packaging'),
  _LocalizedChoice(canonical: 'Packing', english: 'Packing'),
  _LocalizedChoice(canonical: 'Component', english: 'Component'),
  _LocalizedChoice(canonical: 'Spare part', english: 'Spare part'),
  _LocalizedChoice(canonical: 'Chemical input', english: 'Chemical input'),
  _LocalizedChoice(canonical: 'Textile input', english: 'Textile input'),
  _LocalizedChoice(canonical: 'Electrical input', english: 'Electrical input'),
  _LocalizedChoice(canonical: 'Electronic input', english: 'Electronic input'),
  _LocalizedChoice(canonical: 'Metal input', english: 'Metal input'),
  _LocalizedChoice(canonical: 'Plastic input', english: 'Plastic input'),
  _LocalizedChoice(canonical: 'Wood input', english: 'Wood input'),
  _LocalizedChoice(canonical: 'Glass input', english: 'Glass input'),
  _LocalizedChoice(canonical: 'Adhesive', english: 'Adhesive'),
  _LocalizedChoice(canonical: 'Paint', english: 'Paint'),
  _LocalizedChoice(canonical: 'Coating', english: 'Coating'),
  _LocalizedChoice(canonical: 'Solvent', english: 'Solvent'),
  _LocalizedChoice(canonical: 'Lubricant', english: 'Lubricant'),
  _LocalizedChoice(canonical: 'Label', english: 'Label'),
  _LocalizedChoice(canonical: 'Accessory', english: 'Accessory'),
  _LocalizedChoice(canonical: 'Hardware', english: 'Hardware'),
  _LocalizedChoice(canonical: 'Fasteners', english: 'Fasteners'),
  _LocalizedChoice(canonical: 'Wiring', english: 'Wiring'),
  _LocalizedChoice(canonical: 'Insulation', english: 'Insulation'),
  _LocalizedChoice(canonical: 'Other', english: 'Other'),
];

const List<_LocalizedChoice> _materialUnitChoices = [
  _LocalizedChoice(canonical: 'piece', english: 'piece'),
  _LocalizedChoice(canonical: 'box', english: 'box'),
  _LocalizedChoice(canonical: 'package', english: 'package'),
  _LocalizedChoice(canonical: 'bag', english: 'bag'),
  _LocalizedChoice(canonical: 'roll', english: 'roll'),
  _LocalizedChoice(canonical: 'sheet', english: 'sheet'),
  _LocalizedChoice(canonical: 'large sheet', english: 'large sheet'),
  _LocalizedChoice(canonical: 'set', english: 'set'),
  _LocalizedChoice(canonical: 'kit', english: 'kit'),
  _LocalizedChoice(canonical: 'pair', english: 'pair'),
  _LocalizedChoice(canonical: 'dozen', english: 'dozen'),
  _LocalizedChoice(canonical: 'hundred', english: 'hundred'),
  _LocalizedChoice(canonical: 'thousand', english: 'thousand'),
  _LocalizedChoice(canonical: 'meter', english: 'meter'),
  _LocalizedChoice(canonical: 'centimeter', english: 'centimeter'),
  _LocalizedChoice(canonical: 'millimeter', english: 'millimeter'),
  _LocalizedChoice(canonical: 'kilometer', english: 'kilometer'),
  _LocalizedChoice(canonical: 'square meter', english: 'square meter'),
  _LocalizedChoice(canonical: 'cubic meter', english: 'cubic meter'),
  _LocalizedChoice(canonical: 'liter', english: 'liter'),
  _LocalizedChoice(canonical: 'milliliter', english: 'milliliter'),
  _LocalizedChoice(canonical: 'gallon', english: 'gallon'),
  _LocalizedChoice(canonical: 'kilogram', english: 'kilogram'),
  _LocalizedChoice(canonical: 'gram', english: 'gram'),
  _LocalizedChoice(canonical: 'milligram', english: 'milligram'),
  _LocalizedChoice(canonical: 'ton', english: 'ton'),
  _LocalizedChoice(canonical: 'ounce', english: 'ounce'),
  _LocalizedChoice(canonical: 'pound', english: 'pound'),
  _LocalizedChoice(canonical: 'yard', english: 'yard'),
  _LocalizedChoice(canonical: 'foot', english: 'foot'),
  _LocalizedChoice(canonical: 'inch', english: 'inch'),
  _LocalizedChoice(canonical: 'drum', english: 'drum'),
  _LocalizedChoice(canonical: 'pallet', english: 'pallet'),
  _LocalizedChoice(canonical: 'container', english: 'container'),
  _LocalizedChoice(canonical: 'can', english: 'can'),
  _LocalizedChoice(canonical: 'jar', english: 'jar'),
  _LocalizedChoice(canonical: 'tube', english: 'tube'),
  _LocalizedChoice(canonical: 'Other', english: 'Other'),
];

bool _matchesLocalizedChoice(String raw, _LocalizedChoice choice) {
  final normalized = raw.trim().toLowerCase();
  return normalized == choice.canonical.toLowerCase() ||
      normalized == choice.english.toLowerCase();
}

String? _matchLocalizedChoice(String? raw, List<_LocalizedChoice> choices) {
  if (raw == null || raw.trim().isEmpty) return null;
  for (final choice in choices) {
    if (_matchesLocalizedChoice(raw, choice)) {
      return choice.canonical;
    }
  }
  return null;
}

class MaterialsPage extends ConsumerStatefulWidget {
  MaterialsPage({super.key});

  @override
  ConsumerState<MaterialsPage> createState() => _MaterialsPageState();
}

class _MaterialsPageState extends ConsumerState<MaterialsPage> {
  bool _handledCreateRoute = false;
  final Set<String> _selectedMaterialIds = <String>{};
  String _typeFilter = 'All';
  String _activeFilter = 'All';

  @override
  Widget build(BuildContext context) {
    final materialsAsync = ref.watch(materialsControllerProvider);
    final shouldCreate =
        GoRouterState.of(context).uri.queryParameters['create'] == '1';

    if (!shouldCreate) {
      _handledCreateRoute = false;
    } else if (!_handledCreateRoute) {
      _handledCreateRoute = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await _openForm(context, null);
        if (mounted) {
          context.go(RoutePaths.materials);
        }
      });
    }

    return ListView(
      children: [
        PageHeader(
          title: 'Materials',
          subtitle: '',
          actions: [
            ...buildImportExportHeaderActions(
              context,
              entityLabel: 'materials',
            ),
            ElevatedButton.icon(
              onPressed: () => _openForm(context, null),
              icon: Icon(Icons.add),
              label: Text(trText('New material')),
            ),
          ],
        ),
        SizedBox(height: 10),
        FilterBar(
          children: [
            Padding(
              padding: EdgeInsets.only(top: 20),
              child: SizedBox(
                width: 320,
                child: SearchField(
                  hint: 'Search by name, SKU or vendor',
                  onChanged: (value) =>
                      ref.read(materialsSearchProvider.notifier).state = value,
                ),
              ),
            ),
            SizedBox(
              width: 220,
              child: SelectField<String>(
                label: 'Type',
                value: _typeFilter,
                options: [
                  'All',
                  ..._materialTypeChoices.map((choice) => choice.canonical),
                ],
                onChanged: (value) =>
                    setState(() => _typeFilter = value ?? 'All'),
              ),
            ),
            SizedBox(
              width: 220,
              child: SelectField<String>(
                label: 'Active',
                value: _activeFilter,
                options: ['All', 'Active', 'Inactive'],
                onChanged: (value) =>
                    setState(() => _activeFilter = value ?? 'All'),
              ),
            ),
          ],
        ),
        SizedBox(height: 10),
        materialsAsync.when(
          loading: () => LoadingStateWidget(message: 'Loading materials...'),
          error: (_, __) => ErrorStateWidget(
            message: 'Could not load materials.',
            onRetry: () => ref.invalidate(materialsControllerProvider),
          ),
          data: (materials) {
            if (materials.isEmpty) {
              return EmptyStateWidget(
                title: 'No materials yet',
                subtitle: 'Add your first material to get started.',
                action: ElevatedButton.icon(
                  onPressed: () => _openForm(context, null),
                  icon: Icon(Icons.add),
                  label: Text(trText('New material')),
                ),
              );
            }

            final productsCatalog =
                ref.watch(productsControllerProvider).value ??
                const <Product>[];
            final materialsFiltered = materials.where((material) {
              final matchesType = _typeFilter == 'All'
                  ? true
                  : _typeFilter == 'Other'
                  ? _matchLocalizedChoice(
                          material.type,
                          _materialTypeChoices
                              .where((choice) => choice.canonical != 'Other')
                              .toList(),
                        ) ==
                        null
                  : _matchesLocalizedChoice(
                      material.type,
                      _materialTypeChoices.firstWhere(
                        (choice) => choice.canonical == _typeFilter,
                      ),
                    );
              final matchesActive = _activeFilter == 'All'
                  ? true
                  : _activeFilter == 'Active'
                  ? material.active
                  : !material.active;
              return matchesType && matchesActive;
            }).toList();

            if (materialsFiltered.isEmpty) {
              return SectionCard(
                child: InlineEmptyMessage(
                  message: 'No materials match the current filters.',
                ),
              );
            }

            final productsMap = {
              for (final product in productsCatalog) product.id: product,
            };

            final allSelected =
                _selectedMaterialIds.length == materialsFiltered.length;
            final partiallySelected =
                _selectedMaterialIds.isNotEmpty && !allSelected;

            return AppDataTable(
              toolbar: _selectedMaterialIds.isEmpty
                  ? null
                  : TableSelectionToolbar(
                      count: _selectedMaterialIds.length,
                      entityLabel: 'material',
                      pluralLabel: 'materiales',
                      onEdit: _selectedMaterialIds.length == 1
                          ? () {
                              final material = materials.firstWhere(
                                (item) => item.id == _selectedMaterialIds.first,
                              );
                              _openForm(context, material);
                            }
                          : null,
                      onDelete: _deleteSelectedMaterials,
                      onClear: () =>
                          setState(() => _selectedMaterialIds.clear()),
                    ),
              columns: [
                DataColumn(
                  label: Checkbox(
                    value: allSelected
                        ? true
                        : partiallySelected
                        ? null
                        : false,
                    tristate: true,
                    onChanged: (value) {
                      setState(() {
                        if (value ?? false) {
                          _selectedMaterialIds
                            ..clear()
                            ..addAll(materialsFiltered.map((item) => item.id));
                        } else {
                          _selectedMaterialIds.clear();
                        }
                      });
                    },
                  ),
                ),
                DataColumn(label: Text(trText('Name'))),
                DataColumn(label: Text(trText('Type'))),
                DataColumn(label: Text(trText('Unit'))),
                DataColumn(label: Text(trText('Cost'))),
                DataColumn(label: Text(trText('Stock'))),
                DataColumn(label: Text(trText('Vendor'))),
                DataColumn(label: Text(trText('Products'))),
                DataColumn(label: Text(trText('Updated'))),
                DataColumn(label: Text(trText('Active'))),
                DataColumn(label: Text(trText('Actions'))),
              ],
              rows: materialsFiltered
                  .map(
                    (material) => DataRow(
                      selected: _selectedMaterialIds.contains(material.id),
                      cells: [
                        DataCell(
                          Checkbox(
                            value: _selectedMaterialIds.contains(material.id),
                            onChanged: (value) {
                              setState(() {
                                if (value ?? false) {
                                  _selectedMaterialIds.add(material.id);
                                } else {
                                  _selectedMaterialIds.remove(material.id);
                                }
                              });
                            },
                          ),
                        ),
                        DataCell(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                material.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                softWrap: false,
                              ),
                              Text(
                                material.sku,
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                softWrap: false,
                              ),
                            ],
                          ),
                        ),
                        DataCell(Text(trText(material.type))),
                        DataCell(Text(trText(material.unit))),
                        DataCell(Text(formatMoney(material.unitCost))),
                        DataCell(
                          Text(material.availableStock.toStringAsFixed(0)),
                        ),
                        DataCell(Text(material.vendor)),
                        DataCell(
                          Text(
                            _productLabels(material.productIds, productsMap),
                          ),
                        ),
                        DataCell(
                          Text(
                            DateFormat(
                              'MM/dd/yyyy',
                              currentIntlLocale(),
                            ).format(material.updatedAt),
                          ),
                        ),
                        DataCell(Text(trText(material.active ? 'Yes' : 'No'))),
                        DataCell(
                          RowActionMenu(
                            actions: [
                              PopupMenuItem(
                                value: 'edit',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.edit_rounded,
                                      size: 16,
                                      color: AppColors.textPrimary,
                                    ),
                                    SizedBox(width: 8),
                                    Text(trText('Edit')),
                                  ],
                                ),
                                onTap: () => _openForm(context, material),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(trText('Delete')),
                                onTap: () => _deleteMaterial(material.id),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                  .toList(),
            );
          },
        ),
      ],
    );
  }

  Future<void> _openForm(BuildContext context, MaterialItem? material) async {
    showAppDialog<void>(
      context: context,
      builder: (_) => ModalBase(
        title: material == null ? 'New material' : 'Edit material',
        child: _MaterialForm(material: material),
      ),
    );
  }

  Future<void> _deleteMaterial(String id) async {
    final confirmed = await showDeleteConfirmation(
      context,
      entityLabel: 'material',
      dependencyEntityType: 'material',
      dependencyIds: [id],
      onConfirmAsync: () async {
        try {
          await ref.read(materialsRepositoryProvider).delete(id);
          ref.invalidate(materialsControllerProvider);
          ref.invalidate(productsControllerProvider);
          if (!mounted) return;
          ToastHelper.showSuccess(context, 'Material deleted.');
        } catch (error) {
          if (!mounted) rethrow;
          ToastHelper.showError(
            context,
            buildActionErrorMessage(error, 'Could not delete the material.'),
          );
          rethrow;
        }
      },
    );
    if (!confirmed) return;
  }

  Future<void> _deleteSelectedMaterials() async {
    final count = _selectedMaterialIds.length;
    if (count == 0) return;

    final confirmed = await showDeleteConfirmation(
      context,
      entityLabel: count == 1 ? 'material' : 'selected materials',
      title: count == 1 ? 'Delete material' : 'Delete materials',
      message: count == 1
          ? 'Delete this material?'
          : 'Delete the $count selected materials?',
      dependencyEntityType: 'material',
      dependencyIds: _selectedMaterialIds.toList(),
      onConfirmAsync: () async {
        try {
          final ids = _selectedMaterialIds.toList();
          for (final id in ids) {
            await ref.read(materialsRepositoryProvider).delete(id);
          }
          ref.invalidate(materialsControllerProvider);
          ref.invalidate(productsControllerProvider);
          if (!mounted) return;
          setState(() => _selectedMaterialIds.clear());
          ToastHelper.showSuccess(
            context,
            count == 1 ? 'Material deleted.' : '$count materials deleted.',
          );
        } catch (error) {
          if (!mounted) rethrow;
          ToastHelper.showError(
            context,
            buildActionErrorMessage(error, 'Could not delete the materials.'),
          );
          rethrow;
        }
      },
    );
    if (!confirmed) return;
  }

  String _productLabels(List<String> ids, Map<String, Product> productsMap) {
    if (ids.isEmpty) return 'Not linked';
    return ids.map((id) => productsMap[id]?.name ?? id).take(2).join(', ');
  }
}

class _MaterialForm extends ConsumerStatefulWidget {
  _MaterialForm({this.material});

  final MaterialItem? material;

  @override
  ConsumerState<_MaterialForm> createState() => _MaterialFormState();
}

class _MaterialFormState extends ConsumerState<_MaterialForm> {
  late final ScrollController _scrollController;
  int _tabIndex = 0;
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _typeOtherController;
  late final TextEditingController _unitOtherController;
  late final TextEditingController _costController;
  late final TextEditingController _stockController;
  late final TextEditingController _skuController;
  late final TextEditingController _productsSearchController;
  bool _active = true;
  late final Set<String> _productIds;
  late String _selectedType;
  late String _selectedUnit;
  String? _selectedVendorId;
  String _productsQuery = '';
  bool _isSaving = false;
  bool _hasEditedProductRelations = false;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    final material = widget.material;
    _nameController = seededTextController(material?.name);
    _descriptionController = seededTextController(material?.description ?? '');
    final initialType = _matchLocalizedChoice(
      material?.type,
      _materialTypeChoices,
    );
    final initialUnit = _matchLocalizedChoice(
      material?.unit,
      _materialUnitChoices,
    );
    _selectedType =
        initialType ?? (material == null ? 'Raw material' : 'Other');
    _selectedUnit = initialUnit ?? (material == null ? 'piece' : 'Other');
    _typeOtherController = seededTextController(
      initialType == null && material != null ? material.type : '',
    );
    _unitOtherController = seededTextController(
      initialUnit == null && material != null ? material.unit : '',
    );
    _costController = seededTextController(
      material == null
          ? ''
          : formatNumericValue(
              material.unitCost,
              decimalDigits: 2,
              useGrouping: true,
            ),
    );
    _stockController = seededTextController(
      material == null
          ? ''
          : formatNumericValue(material.availableStock, decimalDigits: 0),
    );
    _skuController = seededTextController(material?.sku);
    _productsSearchController = seededTextController();
    _active = material?.active ?? true;
    _productIds = {...?material?.productIds};
    _selectedVendorId = material?.vendorId;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _nameController.dispose();
    _descriptionController.dispose();
    _typeOtherController.dispose();
    _unitOtherController.dispose();
    _costController.dispose();
    _stockController.dispose();
    _skuController.dispose();
    _productsSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: AppTabTrack(
            children: [
              _MaterialTabButton(
                label: 'Create',
                selected: _tabIndex == 0,
                onTap: () => setState(() => _tabIndex = 0),
              ),
              _MaterialTabButton(
                label: 'Related products',
                selected: _tabIndex == 1,
                onTap: () => setState(() => _tabIndex = 1),
              ),
            ],
          ),
        ),
        SizedBox(height: 16),
        Expanded(
          child: Scrollbar(
            controller: _scrollController,
            child: SingleChildScrollView(
              controller: _scrollController,
              child: _tabIndex == 0 ? _buildCreateTab() : _buildProductsTab(),
            ),
          ),
        ),
        SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: Wrap(
            spacing: 10,
            children: [
              OutlinedButton(
                onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
                child: Text(trText('Cancel')),
              ),
              ElevatedButton.icon(
                onPressed: _isSaving ? null : _save,
                icon: _isSaving
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        widget.material == null
                            ? Icons.add_rounded
                            : Icons.save_rounded,
                      ),
                label: Text(
                  widget.material == null ? 'Create material' : 'Save material',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCreateTab() {
    final vendorsAsync = ref.watch(vendorsControllerProvider);
    return _MaterialSection(
      title: widget.material == null ? 'New material' : 'Edit material',
      icon: FontAwesomeIcons.cubes.data,
      child: Column(
        children: [
          _MaterialFieldRow(label: 'Name *', controller: _nameController),
          _MaterialFieldRow(
            label: 'Description',
            controller: _descriptionController,
            maxLines: 4,
          ),
          _MaterialFieldRow(
            label: 'Type',
            child: DropdownButtonFormField<String>(
              initialValue: _selectedType,
              isExpanded: true,
              menuMaxHeight: 360,
              borderRadius: appMenuBorderRadius,
              dropdownColor: AppColors.muted,
              elevation: 0,
              icon: appDropdownIcon,
              style: appDropdownTextStyle,
              decoration: appDropdownDecoration(),
              items: _materialTypeChoices
                  .map(
                    (choice) => DropdownMenuItem<String>(
                      value: choice.canonical,
                      child: Text(
                        tr(choice.canonical, choice.english),
                        overflow: TextOverflow.ellipsis,
                        style: appDropdownTextStyle,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) =>
                  setState(() => _selectedType = value ?? 'Raw material'),
            ),
          ),
          if (_selectedType == 'Other')
            _MaterialFieldRow(
              label: 'Specify the material type',
              controller: _typeOtherController,
            ),
          _MaterialFieldRow(
            label: 'Unit of measure',
            child: DropdownButtonFormField<String>(
              initialValue: _selectedUnit,
              isExpanded: true,
              menuMaxHeight: 360,
              borderRadius: appMenuBorderRadius,
              dropdownColor: AppColors.muted,
              elevation: 0,
              icon: appDropdownIcon,
              style: appDropdownTextStyle,
              decoration: appDropdownDecoration(),
              items: _materialUnitChoices
                  .map(
                    (choice) => DropdownMenuItem<String>(
                      value: choice.canonical,
                      child: Text(
                        tr(choice.canonical, choice.english),
                        overflow: TextOverflow.ellipsis,
                        style: appDropdownTextStyle,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) =>
                  setState(() => _selectedUnit = value ?? 'piece'),
            ),
          ),
          if (_selectedUnit == 'Other')
            _MaterialFieldRow(
              label: 'Specify the unit of measure',
              controller: _unitOtherController,
            ),
          _MaterialFieldRow(
            label: 'Unit cost per unit',
            controller: _costController,
            suffixText: currentCurrencyCode(),
            helper: 'Enter the cost of a single unit of measure.',
            keyboardType: TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [
              NumericTextInputFormatter(
                useGrouping: true,
                maxDecimalDigits: 2,
                moneyInputBehavior: true,
              ),
            ],
          ),
          _MaterialFieldRow(
            label: 'Stock on hand',
            controller: _stockController,
            keyboardType: TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [
              NumericTextInputFormatter(maxDecimalDigits: 2),
            ],
          ),
          vendorsAsync.when(
            loading: () => _MaterialFieldRow(
              label: 'Vendor',
              child: SizedBox(
                height: 20,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ),
            ),
            error: (_, __) => _MaterialFieldRow(
              label: 'Vendor',
              child: EmptyFieldState(
                hintText: 'Unable to load vendors.',
                message:
                    'You can leave this field empty or try loading vendors again.',
                buttonLabel: 'Add vendor',
                onPressed: _goToCreateProvider,
              ),
            ),
            data: (vendors) {
              if (vendors.isEmpty) {
                return _MaterialFieldRow(
                  label: 'Vendor',
                  child: EmptyFieldState(
                    hintText: 'No vendors registered.',
                    message:
                        'You can leave this field empty or register a vendor to link it to this material.',
                    buttonLabel: 'Add vendor',
                    onPressed: _goToCreateProvider,
                  ),
                );
              }

              final resolvedVendorId = _resolveVendorId(vendors);
              return _MaterialFieldRow(
                label: 'Vendor',
                child: DropdownButtonFormField<String>(
                  initialValue: resolvedVendorId ?? '',
                  isExpanded: true,
                  menuMaxHeight: 320,
                  borderRadius: appMenuBorderRadius,
                  dropdownColor: AppColors.muted,
                  elevation: 0,
                  icon: appDropdownIcon,
                  style: appDropdownTextStyle,
                  decoration: appDropdownDecoration(
                    helperText: 'Optional field.',
                  ),
                  items: [
                    DropdownMenuItem<String>(
                      value: '',
                      child: Text(
                        'No supplier',
                        overflow: TextOverflow.ellipsis,
                        style: appDropdownTextStyle,
                      ),
                    ),
                    ...vendors.map(
                      (vendor) => DropdownMenuItem<String>(
                        value: vendor.id,
                        child: Text(
                          vendor.name.trim().isEmpty
                              ? vendor.company
                              : vendor.name,
                          overflow: TextOverflow.ellipsis,
                          style: appDropdownTextStyle,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (value) => setState(() {
                    _selectedVendorId = value ?? '';
                  }),
                ),
              );
            },
          ),
          _MaterialFieldRow(label: 'SKU', controller: _skuController),
          _MaterialSwitchRow(
            label: 'Active material',
            value: _active,
            onChanged: (value) => setState(() => _active = value),
          ),
        ],
      ),
    );
  }

  Widget _buildProductsTab() {
    final productsCatalog =
        ref.watch(productsControllerProvider).value ?? const <Product>[];
    if (productsCatalog.isEmpty) {
      return _MaterialSection(
        title: 'Linked products',
        icon: FontAwesomeIcons.boxOpen.data,
        child: EmptyFieldState(
          hintText: trText('No products have been registered.'),
          message: 'No products to link this material to.',
          buttonLabel: 'Add product',
          onPressed: _goToCreateProduct,
        ),
      );
    }

    final products = productsCatalog.where((product) {
      if (_productsQuery.isEmpty) return true;
      final query = _productsQuery.toLowerCase();
      return product.name.toLowerCase().contains(query) ||
          product.sku.toLowerCase().contains(query) ||
          product.categoryId.toLowerCase().contains(query);
    }).toList();

    return _MaterialSection(
      title: 'Linked products',
      icon: FontAwesomeIcons.boxOpen.data,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Select the products that use this material.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 12),
          SearchField(
            controller: _productsSearchController,
            hint: 'Search products by name, SKU or category',
            onChanged: (value) => setState(() => _productsQuery = value.trim()),
          ),
          SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: products.isEmpty
                ? [
                    Text(
                      'No products match your search.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ]
                : products
                      .map(
                        (product) => FilterChip(
                          selected: _productIds.contains(product.id),
                          label: Text(product.name),
                          onSelected: (_) => setState(() {
                            _hasEditedProductRelations = true;
                            if (_productIds.contains(product.id)) {
                              _productIds.remove(product.id);
                            } else {
                              _productIds.add(product.id);
                            }
                          }),
                        ),
                      )
                      .toList(),
          ),
          SizedBox(height: 14),
          Text(
            _productIds.isEmpty
                ? 'No linked products'
                : '${_productIds.length} related product(s)',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  void _goToCreateProduct() {
    context.go('${RoutePaths.products}?create=1');
  }

  void _goToCreateProvider() {
    context.go('${RoutePaths.vendors}?create=1');
  }

  String? _resolveVendorId(List<Vendor> vendors) {
    if (_selectedVendorId != null && _selectedVendorId!.isEmpty) {
      return null;
    }
    if (_selectedVendorId != null &&
        vendors.any((vendor) => vendor.id == _selectedVendorId)) {
      return _selectedVendorId;
    }
    final existingName = widget.material?.vendor.trim() ?? '';
    if (existingName.isEmpty) return null;
    for (final vendor in vendors) {
      final providerName =
          (vendor.name.trim().isEmpty ? vendor.company : vendor.name)
              .trim()
              .toLowerCase();
      if (providerName == existingName.toLowerCase()) {
        return vendor.id;
      }
    }
    return null;
  }

  Future<void> _save() async {
    if (_isSaving) return;
    if (_selectedType == 'Other' && _typeOtherController.text.trim().isEmpty) {
      ToastHelper.showError(context, 'Specify the material type.');
      return;
    }
    if (_selectedUnit == 'Other' && _unitOtherController.text.trim().isEmpty) {
      ToastHelper.showError(context, 'Specify the unit of measure.');
      return;
    }

    final now = DateTime.now();
    final vendors =
        ref.read(vendorsControllerProvider).value ?? const <Vendor>[];
    final resolvedVendorId = _resolveVendorId(vendors);
    Vendor? vendor;
    if (resolvedVendorId != null) {
      for (final item in vendors) {
        if (item.id == resolvedVendorId) {
          vendor = item;
          break;
        }
      }
    }
    final material = MaterialItem(
      id: widget.material?.id ?? 'mat-${now.microsecondsSinceEpoch}',
      name: _nameController.text.trim(),
      description: _descriptionController.text.trim(),
      type: _selectedType == 'Other'
          ? _typeOtherController.text.trim()
          : _selectedType,
      unit: _selectedUnit == 'Other'
          ? _unitOtherController.text.trim()
          : _selectedUnit,
      unitCost: parseNumericText(_costController.text) ?? 0,
      availableStock: parseNumericText(_stockController.text) ?? 0,
      vendorId: resolvedVendorId,
      vendor: vendor == null
          ? ''
          : (vendor.name.trim().isEmpty ? vendor.company : vendor.name),
      sku: _skuController.text.trim(),
      productIds: _productIds.toList(),
      active: _active,
      createdAt: widget.material?.createdAt ?? now,
      updatedAt: now,
    );

    setState(() => _isSaving = true);
    try {
      final shouldSyncProductIds =
          widget.material == null || _hasEditedProductRelations;
      await ref
          .read(materialsRepositoryProvider)
          .upsert(material, syncProductIds: shouldSyncProductIds);
      ref.invalidate(materialsControllerProvider);
      ref.invalidate(productsControllerProvider);
      if (!mounted) return;
      ToastHelper.showSuccess(
        context,
        widget.material == null ? 'Material created.' : 'Material updated.',
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not save the material.'),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }
}

class _MaterialTabButton extends StatelessWidget {
  _MaterialTabButton({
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

class _MaterialSection extends StatelessWidget {
  _MaterialSection({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Container(
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
            ),
            padding: EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(icon, size: 14, color: AppColors.textPrimary),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          trText(title),
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: AppColors.border),
          Padding(padding: EdgeInsets.all(16), child: child),
        ],
      ),
    );
  }
}

class _MaterialFieldRow extends StatelessWidget {
  _MaterialFieldRow({
    required this.label,
    this.controller,
    this.child,
    this.maxLines = 1,
    this.suffixText,
    this.helper,
    this.keyboardType,
    this.inputFormatters,
  });

  final String label;
  final TextEditingController? controller;
  final Widget? child;
  final int maxLines;
  final String? suffixText;
  final String? helper;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: maxLines > 1
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 220,
            child: Padding(
              padding: EdgeInsets.only(top: maxLines > 1 ? 12 : 0),
              child: Text(
                trText(label),
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          Expanded(
            child:
                child ??
                TextFormField(
                  controller: controller,
                  maxLines: maxLines,
                  keyboardType: keyboardType,
                  inputFormatters: inputFormatters,
                  decoration: InputDecoration(
                    hintText: suffixText == currentCurrencyCode()
                        ? '0.00'
                        : null,
                    suffixText: suffixText == null ? null : trText(suffixText!),
                    helperText: helper == null ? null : trText(helper!),
                  ),
                ),
          ),
        ],
      ),
    );
  }
}

class _MaterialSwitchRow extends StatelessWidget {
  _MaterialSwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: 0, maxWidth: 220),
              child: SizedBox(
                width: 220,
                child: Text(
                  label,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          AppSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
