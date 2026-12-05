import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/customers/application/customers_controller.dart';
import 'package:invoicevelo/features/estimates/application/estimates_controller.dart';
import 'package:invoicevelo/features/settings/application/settings_controller.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:invoicevelo/shared/widgets/us_fields.dart';

class CustomersPage extends ConsumerStatefulWidget {
  const CustomersPage({super.key});

  @override
  ConsumerState<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends ConsumerState<CustomersPage> {
  final _search = TextEditingController();
  final Set<String> _selected = <String>{};
  String _activeFilter = 'active';
  bool _exemptOnly = false;
  bool _handledCreateRoute = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final customersAsync = ref.watch(customersControllerProvider);
    final documents =
        ref.watch(documentsControllerProvider).value ?? const <SalesDocument>[];
    final balances = <String, double>{};
    for (final d in documents) {
      if (!d.isInvoice || d.isVoid || d.status == DocumentStatus.draft) {
        continue;
      }
      balances[d.customerId] = (balances[d.customerId] ?? 0) + d.balanceTotal;
    }

    final uri = GoRouterState.of(context).uri;
    if (uri.queryParameters['create'] != '1') {
      _handledCreateRoute = false;
    } else if (!_handledCreateRoute) {
      _handledCreateRoute = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await openCustomerForm(context);
        if (mounted) context.go(RoutePaths.customers);
      });
    }

    return ListView(
      children: [
        PageHeader(
          title: 'Customers',
          subtitle:
              'Billing and shipping addresses, payment terms and sales tax exemptions.',
          actions: [
            ElevatedButton.icon(
              onPressed: () => openCustomerForm(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New customer'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        FilterBar(
          children: [
            SizedBox(
              width: 320,
              child: SearchField(
                hint: 'Search by name, company, email or phone',
                controller: _search,
                onChanged: (v) =>
                    ref.read(customersSearchProvider.notifier).state = v,
              ),
            ),
            SizedBox(
              width: 180,
              child: SelectField<String>(
                label: 'Status',
                value: _activeFilter,
                options: const ['all', 'active', 'inactive'],
                labelOf: (v) => switch (v) {
                  'active' => 'Active',
                  'inactive' => 'Inactive',
                  _ => 'All',
                },
                onChanged: (v) => setState(() => _activeFilter = v ?? 'all'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: FilterChip(
                label: const Text('Tax exempt only'),
                selected: _exemptOnly,
                onSelected: (v) => setState(() => _exemptOnly = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        customersAsync.when(
          loading: () => LoadingStateWidget(message: 'Loading customers...'),
          error: (e, _) => ErrorStateWidget(
            message: buildActionErrorMessage(e, 'Could not load customers.'),
            onRetry: () => ref.invalidate(customersControllerProvider),
          ),
          data: (all) {
            if (all.isEmpty && _search.text.trim().isEmpty) {
              return EmptyStateWidget(
                title: 'No customers yet',
                subtitle: 'Add your first customer to start sending estimates.',
                action: ElevatedButton.icon(
                  onPressed: () => openCustomerForm(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('New customer'),
                ),
              );
            }
            final items = all.where((c) {
              if (_activeFilter == 'active' && !c.active) return false;
              if (_activeFilter == 'inactive' && c.active) return false;
              if (_exemptOnly && !c.taxExempt) return false;
              return true;
            }).toList();
            _selected.removeWhere((id) => !items.any((c) => c.id == id));
            return AppDataTable(
              emptyTitle: 'No customers match these filters.',
              emptySubtitle: 'Clear the search or change the filters.',
              toolbar: _selected.isEmpty
                  ? null
                  : TableSelectionToolbar(
                      count: _selected.length,
                      entityLabel: 'customer',
                      onClear: () => setState(_selected.clear),
                      onDelete: _deleteSelected,
                    ),
              columns: [
                DataColumn(
                  label: Checkbox(
                    value:
                        items.isNotEmpty &&
                        items.every((c) => _selected.contains(c.id)),
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        _selected.addAll(items.map((c) => c.id));
                      } else {
                        _selected.clear();
                      }
                    }),
                  ),
                ),
                const DataColumn(label: Text('Customer')),
                const DataColumn(label: Text('Email / phone')),
                const DataColumn(label: Text('Location')),
                const DataColumn(label: Text('Terms')),
                const DataColumn(label: Text('Sales tax')),
                const DataColumn(label: Text('Open balance'), numeric: true),
                const DataColumn(label: Text('Actions')),
              ],
              rows: [
                for (final c in items)
                  DataRow(
                    onSelectChanged: (_) => openCustomerForm(context, c),
                    cells: [
                      DataCell(
                        Checkbox(
                          value: _selected.contains(c.id),
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              _selected.add(c.id);
                            } else {
                              _selected.remove(c.id);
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
                              c.displayName,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: c.active ? null : AppColors.textMuted,
                              ),
                            ),
                            Text(
                              c.number,
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11,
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
                            Text(c.email),
                            if (c.phone.isNotEmpty)
                              Text(
                                c.phone,
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ),
                      DataCell(
                        Text(
                          [
                            c.city,
                            c.stateProvince,
                          ].where((p) => p.trim().isNotEmpty).join(', '),
                        ),
                      ),
                      DataCell(Text(c.paymentTerms.label)),
                      DataCell(
                        c.taxExempt
                            ? _Pill(
                                text: c.isExemptOn(DateTime.now())
                                    ? 'Exempt'
                                    : 'Certificate expired',
                                color: c.isExemptOn(DateTime.now())
                                    ? AppColors.success
                                    : AppColors.warning,
                              )
                            : const Text('Taxable'),
                      ),
                      DataCell(
                        Text(
                          formatMoney(balances[c.id] ?? 0),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      DataCell(
                        PopupMenuButton<String>(
                          icon: const Icon(Icons.more_horiz_rounded),
                          onSelected: (a) => _onAction(c, a),
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit'),
                            ),
                            const PopupMenuItem(
                              value: 'estimate',
                              child: Text('New estimate'),
                            ),
                            const PopupMenuItem(
                              value: 'invoice',
                              child: Text('New invoice'),
                            ),
                            PopupMenuItem(
                              value: 'toggle',
                              child: Text(c.active ? 'Deactivate' : 'Activate'),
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

  Future<void> _onAction(Customer c, String action) async {
    switch (action) {
      case 'edit':
        await openCustomerForm(context, c);
      case 'estimate':
        context.go('${RoutePaths.estimates}?create=1');
      case 'invoice':
        context.go('${RoutePaths.invoices}?create=1');
      case 'toggle':
        try {
          await ref.read(customersRepositoryProvider).toggle(c.id);
          ref.invalidate(customersControllerProvider);
          if (mounted) {
            ToastHelper.showSuccess(
              context,
              c.active ? 'Customer deactivated.' : 'Customer activated.',
            );
          }
        } catch (e) {
          if (mounted) {
            ToastHelper.showError(
              context,
              buildActionErrorMessage(e, 'Could not update the customer.'),
            );
          }
        }
      case 'delete':
        await showDeleteConfirmation(
          context,
          entityLabel: 'customer',
          message: 'Delete ${c.displayName}? This cannot be undone.',
          dependencyEntityType: 'customer',
          dependencyIds: [c.id],
          onConfirmAsync: () async {
            await ref.read(customersRepositoryProvider).delete(c.id);
            ref.invalidate(customersControllerProvider);
          },
        );
    }
  }

  Future<void> _deleteSelected() async {
    final ids = _selected.toList();
    await showDeleteConfirmation(
      context,
      entityLabel: 'customers',
      message: 'Delete the ${ids.length} selected customers?',
      dependencyEntityType: 'customer',
      dependencyIds: ids,
      onConfirmAsync: () async {
        final repo = ref.read(customersRepositoryProvider);
        for (final id in ids) {
          await repo.delete(id);
        }
        ref.invalidate(customersControllerProvider);
        if (mounted) setState(_selected.clear);
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.zero,
      decoration: BoxDecoration(color: Colors.transparent),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Create or edit a customer.
Future<void> openCustomerForm(BuildContext context, [Customer? customer]) {
  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ModalBase(
      title: customer == null ? 'New customer' : 'Edit ${customer.displayName}',
      child: _CustomerForm(customer: customer),
    ),
  );
}

class _CustomerForm extends ConsumerStatefulWidget {
  const _CustomerForm({this.customer});

  final Customer? customer;

  @override
  ConsumerState<_CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends ConsumerState<_CustomerForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _company;
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final TextEditingController _taxId;
  late final TextEditingController _certificate;
  late final TextEditingController _notes;
  late final AddressControllers _billing;
  late final AddressControllers _shipping;
  late bool _sameShipping;
  late bool _taxExempt;
  late TaxExemptionReason _reason;
  DateTime? _certExpires;
  late PaymentTerms _terms;
  late bool _active;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.customer;
    _company = TextEditingController(text: c?.company ?? '');
    _name = TextEditingController(text: c?.name ?? '');
    _email = TextEditingController(text: c?.email ?? '');
    _phone = TextEditingController(text: c?.phone ?? '');
    _taxId = TextEditingController(text: c?.taxId ?? '');
    _certificate = TextEditingController(text: c?.exemptionCertificate ?? '');
    _notes = TextEditingController(text: c?.notes ?? '');
    _billing = AddressControllers(c?.billingAddress ?? const PostalAddress());
    _shipping = AddressControllers(c?.shippingAddress ?? const PostalAddress());
    _sameShipping = c?.shippingSameAsBilling ?? true;
    _taxExempt = c?.taxExempt ?? false;
    _reason = c?.exemptionReason ?? TaxExemptionReason.none;
    if (_taxExempt && _reason == TaxExemptionReason.none) {
      _reason = TaxExemptionReason.resale;
    }
    _certExpires = c?.exemptionExpiresOn;
    _terms = c?.paymentTerms ?? PaymentTerms.net30;
    _active = c?.active ?? true;
    if (c == null) {
      final company = ref.read(companyProfileControllerProvider).value;
      if (company != null) _terms = company.defaultPaymentTerms;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _company,
      _name,
      _email,
      _phone,
      _taxId,
      _certificate,
      _notes,
    ]) {
      c.dispose();
    }
    _billing.dispose();
    _shipping.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      ToastHelper.showWarning(context, 'Check the highlighted fields.');
      return;
    }
    if (_company.text.trim().isEmpty && _name.text.trim().isEmpty) {
      ToastHelper.showWarning(context, 'Enter a company or contact name.');
      return;
    }
    if (_taxExempt && _certificate.text.trim().isEmpty) {
      ToastHelper.showWarning(
        context,
        'Keep an exemption certificate on file: enter its number to mark the customer exempt.',
      );
      return;
    }
    setState(() => _saving = true);
    final c = widget.customer;
    final billing = _billing.value;
    final now = DateTime.now();
    try {
      await ref
          .read(customersRepositoryProvider)
          .upsert(
            Customer(
              id: c?.id ?? '',
              number: c?.number ?? '',
              idNumber: c?.idNumber ?? '',
              name: _name.text.trim(),
              company: _company.text.trim(),
              taxId: _taxId.text.trim(),
              contact: _name.text.trim(),
              phone: _phone.text.trim(),
              email: _email.text.trim(),
              address: billing.singleLine,
              street: billing.street,
              apartmentSuite: billing.apartmentSuite,
              city: billing.city,
              stateProvince: billing.state,
              postalCode: billing.postalCode,
              country: billing.country,
              shippingAddress: _sameShipping
                  ? const PostalAddress()
                  : _shipping.value,
              shippingSameAsBilling: _sameShipping,
              taxExempt: _taxExempt,
              exemptionReason: _taxExempt ? _reason : TaxExemptionReason.none,
              exemptionCertificate: _taxExempt ? _certificate.text.trim() : '',
              exemptionExpiresOn: _taxExempt ? _certExpires : null,
              paymentTerms: _terms,
              notes: _notes.text.trim(),
              active: _active,
              createdAt: c?.createdAt ?? now,
              updatedAt: now,
            ),
          );
      ref.invalidate(customersControllerProvider);
      invalidateDocuments(ref);
      if (!mounted) return;
      Navigator.of(context).pop();
      ToastHelper.showSuccess(
        context,
        c == null ? 'Customer created.' : 'Customer updated.',
      );
    } catch (e) {
      if (mounted) {
        ToastHelper.showError(
          context,
          buildActionErrorMessage(e, 'Could not save the customer.'),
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
      icon: Icons.person_outline_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormFieldWrapper(
            label: 'Company name',
            child: TextFormField(
              controller: _company,
              decoration: const InputDecoration(
                hintText: 'Leave empty for individuals',
              ),
            ),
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
              decoration: const InputDecoration(
                hintText: 'billing@customer.com',
              ),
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
          FormFieldWrapper(
            label: 'Payment terms',
            child: DropdownButtonFormField<PaymentTerms>(
              initialValue: _terms,
              isExpanded: true,
              items: [
                for (final t in PaymentTerms.values)
                  DropdownMenuItem(value: t, child: Text(t.label)),
              ],
              onChanged: (v) => setState(() => _terms = v ?? _terms),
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

    final addresses = FormBlock(
      title: 'Bill to',
      icon: Icons.location_on_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UsAddressFields(controllers: _billing),
          const SizedBox(height: 14),
          SwitchRow(
            label: 'Ship to the billing address',
            value: _sameShipping,
            onChanged: (v) => setState(() => _sameShipping = v),
          ),
          if (!_sameShipping) ...[
            const SizedBox(height: 10),
            Text(
              'Ship to',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Sales tax is usually sourced to where goods are delivered.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 10),
            UsAddressFields(controllers: _shipping),
          ],
        ],
      ),
    );

    final tax = FormBlock(
      title: 'Sales tax',
      icon: Icons.receipt_long_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormFieldWrapper(
            label: 'Customer EIN (optional)',
            child: TextFormField(
              controller: _taxId,
              inputFormatters: const [EinInputFormatter()],
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: validateEin,
              decoration: const InputDecoration(hintText: '12-3456789'),
            ),
          ),
          const SizedBox(height: 10),
          SwitchRow(
            label: 'Tax exempt',
            helper: 'No sales tax is charged while the certificate is valid.',
            value: _taxExempt,
            onChanged: (v) => setState(() {
              _taxExempt = v;
              if (v && _reason == TaxExemptionReason.none) {
                _reason = TaxExemptionReason.resale;
              }
            }),
          ),
          if (_taxExempt) ...[
            const SizedBox(height: 10),
            FormFieldWrapper(
              label: 'Exemption reason',
              child: DropdownButtonFormField<TaxExemptionReason>(
                initialValue: _reason,
                isExpanded: true,
                items: [
                  for (final r in TaxExemptionReason.values.where(
                    (r) => r != TaxExemptionReason.none,
                  ))
                    DropdownMenuItem(value: r, child: Text(r.label)),
                ],
                onChanged: (v) => setState(() => _reason = v ?? _reason),
              ),
            ),
            const SizedBox(height: 10),
            FormFieldWrapper(
              label: 'Certificate / permit number',
              child: TextFormField(
                controller: _certificate,
                decoration: const InputDecoration(
                  hintText: 'e.g. Texas Form 01-339 or resale permit #',
                ),
              ),
            ),
            const SizedBox(height: 10),
            FormFieldWrapper(
              label: 'Certificate expires (optional)',
              child: InkWell(
                onTap: () async {
                  final picked = await showAppDatePicker(
                    context: context,
                    initialDate:
                        _certExpires ??
                        DateTime.now().add(const Duration(days: 365)),
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) setState(() => _certExpires = picked);
                },
                child: InputDecorator(
                  decoration: InputDecoration(
                    suffixIcon: _certExpires == null
                        ? const Icon(Icons.calendar_today_outlined, size: 16)
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 16),
                            onPressed: () =>
                                setState(() => _certExpires = null),
                          ),
                  ),
                  child: Text(
                    _certExpires == null
                        ? 'No expiration'
                        : formatAppDate(_certExpires),
                  ),
                ),
              ),
            ),
          ],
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
                        addresses,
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
                      Expanded(child: addresses),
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
              label: const Text('Save customer'),
            ),
          ),
        ],
      ),
    );
  }
}
