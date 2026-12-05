import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/expenses/application/expenses_controller.dart';
import 'package:invoicevelo/features/vendors/application/vendors_controller.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:invoicevelo/shared/widgets/us_fields.dart';

/// IRS threshold for Form 1099-NEC / 1099-MISC (payments made in 2026 and
/// later; it was $600 before). Confirm the current figure with a CPA.
const double form1099Threshold = 2000;

/// Card and third-party network payments are reported by the processor on
/// Form 1099-K, so they do not count toward the 1099-NEC total.
bool countsToward1099(PaymentMethod method) =>
    method != PaymentMethod.card && method != PaymentMethod.paypal;

/// Calendar-year total paid to each vendor that counts toward 1099-NEC.
Map<String, double> vendor1099Totals(Iterable<Expense> expenses, int year) {
  final totals = <String, double>{};
  for (final e in expenses) {
    if (e.vendorId.isEmpty || e.date.year != year) continue;
    if (!countsToward1099(e.paymentMethod)) continue;
    totals[e.vendorId] = (totals[e.vendorId] ?? 0) + e.amount;
  }
  return totals;
}

class VendorsPage extends ConsumerStatefulWidget {
  const VendorsPage({super.key});

  @override
  ConsumerState<VendorsPage> createState() => _VendorsPageState();
}

class _VendorsPageState extends ConsumerState<VendorsPage> {
  final _search = TextEditingController();
  final Set<String> _selected = <String>{};
  String _filter = 'active';
  bool _handledCreateRoute = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vendorsAsync = ref.watch(vendorsControllerProvider);
    final year = DateTime.now().year;
    final expenses =
        ref.watch(expensesControllerProvider).value ?? const <Expense>[];
    final totals = vendor1099Totals(expenses, year);
    final spend = <String, double>{};
    for (final e in expenses) {
      if (e.vendorId.isEmpty || e.date.year != year) continue;
      spend[e.vendorId] = (spend[e.vendorId] ?? 0) + e.amount;
    }

