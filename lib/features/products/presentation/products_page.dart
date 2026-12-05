import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/platform/product_image_picker.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/core/utils/uuid.dart';
import 'package:invoicevelo/features/estimates/application/estimates_controller.dart';
import 'package:invoicevelo/features/materials/application/materials_controller.dart';
import 'package:invoicevelo/features/products/application/products_controller.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/models/upsert_payloads.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const List<String> _productCategoryOptions = [
  'General',
  'Finished product',
  'Custom product',
  'Digital product',
  'Professional service',
  'Technical service',
  'Consulting',
  'Design',
  'Software development',
  'Web development',
  'Marketing',
  'Advertising',
  'Printing',
  'Stationery',
  'Packaging',
  'Packing',
  'Uniforms',
  'Promotional items',
  'Electronics',
  'Hardware',
  'Accessories',
  'Spare parts',
  'Maintenance',
  'Installation',
  'Construction',
  'Carpentry',
  'Metalworking',
  'Logistics',
  'Transportation',
  'Food and beverages',
  'Health',
  'Education',
  'Cleaning',
  'Security',
  'Events',
];

const List<String> _productUnitOptions = [
  'piece',
  'box',
  'package',
  'bag',
  'roll',
  'sheet',
  'large sheet',
  'set',
  'kit',
  'pair',
  'dozen',
  'hundred',
  'thousand',
  'meter',
  'centimeter',
  'millimeter',
  'kilometer',
  'square meter',
  'cubic meter',
  'liter',
  'milliliter',
  'gallon',
  'kilogram',
  'gram',
  'milligram',
  'ton',
  'ounce',
  'pound',
  'yard',
  'foot',
  'inch',
  'drum',
  'pallet',
  'container',
  'can',
  'jar',
  'tube',
];

String _resolvedOptionValue(
  String? raw, {
  required List<String> options,
  required String fallback,
}) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return fallback;
  return options.contains(value) ? value : value;
}

List<String> _optionsWithCurrent(List<String> options, String currentValue) {
  if (currentValue.trim().isEmpty || options.contains(currentValue)) {
    return options;
  }
  return [currentValue, ...options];
}

class ProductsPage extends ConsumerStatefulWidget {
  ProductsPage({super.key});