    final uri = GoRouterState.of(context).uri;
    if (uri.queryParameters['create'] != '1') {
      _handledCreateRoute = false;
    } else if (!_handledCreateRoute) {
      _handledCreateRoute = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await openVendorForm(context);
        if (mounted) context.go(RoutePaths.vendors);
      });
    }

    return ListView(
      children: [
        PageHeader(
          title: 'Vendors',
          subtitle:
              'Suppliers and contractors, W-9 details and 1099-NEC tracking.',
          actions: [
            ElevatedButton.icon(
              onPressed: () => openVendorForm(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New vendor'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        FilterBar(
          children: [
            SizedBox(
              width: 320,
              child: SearchField(
                hint: 'Search by name, company or email',
                controller: _search,
                onChanged: (v) =>
                    ref.read(vendorsSearchProvider.notifier).state = v,
              ),
            ),
            SizedBox(
              width: 220,
              child: SelectField<String>(
                label: 'Show',
                value: _filter,
                options: const [
                  'all',
                  'active',
                  'inactive',
                  '1099',
                  'missingW9',
                ],
                labelOf: (v) => switch (v) {
                  'active' => 'Active',
                  'inactive' => 'Inactive',
                  '1099' => '1099 eligible',
                  'missingW9' => 'Missing W-9',
                  _ => 'All vendors',
                },
                onChanged: (v) => setState(() => _filter = v ?? 'all'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        vendorsAsync.when(
          loading: () => LoadingStateWidget(message: 'Loading vendors...'),
          error: (e, _) => ErrorStateWidget(
            message: buildActionErrorMessage(e, 'Could not load vendors.'),
            onRetry: () => ref.invalidate(vendorsControllerProvider),
          ),
          data: (all) {
            if (all.isEmpty && _search.text.trim().isEmpty) {
              return EmptyStateWidget(
                title: 'No vendors yet',
                subtitle: 'Add the suppliers and contractors you pay.',
                action: ElevatedButton.icon(
                  onPressed: () => openVendorForm(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('New vendor'),
                ),
              );
            }
            final items = all.where((v) {
              switch (_filter) {
                case 'active':
                  return v.active;
                case 'inactive':
                  return !v.active;
                case '1099':
                  return v.is1099Eligible;
                case 'missingW9':
                  return v.is1099Eligible && !v.w9OnFile;
                default:
                  return true;
              }
            }).toList();
            _selected.removeWhere((id) => !items.any((v) => v.id == id));
            return AppDataTable(
              emptyTitle: 'No vendors match these filters.',
              emptySubtitle: 'Clear the search or change the filter.',
              toolbar: _selected.isEmpty
                  ? null
                  : TableSelectionToolbar(
                      count: _selected.length,
                      entityLabel: 'vendor',
                      onClear: () => setState(_selected.clear),
                      onDelete: _deleteSelected,
                    ),
              columns: [
                DataColumn(
                  label: Checkbox(
                    value:
                        items.isNotEmpty &&
                        items.every((v) => _selected.contains(v.id)),
                    onChanged: (c) => setState(() {
                      if (c == true) {
                        _selected.addAll(items.map((v) => v.id));
                      } else {
                        _selected.clear();
                      }
                    }),
                  ),
                ),
                const DataColumn(label: Text('Vendor')),
                const DataColumn(label: Text('Email / phone')),
                const DataColumn(label: Text('Tax classification')),
                const DataColumn(label: Text('TIN')),
                const DataColumn(label: Text('W-9')),
                DataColumn(label: Text('Paid $year'), numeric: true),
                const DataColumn(label: Text('Actions')),
              ],
              rows: [
                for (final v in items)
                  DataRow(
                    onSelectChanged: (_) => openVendorForm(context, v),
                    cells: [
                      DataCell(
                        Checkbox(
                          value: _selected.contains(v.id),
                          onChanged: (c) => setState(() {
                            if (c == true) {
                              _selected.add(v.id);
                            } else {
                              _selected.remove(v.id);
                            }
                          }),
                        ),
                      ),
                      DataCell(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              v.displayName,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: v.active ? null : AppColors.textMuted,
                              ),
                            ),
                            if (v.is1099Eligible)
                              Text(
                                '1099-NEC',
                                style: TextStyle(
                                  color: AppColors.primary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                      ),
                      DataCell(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(v.email),
                            if (v.phone.isNotEmpty)
                              Text(
                                v.phone,
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ),
                      DataCell(Text(v.entityType.label)),
                      DataCell(
                        Text(v.taxId.isEmpty ? '—' : '•••-••-${v.taxId}'),
                      ),
                      DataCell(
                        v.w9OnFile
                            ? Icon(
                                Icons.check_circle_rounded,
                                color: AppColors.success,
                                size: 18,
                              )
                            : v.is1099Eligible
                            ? Text(
                                'Request',
                                style: TextStyle(
                                  color: AppColors.warning,
                                  fontWeight: FontWeight.w600,
                                ),
                              )
                            : const Text('—'),
                      ),
                      DataCell(
                        _PaidCell(
                          total: spend[v.id] ?? 0,
                          reportable: v.is1099Eligible ? totals[v.id] ?? 0 : 0,
                        ),
                      ),
                      DataCell(
                        PopupMenuButton<String>(
                          icon: const Icon(Icons.more_horiz_rounded),
                          onSelected: (a) => _onAction(v, a),
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit'),
                            ),
                            PopupMenuItem(
                              value: 'toggle',
                              child: Text(v.active ? 'Deactivate' : 'Activate'),
                            ),
                            const PopupMenuDivider(),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(
                                'Delete',
                                style: TextStyle(color: AppColors.error),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _onAction(Vendor v, String action) async {
    switch (action) {
      case 'edit':
        await openVendorForm(context, v);
      case 'toggle':
        try {
          await ref.read(vendorsRepositoryProvider).toggle(v.id);
          ref.invalidate(vendorsControllerProvider);
          if (mounted) {
            ToastHelper.showSuccess(
              context,
              v.active ? 'Vendor deactivated.' : 'Vendor activated.',
            );
          }
        } catch (e) {
          if (mounted) {
            ToastHelper.showError(
              context,
              buildActionErrorMessage(e, 'Could not update the vendor.'),
            );
          }
        }
      case 'delete':
        await showDeleteConfirmation(
          context,
          entityLabel: 'vendor',
          message: 'Delete ${v.displayName}? This cannot be undone.',
          dependencyEntityType: 'vendor',
          dependencyIds: [v.id],
          onConfirmAsync: () async {
            await ref.read(vendorsRepositoryProvider).delete(v.id);
            ref.invalidate(vendorsControllerProvider);
            ref.invalidate(vendorsCatalogControllerProvider);
          },
        );
    }
  }

  Future<void> _deleteSelected() async {
    final ids = _selected.toList();
    await showDeleteConfirmation(
      context,
      entityLabel: 'vendors',
      message: 'Delete the ${ids.length} selected vendors?',
      dependencyEntityType: 'vendor',
      dependencyIds: ids,
      onConfirmAsync: () async {
        final repo = ref.read(vendorsRepositoryProvider);
        for (final id in ids) {
          await repo.delete(id);
        }
        ref.invalidate(vendorsControllerProvider);
        ref.invalidate(vendorsCatalogControllerProvider);
        if (mounted) setState(_selected.clear);
      },
    );
  }
}

class _PaidCell extends StatelessWidget {
  const _PaidCell({required this.total, required this.reportable});

  final double total;
  final double reportable;

  @override
  Widget build(BuildContext context) {
    final over = reportable >= form1099Threshold;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(formatMoney(total)),
        if (over)
          Text(
            '1099 required',
            style: TextStyle(
              color: AppColors.warning,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }
}

/// Create or edit a vendor.
Future<void> openVendorForm(BuildContext context, [Vendor? vendor]) {
  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ModalBase(
      title: vendor == null ? 'New vendor' : 'Edit ${vendor.displayName}',
      child: _VendorForm(vendor: vendor),
    ),
  );
}

class _VendorForm extends ConsumerStatefulWidget {
  const _VendorForm({this.vendor});

  final Vendor? vendor;

  @override
  ConsumerState<_VendorForm> createState() => _VendorFormState();
}

class _VendorFormState extends ConsumerState<_VendorForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _company;
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final TextEditingController _tinLast4;
  late final TextEditingController _notes;
  late final AddressControllers _address;
  late VendorEntityType _entity;
  late bool _is1099;
  late bool _w9;
  late bool _active;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final v = widget.vendor;
    _company = TextEditingController(text: v?.company ?? '');
    _name = TextEditingController(text: v?.name ?? '');
    _email = TextEditingController(text: v?.email ?? '');
    _phone = TextEditingController(text: v?.phone ?? '');
    _tinLast4 = TextEditingController(text: v?.taxId ?? '');
    _notes = TextEditingController(text: v?.notes ?? '');
    _address = AddressControllers(v?.mailingAddress ?? const PostalAddress());
    _entity = v?.entityType ?? VendorEntityType.soleProprietor;
    _is1099 = v?.is1099Eligible ?? false;
    _w9 = v?.w9OnFile ?? false;
    _active = v?.active ?? true;
  }

  @override
  void dispose() {
    for (final c in [_company, _name, _email, _phone, _tinLast4, _notes]) {
      c.dispose();
    }
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      ToastHelper.showWarning(context, 'Check the highlighted fields.');
      return;
    }
    if (_company.text.trim().isEmpty && _name.text.trim().isEmpty) {
      ToastHelper.showWarning(context, 'Enter a business or contact name.');
      return;
    }
    setState(() => _saving = true);
    final v = widget.vendor;
    final now = DateTime.now();
    final address = _address.value;
    try {
      await ref
          .read(vendorsRepositoryProvider)
          .upsert(
            Vendor(
              id: v?.id ?? '',
              number: v?.number ?? '',
              idNumber: v?.idNumber ?? '',
              name: _name.text.trim(),
              company: _company.text.trim(),
              // Only the last 4 digits are ever stored.
              taxId: maskTin(_tinLast4.text),
              contact: _name.text.trim(),
              phone: _phone.text.trim(),
              email: _email.text.trim(),
              address: address.singleLine,
              mailingAddress: address,
              entityType: _entity,
              is1099Eligible: _is1099,
              w9OnFile: _w9,
              notes: _notes.text.trim(),
              active: _active,
              createdAt: v?.createdAt ?? now,
              updatedAt: now,
            ),
          );
      ref.invalidate(vendorsControllerProvider);
      ref.invalidate(vendorsCatalogControllerProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
      ToastHelper.showSuccess(
        context,
        v == null ? 'Vendor created.' : 'Vendor updated.',
      );
    } catch (e) {
      if (mounted) {
        ToastHelper.showError(
          context,
          buildActionErrorMessage(e, 'Could not save the vendor.'),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final contact = FormBlock(
      title: 'Contact',
      icon: Icons.storefront_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormFieldWrapper(
            label: 'Business name (as shown on W-9)',
            child: TextFormField(controller: _company),
          ),
          const SizedBox(height: 10),
          FormFieldWrapper(
            label: 'Contact name',
            child: TextFormField(controller: _name),
          ),
          const SizedBox(height: 10),
          FormFieldWrapper(
            label: 'Email',
            child: TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: validateEmail,
            ),
          ),
          const SizedBox(height: 10),
          FormFieldWrapper(
            label: 'Phone',
            child: TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              inputFormatters: const [UsPhoneInputFormatter()],
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: validateUsPhone,
              decoration: const InputDecoration(hintText: '(512) 555-0100'),
            ),
          ),
          const SizedBox(height: 10),
          SwitchRow(
            label: 'Active',
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
        ],
      ),
    );

    final address = FormBlock(
      title: 'Mailing address',
      subtitle: 'Where Form 1099 copies are mailed.',
      icon: Icons.markunread_mailbox_outlined,
      child: UsAddressFields(controllers: _address),
    );

    final tax = FormBlock(
      title: 'W-9 & 1099',
      icon: Icons.assignment_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormFieldWrapper(
            label: 'Federal tax classification',
            child: DropdownButtonFormField<VendorEntityType>(
              initialValue: _entity,
              isExpanded: true,
              items: [
                for (final e in VendorEntityType.values)
                  DropdownMenuItem(value: e, child: Text(e.label)),
              ],
              onChanged: (v) => setState(() {
                _entity = v ?? _entity;
                _is1099 = _entity.usually1099;
              }),
            ),
          ),
          const SizedBox(height: 10),
          FormFieldWrapper(
            label: 'TIN — last 4 digits only',
            child: TextFormField(
              controller: _tinLast4,
              keyboardType: TextInputType.number,
              maxLength: 4,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (v) {
                final d = (v ?? '').trim();
                if (d.isEmpty) return null;
                return RegExp(r'^\d{4}$').hasMatch(d)
                    ? null
                    : 'Enter exactly 4 digits.';
              },
              decoration: const InputDecoration(
                hintText: '1234',
                prefixText: '•••-••-',
                counterText: '',
              ),
            ),
          ),
          Text(
            'For security, InvoiceVelo never stores a full SSN or EIN. Keep the signed W-9 in a secure place.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          SwitchRow(
            label: 'Signed W-9 on file',
            value: _w9,
            onChanged: (v) => setState(() => _w9 = v),
          ),
          SwitchRow(
            label: 'Eligible for 1099-NEC',
            helper:
                'Unincorporated service providers paid ${formatMoney(form1099Threshold, decimalDigits: 0)}+ a year (ACH, check, cash). Card and PayPal payments are excluded.',
            value: _is1099,
            onChanged: (v) => setState(() => _is1099 = v),
          ),
          const SizedBox(height: 10),
          FormFieldWrapper(
            label: 'Internal notes',
            child: TextFormField(controller: _notes, maxLines: 3),
          ),
        ],
      ),
    );

    return Form(
      key: _formKey,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < 980) {
                    return Column(
                      children: [
                        contact,
                        const SizedBox(height: 12),
                        address,
                        const SizedBox(height: 12),
                        tax,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: contact),
                      const SizedBox(width: 12),
                      Expanded(child: address),
                      const SizedBox(width: 12),
                      Expanded(child: tax),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          FormFooterActions(
            cancel: OutlinedButton(
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            primary: ElevatedButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_rounded),
              label: const Text('Save vendor'),
            ),
          ),
        ],
      ),
    );
  }
}