  @override
  ConsumerState<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends ConsumerState<ProductsPage> {
  bool _handledCreateRoute = false;
  late final TextEditingController _searchController;
  String _appliedRouteQuery = '';
  final Set<String> _selectedProductIds = <String>{};
  String _typeFilter = 'All';
  String _categoryFilter = 'All';
  String _activeFilter = 'All';

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(productsControllerProvider);
    final categoriesAvailable = <String>{
      for (final item in asyncData.value ?? const <Product>[])
        if (item.categoryId.trim().isNotEmpty) item.categoryId.trim(),
    }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final uri = GoRouterState.of(context).uri;
    final shouldCreate = uri.queryParameters['create'] == '1';
    final routeQuery = uri.queryParameters['q']?.trim() ?? '';
    _syncRouteQuery(routeQuery);

    if (!shouldCreate) {
      _handledCreateRoute = false;
    } else if (!_handledCreateRoute) {
      _handledCreateRoute = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await _openForm(context);
        if (!context.mounted) return;
        context.go(RoutePaths.products);
      });
    }

    return ListView(
      children: [
        PageHeader(
          title: 'Products / Services',
          subtitle: '',
          actions: [
            ...buildImportExportHeaderActions(context, entityLabel: 'products'),
            ElevatedButton.icon(
              onPressed: () => _openForm(context),
              icon: Icon(Icons.add),
              label: Text(trText('New item')),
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
                  controller: _searchController,
                  hint: 'Search by name, SKU or category',
                  onChanged: (value) =>
                      ref.read(productsSearchProvider.notifier).state = value,
                ),
              ),
            ),
            SizedBox(
              width: 180,
              child: SelectField<String>(
                label: 'Type',
                value: _typeFilter,
                options: ['All', 'Product', 'Service'],
                onChanged: (value) =>
                    setState(() => _typeFilter = value ?? 'All'),
              ),
            ),
            SizedBox(
              width: 220,
              child: SelectField<String>(
                label: 'Category',
                value: _categoryFilter,
                options: ['All', ...categoriesAvailable],
                labelOf: (value) => value == 'All' ? trText('All') : value,
                onChanged: (value) =>
                    setState(() => _categoryFilter = value ?? 'All'),
              ),
            ),
            SizedBox(
              width: 180,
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
        asyncData.when(
          loading: () => LoadingStateWidget(message: 'Loading products...'),
          error: (error, _) => shouldCreate
              ? LoadingStateWidget(message: 'Preparing form...')
              : ErrorStateWidget(
                  message: 'Could not load products.',
                  details: error.toString(),
                  onRetry: () => ref.invalidate(productsControllerProvider),
                ),
          data: (allItems) {
            if (allItems.isEmpty) {
              return EmptyStateWidget(
                title: 'No products yet',
                subtitle: 'Add your first product to get started.',
                action: ElevatedButton.icon(
                  onPressed: () => _openForm(context),
                  icon: Icon(Icons.add),
                  label: Text(trText('New item')),
                ),
              );
            }

            final items = allItems.where((item) {
              if (_typeFilter == 'Product' &&
                  item.type != ProductType.product) {
                return false;
              }
              if (_typeFilter == 'Service' &&
                  item.type != ProductType.service) {
                return false;
              }
              if (_categoryFilter != 'All' &&
                  item.categoryId.trim() != _categoryFilter) {
                return false;
              }
              if (_activeFilter == 'Active' && !item.active) return false;
              if (_activeFilter == 'Inactive' && item.active) return false;
              return true;
            }).toList();

            final allSelected = _selectedProductIds.length == items.length;
            final partiallySelected =
                _selectedProductIds.isNotEmpty && !allSelected;

            return AppDataTable(
              toolbar: _selectedProductIds.isEmpty
                  ? null
                  : TableSelectionToolbar(
                      count: _selectedProductIds.length,
                      entityLabel: 'product',
                      onEdit: _selectedProductIds.length == 1
                          ? () {
                              final product = items.firstWhere(
                                (item) => item.id == _selectedProductIds.first,
                              );
                              _openForm(context, product);
                            }
                          : null,
                      onDelete: _deleteSelectedProducts,
                      onClear: () =>
                          setState(() => _selectedProductIds.clear()),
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
                          _selectedProductIds
                            ..clear()
                            ..addAll(items.map((item) => item.id));
                        } else {
                          _selectedProductIds.clear();
                        }
                      });
                    },
                  ),
                ),
                DataColumn(label: Text(trText('Name'))),
                DataColumn(label: Text(trText('Type'))),
                DataColumn(label: Text(trText('Category'))),
                DataColumn(label: Text(trText('Unit'))),
                DataColumn(label: Text(trText('Base price'))),
                DataColumn(label: Text(trText('Cost'))),
                DataColumn(label: Text(trText('SKU'))),
                DataColumn(label: Text(trText('Active'))),
                DataColumn(label: Text(trText('Actions'))),
              ],
              rows: items
                  .map(
                    (item) => DataRow(
                      selected: _selectedProductIds.contains(item.id),
                      cells: [
                        DataCell(
                          Checkbox(
                            value: _selectedProductIds.contains(item.id),
                            onChanged: (value) {
                              setState(() {
                                if (value ?? false) {
                                  _selectedProductIds.add(item.id);
                                } else {
                                  _selectedProductIds.remove(item.id);
                                }
                              });
                            },
                          ),
                        ),
                        DataCell(Text(item.name)),
                        DataCell(Text(trText(item.type.label))),
                        DataCell(Text(item.categoryId)),
                        DataCell(Text(item.unit)),
                        DataCell(Text(formatMoney(item.basePrice))),
                        DataCell(Text(formatMoney(item.cost))),
                        DataCell(Text(item.sku)),
                        DataCell(Text(trText(item.active ? 'Yes' : 'No'))),
                        DataCell(
                          RowActionMenu(
                            onSelected: (action) =>
                                _onRowAction(context, item, action),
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
                              ),
                              PopupMenuItem(
                                value: 'dup',
                                child: Text(trText('Duplicate')),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(trText('Delete')),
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

  Future<void> _openForm(BuildContext context, [Product? item]) async {
    return showAppDialog<void>(
      context: context,
      builder: (_) => ModalBase(
        title: item == null ? 'New product' : 'Edit product',
        child: _ProductForm(item: item),
      ),
    );
  }

  Future<void> _deleteProduct(Product item) async {
    final confirmed = await showDeleteConfirmation(
      context,
      entityLabel: 'product',
      dependencyEntityType: 'producto',
      dependencyIds: [item.id],
      onConfirmAsync: () async {
        try {
          await ref.read(productsRepositoryProvider).delete(item.id);
          ref.invalidate(productsControllerProvider);
          ref.invalidate(estimatesControllerProvider);
          if (!mounted) return;
          ToastHelper.showSuccess(context, 'Product deleted.');
        } catch (error) {
          if (!mounted) rethrow;
          ToastHelper.showError(
            context,
            buildActionErrorMessage(error, 'Could not delete the product.'),
          );
          rethrow;
        }
      },
    );
    if (!confirmed) return;
  }

  Future<void> _deleteSelectedProducts() async {
    final count = _selectedProductIds.length;
    if (count == 0) return;

    final confirmed = await showDeleteConfirmation(
      context,
      entityLabel: count == 1 ? 'producto' : 'selected products',
      title: count == 1 ? 'Delete product' : 'Delete products',
      message: count == 1
          ? 'Delete this product?'
          : 'Delete the $count selected products?',
      dependencyEntityType: 'producto',
      dependencyIds: _selectedProductIds.toList(),
      onConfirmAsync: () async {
        try {
          final ids = _selectedProductIds.toList();
          for (final id in ids) {
            await ref.read(productsRepositoryProvider).delete(id);
          }
          ref.invalidate(productsControllerProvider);
          ref.invalidate(estimatesControllerProvider);
          if (!mounted) return;
          setState(() => _selectedProductIds.clear());
          ToastHelper.showSuccess(
            context,
            count == 1 ? 'Product deleted.' : '$count products deleted.',
          );
        } catch (error) {
          if (!mounted) rethrow;
          ToastHelper.showError(
            context,
            buildActionErrorMessage(error, 'Could not delete the products.'),
          );
          rethrow;
        }
      },
    );
    if (!confirmed) return;
  }

  void _onRowAction(BuildContext context, Product item, String action) {
    switch (action) {
      case 'edit':
        _openForm(context, item);
        return;
      case 'dup':
        _openForm(context);
        return;
      case 'delete':
        _deleteProduct(item);
        return;
    }
  }

  void _syncRouteQuery(String routeQuery) {
    if (_appliedRouteQuery == routeQuery) return;
    _appliedRouteQuery = routeQuery;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchController.value = TextEditingValue(
        text: routeQuery,
        selection: TextSelection.collapsed(offset: routeQuery.length),
      );
      ref.read(productsSearchProvider.notifier).state = routeQuery;
    });
  }
}

class _ProductForm extends ConsumerStatefulWidget {
  _ProductForm({this.item});

  final Product? item;

  @override
  ConsumerState<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends ConsumerState<_ProductForm> {
  static const int _maxProductImageBytes = 5 * 1024 * 1024;

  late final ScrollController _scrollController;
  late final TextEditingController _conceptController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _priceController;
  late final TextEditingController _baseCostController;
  late final TextEditingController _quantityDefaultController;
  late final TextEditingController _maxQuantityController;
  late final TextEditingController _taxController;
  late final TextEditingController _categoryController;
  late final TextEditingController _unitController;
  late final TextEditingController _skuController;
  late ProductType _selectedType;
  String _pricingMode = 'Fixed';
  bool _taxable = true;
  bool _active = true;
  bool _autoCalculateBaseCost = true;
  int _tabIndex = 0;
  late List<_MaterialDraft> _materials;
  late List<_PriceRangeDraft> _rangePrices;
  bool _isSaving = false;
  bool _isHydrating = false;
  late final String _draftProductId;
  ProductImagePickResult? _pendingImage;
  bool _removeImage = false;
  String _materialDraftCatalogSyncKey = '';

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _draftProductId = widget.item?.id ?? generateUuidV4();
    final item = widget.item;
    _conceptController = seededTextController(item?.name);
    _descriptionController = seededTextController(item?.description ?? '');
    _priceController = seededTextController(
      item == null
          ? ''
          : formatNumericValue(
              item.basePrice,
              decimalDigits: 2,
              useGrouping: true,
            ),
    );
    _baseCostController = seededTextController(
      item == null
          ? ''
          : formatNumericValue(item.cost, decimalDigits: 2, useGrouping: true),
    );
    _quantityDefaultController = seededTextController('1');
    _maxQuantityController = seededTextController();
    _taxController = seededTextController();
    _categoryController = seededTextController(
      _resolvedOptionValue(
        item?.categoryId,
        options: _productCategoryOptions,
        fallback: 'General',
      ),
    );
    _unitController = seededTextController(
      _resolvedOptionValue(
        item?.unit,
        options: _productUnitOptions,
        fallback: 'piece',
      ),
    );
    _skuController = seededTextController(item?.sku);
    _selectedType = item?.type ?? ProductType.product;
    _pricingMode = 'Fixed';
    _active = item?.active ?? true;
    _autoCalculateBaseCost = true;
    _materials = [
      _MaterialDraft(
        materialId: null,
        name: 'Main material',
        type: 'Material',
        quantity: '1',
        unitCost: item == null
            ? ''
            : formatNumericValue(
                item.cost,
                decimalDigits: 2,
                useGrouping: true,
              ),
        unit: item?.unit ?? 'piece',
      ),
    ];
    _rangePrices = [
      _PriceRangeDraft(from: '1', to: '49', price: ''),
      _PriceRangeDraft(from: '50', to: '199', price: ''),
    ];
    _attachCalculationListeners();
    _handleCalculationChanged();
    if (item != null) {
      _loadExistingProductConfiguration();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _conceptController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _baseCostController.dispose();
    _quantityDefaultController.dispose();
    _maxQuantityController.dispose();
    _taxController.dispose();
    _categoryController.dispose();
    _unitController.dispose();
    _skuController.dispose();
    for (final item in _materials) {
      item.dispose();
    }
    for (final item in _rangePrices) {
      item.dispose();
    }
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
              _ProductTabButton(
                label: 'Create',
                selected: _tabIndex == 0,
                onTap: () => setState(() => _tabIndex = 0),
              ),
              _ProductTabButton(
                label: 'Materials & supplies',
                selected: _tabIndex == 1,
                onTap: () => setState(() => _tabIndex = 1),
              ),
            ],
          ),
        ),
        SizedBox(height: 16),
        Expanded(
          child: _isHydrating
              ? LoadingStateWidget(message: 'Loading product...')
              : Scrollbar(
                  controller: _scrollController,
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    child: _tabIndex == 0
                        ? _buildCreateTab()
                        : _buildMaterialsTab(),
                  ),
                ),
        ),
        SizedBox(height: 12),
        _ProductProfitSummary(
          price: _priceCurrent,
          baseCost: _baseCostCurrent,
          profit: _profitCurrent,
          autoCalculation: _autoCalculateBaseCost,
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
                        widget.item == null
                            ? Icons.add_rounded
                            : Icons.save_rounded,
                      ),
                label: Text(
                  widget.item == null ? 'Create product' : 'Save product',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCreateTab() {
    final materialsCatalog =
        ref.watch(materialsControllerProvider).value ?? const <MaterialItem>[];
    _scheduleMaterialDraftSync(materialsCatalog);

    return _ProductSection(
      title: widget.item == null ? 'New product' : 'Edit product',
      child: Column(
        children: [
          _ProductCustomFieldRow(
            label: 'Image',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Builder(
                  builder: (context) {
                    if (_pendingImage != null) {
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.memory(
                          _pendingImage!.bytes,
                          width: 120,
                          height: 120,
                          fit: BoxFit.cover,
                        ),
                      );
                    }
                    final existingUrl = (widget.item?.imageUrl ?? '').trim();
                    final showExisting =
                        existingUrl.isNotEmpty && !_removeImage;
                    if (showExisting) {
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.network(
                          existingUrl,
                          width: 120,
                          height: 120,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            width: 120,
                            height: 120,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              'Could not load the image.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w500,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    return Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        'No image. 5 MB max.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    );
                  },
                ),
                SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isSaving ? null : _pickProductImage,
                      icon: Icon(Icons.photo_library_outlined, size: 16),
                      label: Text(
                        trText(
                          (_pendingImage != null ||
                                  ((widget.item?.imageUrl ?? '')
                                          .trim()
                                          .isNotEmpty &&
                                      !_removeImage))
                              ? 'Change image'
                              : 'Upload image',
                        ),
                      ),
                    ),
                    if (_pendingImage != null ||
                        (((widget.item?.imageUrl ?? '').trim().isNotEmpty) &&
                            !_removeImage))
                      TextButton.icon(
                        onPressed: _isSaving ? null : _clearProductImage,
                        icon: Icon(Icons.delete_outline_rounded, size: 16),
                        label: Text(trText('Remove image')),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.error,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          _ProductTypeFieldRow(
            value: _selectedType,
            onChanged: (value) {
              if (value == null) return;
              setState(() => _selectedType = value);
            },
          ),
          _ProductFieldRow(label: 'Name *', controller: _conceptController),
          _ProductFieldRow(
            label: 'Description',
            controller: _descriptionController,
            maxLines: 4,
          ),
          _ProductFieldRow(
            label: 'Price',
            controller: _priceController,
            suffixText: currentCurrencyCode(),
            keyboardType: TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [
              NumericTextInputFormatter(
                useGrouping: true,
                maxDecimalDigits: 2,
                moneyInputBehavior: true,
              ),
            ],
          ),
          _ProductDropdownFieldRow(
            label: 'Pricing mode',
            value: _pricingMode,
            options: const ['Fixed', 'Tiered'],
            onChanged: (value) => setState(() => _pricingMode = value),
          ),
          if (_pricingMode == 'Tiered') ...[
            _ProductPriceRangesSection(
              drafts: _rangePrices,
              onAdd: _addPriceByRange,
              onRemove: (index) => _removePriceByRange(index),
            ),
            SizedBox(height: 10),
          ],
          _ProductSwitchRow(
            label: 'Calculate base cost automatically',
            helper:
                'Uses quantity × unit cost of each material and locks manual entry.',
            value: _autoCalculateBaseCost,
            onChanged: (value) {
              setState(() => _autoCalculateBaseCost = value);
              _handleCalculationChanged();
            },
          ),
          _ProductFieldRow(
            label: 'Base cost',
            controller: _baseCostController,
            suffixText: currentCurrencyCode(),
            enabled: !_autoCalculateBaseCost,
            helper: _autoCalculateBaseCost
                ? 'Calculated automatically from materials and supplies.'
                : 'Enter the product base cost manually.',
            helperActionLabel: 'View materials and supplies',
            onHelperAction: _goToMaterialsTab,
            keyboardType: TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [
              NumericTextInputFormatter(
                useGrouping: true,
                maxDecimalDigits: 2,
                moneyInputBehavior: true,
              ),
            ],
          ),
          _ProductFieldRow(
            label: 'Default quantity',
            controller: _quantityDefaultController,
            helper:
                'This will be the default quantity shown when selecting the product in the estimate.',
            keyboardType: TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [
              NumericTextInputFormatter(maxDecimalDigits: 2),
            ],
          ),
          _ProductFieldRow(
            label: 'Maximum quantity',
            controller: _maxQuantityController,
            keyboardType: TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [
              NumericTextInputFormatter(maxDecimalDigits: 2),
            ],
          ),
          _ProductDropdownFieldRow(
            label: 'Category',
            value: _categoryController.text.trim().isEmpty
                ? 'General'
                : _categoryController.text.trim(),
            options: _optionsWithCurrent(
              _productCategoryOptions,
              _categoryController.text.trim(),
            ),
            onChanged: (value) =>
                assignControllerText(_categoryController, value),
          ),
          _ProductDropdownFieldRow(
            label: 'Unit of measure',
            value: _unitController.text.trim().isEmpty
                ? 'piece'
                : _unitController.text.trim(),
            options: _optionsWithCurrent(
              _productUnitOptions,
              _unitController.text.trim().isEmpty
                  ? 'piece'
                  : _unitController.text.trim(),
            ),
            onChanged: (value) => assignControllerText(_unitController, value),
          ),
          _ProductFieldRow(label: 'SKU', controller: _skuController),
          _ProductSwitchRow(
            label: 'Taxable (sales tax applies)',
            value: _taxable,
            onChanged: (value) => setState(() => _taxable = value),
          ),
          _ProductSwitchRow(
            label: 'Active product',
            value: _active,
            onChanged: (value) => setState(() => _active = value),
          ),
        ],
      ),
    );
  }

  Widget _buildMaterialsTab() {
    final materialsCatalog =
        ref.watch(materialsControllerProvider).value ?? const <MaterialItem>[];

    _scheduleMaterialDraftSync(materialsCatalog);

    return Column(
      children: [
        _ProductSection(
          title: 'Materials & supplies',
          trailing: TextButton.icon(
            onPressed: _addMaterial,
            icon: Icon(Icons.add, size: 16),
            label: Text(trText('Add row')),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Register inputs and consumables to calculate the product base cost.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(height: 10),
              if (_materials.isEmpty)
                EmptyFieldState(
                  hintText: 'No materials or supplies.',
                  message:
                      'This product has no rows yet. Add one whenever you need it.',
                  buttonLabel: 'Add row',
                  onPressed: _addMaterial,
                )
              else
                ...List.generate(
                  _materials.length,
                  (index) => _MaterialRow(
                    key: ValueKey('material_$index'),
                    index: index,
                    draft: _materials[index],
                    materialsCatalog: materialsCatalog,
                    onTypeChanged: (value) => _selectTypeMaterial(index, value),
                    onMaterialChanged: (value) =>
                        _selectMaterialCatalog(index, value),
                    onAddMaterial: _goToCreateMaterial,
                    onRemove: () => _removeMaterial(index),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _buildMaterialCatalogSyncKey(List<MaterialItem> catalog) {
    final ids = _materials
        .map((item) => item.materialId)
        .whereType<String>()
        .where((id) => id.trim().isNotEmpty)
        .toSet();
    if (ids.isEmpty) return '';
    final map = <String, MaterialItem>{
      for (final item in catalog) item.id: item,
    };
    final parts = <String>[];
    for (final id in ids) {
      final material = map[id];
      if (material == null) continue;
      parts.add(
        '$id:${material.updatedAt.microsecondsSinceEpoch}:${material.unitCost}:${material.name}:${material.unit}',
      );
    }
    parts.sort();
    return parts.join('|');
  }

  void _scheduleMaterialDraftSync(List<MaterialItem> catalog) {
    if (!mounted || _isHydrating) return;
    final nextKey = _buildMaterialCatalogSyncKey(catalog);
    if (nextKey == _materialDraftCatalogSyncKey) return;
    _materialDraftCatalogSyncKey = nextKey;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isHydrating) return;
      final materialMap = <String, MaterialItem>{
        for (final item in catalog) item.id: item,
      };
      for (final draft in _materials) {
        final materialId = draft.materialId;
        if (materialId == null || materialId.trim().isEmpty) continue;
        if (draft.typeController.text.trim() != 'Material') continue;
        final material = materialMap[materialId];
        if (material == null) continue;

        final desiredName = material.name;
        final desiredUnit = material.unit;
        final desiredCost = formatNumericValue(
          material.unitCost,
          decimalDigits: 2,
          useGrouping: true,
        );

        if (draft.nameController.text.trim() != desiredName.trim()) {
          assignControllerText(draft.nameController, desiredName);
        }
        if (draft.unitController.text.trim() != desiredUnit.trim()) {
          assignControllerText(draft.unitController, desiredUnit);
        }
        if (draft.unitCostController.text.trim() != desiredCost.trim()) {
          assignControllerText(draft.unitCostController, desiredCost);
        }
      }
    });
  }

  void _addMaterial() {
    setState(() {
      _materials = [
        ..._materials,
        _MaterialDraft(
          materialId: null,
          name: '',
          type: 'Material',
          quantity: '',
          unitCost: '',
          unit: '',
        ),
      ];
    });
    _attachDraftCalculationListeners(_materials.last);
    _handleCalculationChanged();
  }

  void _goToCreateMaterial() {
    context.go('${RoutePaths.materials}?create=1');
  }

  void _goToMaterialsTab() {
    setState(() => _tabIndex = 1);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _removeMaterial(int index) {
    final item = _materials[index];
    setState(() {
      _materials = [..._materials]..removeAt(index);
    });
    item.dispose();
    _handleCalculationChanged();
  }

  void _selectMaterialCatalog(int index, String? materialId) {
    final draft = _materials[index];
    final catalog =
        ref.read(materialsControllerProvider).value ?? const <MaterialItem>[];
    MaterialItem? material;
    for (final item in catalog) {
      if (item.id == materialId) {
        material = item;
        break;
      }
    }

    setState(() {
      draft.materialId = materialId;
      if (material == null) return;
      assignControllerText(draft.nameController, material.name);
      assignControllerText(draft.typeController, 'Material');
      assignControllerText(
        draft.unitCostController,
        formatNumericValue(
          material.unitCost,
          decimalDigits: 2,
          useGrouping: true,
        ),
      );
      assignControllerText(draft.unitController, material.unit);
      if (draft.quantityController.text.trim().isEmpty) {
        assignControllerText(draft.quantityController, '1');
      }
    });
    _handleCalculationChanged();
  }

  void _selectTypeMaterial(int index, String? type) {
    if (type == null) return;
    final draft = _materials[index];

    setState(() {
      assignControllerText(draft.typeController, type);
      if (type != 'Material') {
        draft.materialId = null;
        clearControllerText(draft.unitCostController);
        clearControllerText(draft.unitController);
      }
    });

    _handleCalculationChanged();
  }

  void _addPriceByRange() {
    setState(() {
      _rangePrices = [
        ..._rangePrices,
        _PriceRangeDraft(from: '', to: '', price: ''),
      ];
    });
  }

  void _removePriceByRange(int index) {
    final item = _rangePrices[index];
    setState(() {
      _rangePrices = [..._rangePrices]..removeAt(index);
    });
    item.dispose();
  }

  void _attachCalculationListeners() {
    _priceController.addListener(_handleCalculationChanged);
    _baseCostController.addListener(_handleCalculationChanged);
    for (final item in _materials) {
      _attachDraftCalculationListeners(item);
    }
  }

  void _attachDraftCalculationListeners(_MaterialDraft draft) {
    draft.quantityController.addListener(_handleCalculationChanged);
    draft.unitCostController.addListener(_handleCalculationChanged);
  }

  double get _baseCostCalculated {
    return _materials.fold<double>(0, (sum, item) {
      final quantity = parseNumericText(item.quantityController.text) ?? 0;
      final unitCost = parseNumericText(item.unitCostController.text) ?? 0;
      return sum + (quantity * unitCost);
    });
  }

  double get _priceCurrent => parseNumericText(_priceController.text) ?? 0;

  double get _baseCostCurrent => _autoCalculateBaseCost
      ? _baseCostCalculated
      : (parseNumericText(_baseCostController.text) ?? 0);

  double get _profitCurrent => _priceCurrent - _baseCostCurrent;

  void _handleCalculationChanged() {
    if (!mounted) return;

    if (_autoCalculateBaseCost) {
      final formatted = formatNumericValue(
        _baseCostCalculated,
        decimalDigits: 2,
        useGrouping: true,
      );

      if (_baseCostController.text != formatted) {
        _baseCostController.value = TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: formatted.length),
        );
        return;
      }
    }

    setState(() {});
  }

  Future<void> _loadExistingProductConfiguration() async {
    final productId = widget.item?.id;
    if (productId == null) return;

    setState(() => _isHydrating = true);
    try {
      final product = await ref
          .read(productsRepositoryProvider)
          .getById(productId);
      final materialsById = {
        for (final m in await ref.read(materialsRepositoryProvider).getAll())
          m.id: m,
      };
      final newMaterials =
          (product?.components ?? const <ProductComponentInput>[]).map((row) {
            final material = row.materialId == null
                ? null
                : materialsById[row.materialId];
            final quantity = _formatDecimal(row.quantity);
            final unitCost = formatNumericValue(
              material?.unitCost ?? row.unitCost,
              decimalDigits: 2,
              useGrouping: true,
            );
            final consumptionUnit = row.consumptionUnit.trim().isNotEmpty
                ? row.consumptionUnit
                : (material?.unit ?? '');
            final name = (material?.name ?? '').trim().isNotEmpty
                ? material!.name
                : (row.customName ?? '');
            return _MaterialDraft(
              materialId: row.materialId,
              name: name,
              type: row.type.isEmpty ? 'Material' : row.type,
              quantity: quantity,
              unitCost: unitCost,
              unit: consumptionUnit,
            );
          }).toList();

      final newRanges =
          (product?.rangePrices ?? const <ProductPriceRangeInput>[])
              .map(
                (row) => _PriceRangeDraft(
                  from: _formatDecimal(row.quantityFrom),
                  to: _formatDecimal(row.quantityTo),
                  price: formatNumericValue(
                    row.price,
                    decimalDigits: 2,
                    useGrouping: true,
                  ),
                ),
              )
              .toList();

      if (!mounted) return;
      setState(() {
        _pricingMode = product?.pricingMode == 'dynamic' ? 'Tiered' : 'Fixed';
        _autoCalculateBaseCost = product?.autoCalculateBaseCost ?? true;
        _taxable = product?.taxable ?? (_selectedType == ProductType.product);
        assignControllerText(
          _quantityDefaultController,
          _formatNullableDecimal(product?.defaultQuantity, fallback: '1'),
        );
        assignControllerText(
          _maxQuantityController,
          _formatNullableDecimal(product?.maxQuantity),
        );
        _replaceMaterialDrafts(newMaterials);
        _replacePriceRangeDrafts(newRanges);
      });
      _handleCalculationChanged();
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not load the product settings.'),
      );
    } finally {
      if (mounted) {
        setState(() => _isHydrating = false);
      }
    }
  }

  void _replaceMaterialDrafts(List<_MaterialDraft> drafts) {
    for (final item in _materials) {
      item.dispose();
    }
    _materials = drafts;
    for (final item in _materials) {
      _attachDraftCalculationListeners(item);
    }
  }

  void _replacePriceRangeDrafts(List<_PriceRangeDraft> drafts) {
    for (final item in _rangePrices) {
      item.dispose();
    }
    _rangePrices = drafts.isEmpty
        ? [
            _PriceRangeDraft(from: '1', to: '49', price: ''),
            _PriceRangeDraft(from: '50', to: '199', price: ''),
          ]
        : drafts;
  }

  String _formatDecimal(double value) {
    return formatNumericValue(value, decimalDigits: 2);
  }

  String _formatNullableDecimal(double? value, {String fallback = ''}) {
    if (value == null) return fallback;
    return formatNumericValue(value, decimalDigits: 2);
  }

  Future<void> _pickProductImage() async {
    final picked = await pickProductImage();
    if (!mounted || picked == null) return;

    if (picked.mimeType.trim().isNotEmpty &&
        !picked.mimeType.toLowerCase().startsWith('image/')) {
      ToastHelper.showWarning(context, 'Choose an image file.');
      return;
    }

    if (picked.sizeBytes > _maxProductImageBytes) {
      ToastHelper.showWarning(
        context,
        'The image is over 5 MB. Choose a smaller one.',
      );
      return;
    }

    setState(() {
      _pendingImage = picked;
      _removeImage = false;
    });
  }

  Future<void> _clearProductImage() async {
    setState(() {
      _pendingImage = null;
      _removeImage = true;
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final name = _conceptController.text.trim();
    final sku = _skuController.text.trim();
    if (name.isEmpty) {
      ToastHelper.showWarning(context, 'Enter the product name before saving.');
      return;
    }
    final productId = _draftProductId;

    final payload = ProductUpsertPayload(
      id: productId,
      type: _selectedType,
      name: name,
      description: _descriptionController.text.trim(),
      basePrice: parseNumericText(_priceController.text) ?? 0,
      baseCost: _baseCostCurrent,
      autoCalculateBaseCost: _autoCalculateBaseCost,
      pricingMode: _pricingMode == 'Tiered' ? 'dynamic' : 'fixed',
      defaultQuantity: parseNumericText(_quantityDefaultController.text),
      maxQuantity: parseNumericText(_maxQuantityController.text),
      categoryName: _categoryController.text.trim(),
      taxable: _taxable,
      measureUnit: _unitController.text.trim().isEmpty
          ? 'piece'
          : _unitController.text.trim(),
      sku: sku,
      imageUrl: _pendingImage != null || _removeImage
          ? ''
          : (widget.item?.imageUrl ?? ''),
      active: _active,
      components: List.generate(_materials.length, (index) {
        final item = _materials[index];
        return ProductComponentInput(
          type: item.typeController.text.trim(),
          materialId: item.materialId,
          customName: item.nameController.text.trim().isEmpty
              ? null
              : item.nameController.text.trim(),
          quantity: parseNumericText(item.quantityController.text) ?? 0,
          consumptionUnit: item.unitController.text.trim(),
          unitCost: parseNumericText(item.unitCostController.text) ?? 0,
          order: index,
        );
      }),
      rangePrices: _pricingMode == 'Tiered'
          ? _rangePrices
                .map(
                  (item) => ProductPriceRangeInput(
                    quantityFrom:
                        parseNumericText(item.fromController.text) ?? 0,
                    quantityTo: parseNumericText(item.toController.text) ?? 0,
                    price: parseNumericText(item.priceController.text) ?? 0,
                  ),
                )
                .toList()
          : const [],
    );

    setState(() => _isSaving = true);
    try {
      final savedId = await ref
          .read(productsRepositoryProvider)
          .upsert(payload);

      if (_pendingImage != null || _removeImage) {
        await ref
            .read(productsRepositoryProvider)
            .updateImage(
              savedId,
              imageUrl: _removeImage || _pendingImage == null
                  ? ''
                  : _pendingImage!.toDataUrl(),
            );
      }

      ref.invalidate(productsControllerProvider);
      if (!mounted) return;
      ToastHelper.showSuccess(
        context,
        widget.item == null ? 'Product created.' : 'Product updated.',
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not save the product.'),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }
}

class _ProductTabButton extends StatelessWidget {
  _ProductTabButton({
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

class _ProductSection extends StatelessWidget {
  _ProductSection({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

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
                  child: Text(
                    trText(title),
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (trailing != null) trailing!,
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

class _ProductFieldRow extends StatelessWidget {
  _ProductFieldRow({
    required this.label,
    required this.controller,
    this.maxLines = 1,
    this.suffixText,
    this.keyboardType,
    this.inputFormatters,
    this.enabled = true,
    this.helper,
    this.helperActionLabel,
    this.onHelperAction,
  });

  final String label;
  final TextEditingController controller;
  final int maxLines;
  final String? suffixText;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final bool enabled;
  final String? helper;
  final String? helperActionLabel;
  final VoidCallback? onHelperAction;

  @override
  Widget build(BuildContext context) {
    final actionButton = helperActionLabel != null && onHelperAction != null
        ? Padding(
            padding: EdgeInsets.only(top: 4),
            child: TextButton.icon(
              onPressed: onHelperAction,
              icon: Icon(Icons.layers_outlined, size: 16),
              label: Text(trText(helperActionLabel!)),
            ),
          )
        : null;

    final field = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          enabled: enabled,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          decoration: InputDecoration(
            hintText: suffixText == currentCurrencyCode() ? '0.00' : null,
            suffixText: suffixText == null ? null : trText(suffixText!),
            helperText: helper == null ? null : trText(helper!),
          ),
        ),
        if (actionButton != null) actionButton,
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 760;

        return Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trText(label),
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 6),
                    field,
                  ],
                )
              : Row(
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
                    Expanded(child: field),
                  ],
                ),
        );
      },
    );
  }
}

class _ProductTypeFieldRow extends StatelessWidget {
  _ProductTypeFieldRow({required this.value, required this.onChanged});

  final ProductType value;
  final ValueChanged<ProductType?> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 760;

        final field = DropdownButtonFormField<ProductType>(
          initialValue: value,
          isExpanded: true,
          menuMaxHeight: 320,
          borderRadius: appMenuBorderRadius,
          dropdownColor: AppColors.muted,
          elevation: 0,
          icon: appDropdownIcon,
          style: appDropdownTextStyle,
          decoration: appDropdownDecoration(),
          items: ProductType.values
              .map(
                (type) => DropdownMenuItem<ProductType>(
                  value: type,
                  child: Text(
                    trText(type.label),
                    overflow: TextOverflow.ellipsis,
                    style: appDropdownTextStyle,
                  ),
                ),
              )
              .toList(),
          onChanged: onChanged,
        );

        return Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trText('Type'),
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 6),
                    field,
                  ],
                )
              : Row(
                  children: [
                    SizedBox(
                      width: 220,
                      child: Text(
                        trText('Type'),
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(child: field),
                  ],
                ),
        );
      },
    );
  }
}

class _ProductDropdownFieldRow extends StatelessWidget {
  _ProductDropdownFieldRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 760;

        final field = DropdownButtonFormField<String>(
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
                  value: option,
                  child: Text(
                    trText(option),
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

        return Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trText(label),
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 6),
                    field,
                  ],
                )
              : Row(
                  children: [
                    SizedBox(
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
                    Expanded(child: field),
                  ],
                ),
        );
      },
    );
  }
}

class _ProductSwitchRow extends StatelessWidget {
  _ProductSwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.helper,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 760;

        return Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: stacked
              // Narrow: label (and helper) on the left, switch on the right.
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (helper != null) ...[
                            SizedBox(height: 4),
                            Text(
                              helper!,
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
                    SizedBox(width: 12),
                    AppSwitch(value: value, onChanged: onChanged),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 220,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (helper != null) ...[
                            SizedBox(height: 4),
                            Text(
                              helper!,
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
                    SizedBox(width: 8),
                    AppSwitch(value: value, onChanged: onChanged),
                  ],
                ),
        );
      },
    );
  }
}

class _ProductPriceRangesSection extends StatelessWidget {
  _ProductPriceRangesSection({
    required this.drafts,
    required this.onAdd,
    required this.onRemove,
  });

  final List<_PriceRangeDraft> drafts;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    return _ProductSection(
      title: 'Tiered pricing',
      trailing: TextButton.icon(
        onPressed: onAdd,
        icon: Icon(Icons.add, size: 16),
        label: Text(trText('Add range')),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Set quantity-based prices when the product uses tiered pricing.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 10),
          ...List.generate(
            drafts.length,
            (index) => _PriceRangeRow(
              key: ValueKey('precio_rango_$index'),
              index: index,
              draft: drafts[index],
              onRemove: drafts.length == 1 ? null : () => onRemove(index),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductCustomFieldRow extends StatelessWidget {
  _ProductCustomFieldRow({required this.label, required this.child});

  final String label;
  final Widget child;

  Widget _buildLabel(TextStyle style) => Text(trText(label), style: style);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 760;
        final labelStyle = TextStyle(
          color: AppColors.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        );

        return Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildLabel(labelStyle),
                    SizedBox(height: 6),
                    child,
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 220,
                      child: Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: _buildLabel(labelStyle),
                      ),
                    ),
                    Expanded(child: child),
                  ],
                ),
        );
      },
    );
  }
}

class _ProductProfitSummary extends StatelessWidget {
  _ProductProfitSummary({
    required this.price,
    required this.baseCost,
    required this.profit,
    required this.autoCalculation,
  });

  final double price;
  final double baseCost;
  final double profit;
  final bool autoCalculation;

  @override
  Widget build(BuildContext context) {
    final profitColor = profit >= 0 ? AppColors.success : AppColors.error;

    return Align(
      alignment: Alignment.centerRight,
      child: Wrap(
        spacing: 20,
        runSpacing: 10,
        children: [
          _ProfitMetric(label: 'Price', value: formatMoney(price)),
          _ProfitMetric(label: 'Base cost', value: formatMoney(baseCost)),
          _ProfitMetric(
            label: 'Profit',
            value: formatMoney(profit),
            valueColor: profitColor,
          ),
        ],
      ),
    );
  }
}

class _ProfitMetric extends StatelessWidget {
  _ProfitMetric({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: valueColor ?? AppColors.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _CompactFieldRow extends StatelessWidget {
  _CompactFieldRow({required this.label, required this.controller});

  final String label;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: TextFormField(
              controller: controller,
              decoration: InputDecoration(),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactDropdownRow extends StatelessWidget {
  _CompactDropdownRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: DropdownButtonFormField<String>(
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
                      value: option,
                      child: Text(
                        option,
                        overflow: TextOverflow.ellipsis,
                        style: appDropdownTextStyle,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactSelectRow extends StatelessWidget {
  _CompactSelectRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.emptyHintText = 'No data.',
    this.emptyMessage,
    this.emptyButtonLabel,
    this.onEmptyPressed,
  });

  final String label;
  final String? value;
  final List<({String value, String label})> options;
  final ValueChanged<String?> onChanged;
  final String emptyHintText;
  final String? emptyMessage;
  final String? emptyButtonLabel;
  final VoidCallback? onEmptyPressed;

  @override
  Widget build(BuildContext context) {
    final hasOptions = options.isNotEmpty;

    return Padding(
      padding: EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Padding(
              padding: EdgeInsets.only(top: 14),
              child: Text(
                label,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          Expanded(
            child: hasOptions
                ? DropdownButtonFormField<String?>(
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
                          (option) => DropdownMenuItem<String?>(
                            value: option.value,
                            child: Text(
                              option.label,
                              overflow: TextOverflow.ellipsis,
                              style: appDropdownTextStyle,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: onChanged,
                  )
                : EmptyFieldState(
                    hintText: emptyHintText,
                    message:
                        emptyMessage ?? 'No data available for this selector.',
                    buttonLabel: emptyButtonLabel ?? 'Add',
                    onPressed: onEmptyPressed ?? () {},
                  ),
          ),
        ],
      ),
    );
  }
}

class _MaterialRow extends StatelessWidget {
  _MaterialRow({
    required super.key,
    required this.index,
    required this.draft,
    required this.materialsCatalog,
    required this.onTypeChanged,
    required this.onMaterialChanged,
    required this.onAddMaterial,
    this.onRemove,
  });

  final int index;
  final _MaterialDraft draft;
  final List<MaterialItem> materialsCatalog;
  final ValueChanged<String?> onTypeChanged;
  final ValueChanged<String?> onMaterialChanged;
  final VoidCallback onAddMaterial;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final isMaterial = draft.typeController.text == 'Material';
    final materialOptions = [
      if (draft.materialId != null &&
          draft.nameController.text.trim().isNotEmpty &&
          !materialsCatalog.any((material) => material.id == draft.materialId))
        (value: draft.materialId!, label: draft.nameController.text.trim()),
      ...materialsCatalog.map(
        (material) => (value: material.id, label: material.name),
      ),
    ];

    return Container(
      margin: EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Material ${index + 1}',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (onRemove != null)
                IconButton(
                  onPressed: onRemove,
                  icon: Icon(Icons.close, size: 18),
                  splashRadius: 18,
                ),
            ],
          ),
          _CompactDropdownRow(
            label: 'Type',
            value: draft.typeController.text,
            options: const ['Material', 'Labor', 'Overhead cost'],
            onChanged: onTypeChanged,
          ),
          if (isMaterial)
            _CompactSelectRow(
              label: 'Name',
              value: draft.materialId,
              options: materialOptions,
              onChanged: onMaterialChanged,
              emptyHintText: 'No materials have been registered.',
              emptyMessage:
                  'No materials yet. Create one to use it in this product.',
              emptyButtonLabel: 'Create material',
              onEmptyPressed: onAddMaterial,
            )
          else
            _CompactFieldRow(label: 'Name', controller: draft.nameController),
          Row(
            children: [
              Expanded(
                child: _CompactFieldColumn(
                  label: 'Quantity',
                  controller: draft.quantityController,
                  keyboardType: TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [
                    NumericTextInputFormatter(maxDecimalDigits: 2),
                  ],
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: _CompactFieldColumn(
                  label: 'Unit cost',
                  controller: draft.unitCostController,
                  enabled: false,
                  suffixText: currentCurrencyCode(),
                  keyboardType: TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [
                    NumericTextInputFormatter(
                      useGrouping: true,
                      maxDecimalDigits: 2,
                      moneyInputBehavior: true,
                    ),
                  ],
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: _CompactFieldColumn(
                  label: 'Consumption unit',
                  controller: draft.unitController,
                  enabled: false,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PriceRangeRow extends StatelessWidget {
  _PriceRangeRow({
    required super.key,
    required this.index,
    required this.draft,
    this.onRemove,
  });

  final int index;
  final _PriceRangeDraft draft;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tier ${index + 1}',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (onRemove != null)
                IconButton(
                  onPressed: onRemove,
                  icon: Icon(Icons.close, size: 18),
                  splashRadius: 18,
                ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: _CompactFieldColumn(
                  label: 'From',
                  controller: draft.fromController,
                  keyboardType: TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [
                    NumericTextInputFormatter(maxDecimalDigits: 2),
                  ],
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: _CompactFieldColumn(
                  label: 'To',
                  controller: draft.toController,
                  keyboardType: TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [
                    NumericTextInputFormatter(maxDecimalDigits: 2),
                  ],
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: _CompactFieldColumn(
                  label: 'Price',
                  controller: draft.priceController,
                  suffixText: currentCurrencyCode(),
                  keyboardType: TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [
                    NumericTextInputFormatter(
                      useGrouping: true,
                      maxDecimalDigits: 2,
                      moneyInputBehavior: true,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CompactFieldColumn extends StatelessWidget {
  _CompactFieldColumn({
    required this.label,
    required this.controller,
    this.enabled = true,
    this.suffixText,
    this.keyboardType,
    this.inputFormatters,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;
  final String? suffixText;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(height: 6),
        TextFormField(
          controller: controller,
          enabled: enabled,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          decoration: InputDecoration(
            hintText: suffixText == currentCurrencyCode() ? '0.00' : null,
            suffixText: suffixText,
          ),
        ),
      ],
    );
  }
}

class _MaterialDraft {
  _MaterialDraft({
    required this.materialId,
    required String name,
    required String type,
    required String quantity,
    required String unitCost,
    required String unit,
  }) : nameController = seededTextController(name),
       typeController = seededTextController(type),
       quantityController = seededTextController(quantity),
       unitCostController = seededTextController(unitCost),
       unitController = seededTextController(unit);

  String? materialId;
  final TextEditingController nameController;
  final TextEditingController typeController;
  final TextEditingController quantityController;
  final TextEditingController unitCostController;
  final TextEditingController unitController;

  void dispose() {
    nameController.dispose();
    typeController.dispose();
    quantityController.dispose();
    unitCostController.dispose();
    unitController.dispose();
  }
}

class _PriceRangeDraft {
  _PriceRangeDraft({
    required String from,
    required String to,
    required String price,
  }) : fromController = seededTextController(from),
       toController = seededTextController(to),
       priceController = seededTextController(price);

  final TextEditingController fromController;
  final TextEditingController toController;
  final TextEditingController priceController;

  void dispose() {
    fromController.dispose();
    toController.dispose();
    priceController.dispose();
  }
}
