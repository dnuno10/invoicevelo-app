import 'dart:async';

import 'package:flutter/material.dart';
import 'package:invoicevelo/features/billing/application/subscription_controller.dart';
import 'package:invoicevelo/features/billing/presentation/upgrade_widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/customers/application/customers_controller.dart';
import 'package:invoicevelo/features/estimates/application/estimate_pdf_service.dart';
import 'package:invoicevelo/features/estimates/application/estimates_controller.dart';
import 'package:invoicevelo/features/incomes/application/incomes_controller.dart';
import 'package:invoicevelo/features/products/application/products_controller.dart';
import 'package:invoicevelo/features/settings/application/settings_controller.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/models/upsert_payloads.dart';
import 'package:invoicevelo/shared/utils/document_totals.dart';
import 'package:invoicevelo/shared/widgets/app_rich_text_editor.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:printing/printing.dart';

/// Estimates and invoices share one page, parametrized by [kind].
class DocumentsPage extends ConsumerStatefulWidget {
  const DocumentsPage({required this.kind, super.key});

  final DocumentKind kind;

  @override
  ConsumerState<DocumentsPage> createState() => _DocumentsPageState();
}

const String _overdueFilter = 'overdue';
const String _openFilter = 'open';

enum _ViewMode { table, board }

class _DocumentsPageState extends ConsumerState<DocumentsPage> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _busyIds = <String>{};
  final Set<String> _selectedIds = <String>{};
  bool _handledCreateRoute = false;
  String _appliedRouteQuery = '';
  String _statusFilter = filterAllId;
  String _customerFilter = filterAllId;
  _ViewMode _viewMode = _ViewMode.table;

  DocumentKind get _kind => widget.kind;
  bool get _isInvoice => _kind == DocumentKind.invoice;
  String get _routePath =>
      _isInvoice ? RoutePaths.invoices : RoutePaths.estimates;

  @override
  void initState() {
    super.initState();
    EstimatePdfService.prewarmFonts();
    unawaited(EstimatePdfService.prewarmDefaultAssets());
  }

  @override
  void didUpdateWidget(covariant DocumentsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind) {
      _statusFilter = filterAllId;
      _customerFilter = filterAllId;
      _selectedIds.clear();
      _searchController.clear();
      _viewMode = _ViewMode.table;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _setSearch(String value) {
    final provider = _isInvoice
        ? invoicesSearchProvider
        : estimatesSearchProvider;
    ref.read(provider.notifier).state = value;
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
      _setSearch(routeQuery);
    });
  }

  @override
  Widget build(BuildContext context) {
    final documentsAsync = ref.watch(
      _isInvoice ? invoicesControllerProvider : estimatesControllerProvider,
    );
    final customers =
        ref.watch(customersControllerProvider).value ?? const <Customer>[];
    final customersById = {for (final c in customers) c.id: c};

    final uri = GoRouterState.of(context).uri;
    final shouldCreate = uri.queryParameters['create'] == '1';
    _syncRouteQuery(uri.queryParameters['q']?.trim() ?? '');
    if (!shouldCreate) {
      _handledCreateRoute = false;
    } else if (!_handledCreateRoute) {
      _handledCreateRoute = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await _openEditor();
        if (mounted) context.go(_routePath);
      });
    }

    final statuses = _isInvoice ? invoiceStatuses : estimateStatuses;
    final statusOptions = <String>[
      filterAllId,
      if (_isInvoice) _openFilter,
      if (_isInvoice) _overdueFilter,
      ...statuses.map((s) => s.key),
    ];
    final sortedCustomers = [...customers]
      ..sort(
        (a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
      );

    return ListView(
      children: [
        PageHeader(
          title: _kind.pluralLabel,
          subtitle: _isInvoice
              ? 'Bill customers, track what is owed and record payments.'
              : 'Quote work, win approval and convert accepted estimates into invoices.',
          actions: [
            ElevatedButton.icon(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add_rounded),
              label: Text('New ${_kind.label.toLowerCase()}'),
            ),
          ],
        ),
        const _FreeUsageNote(),
        const SizedBox(height: 10),
        documentsAsync.maybeWhen(
          data: (docs) => _SummaryStrip(kind: _kind, documents: docs),
          orElse: () => const SizedBox.shrink(),
        ),
        const SizedBox(height: 10),
        FilterBar(
          children: [
            SizedBox(
              width: 300,
              child: SearchField(
                hint: 'Search by number, customer or PO',
                controller: _searchController,
                onChanged: _setSearch,
              ),
            ),
            SizedBox(
              width: 220,
              child: SelectField<String>(
                label: 'Status',
                value: _statusFilter,
                options: statusOptions,
                labelOf: (value) {
                  if (value == filterAllId) return 'All statuses';
                  if (value == _openFilter) return 'Open (unpaid)';
                  if (value == _overdueFilter) return 'Overdue';
                  return enumFromKey(
                    DocumentStatus.values,
                    value,
                    DocumentStatus.draft,
                  ).label;
                },
                onChanged: (value) =>
                    setState(() => _statusFilter = value ?? filterAllId),
              ),
            ),
            SizedBox(
              width: 240,
              child: SelectField<String>(
                label: 'Customer',
                value: customersById.containsKey(_customerFilter)
                    ? _customerFilter
                    : filterAllId,
                options: [filterAllId, ...sortedCustomers.map((c) => c.id)],
                labelOf: (id) => id == filterAllId
                    ? 'All customers'
                    : customersById[id]?.displayName ?? id,
                onChanged: (value) =>
                    setState(() => _customerFilter = value ?? filterAllId),
              ),
            ),
            if (!_isInvoice)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: SegmentedButton<_ViewMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: _ViewMode.table,
                      icon: Icon(Icons.table_rows_rounded, size: 18),
                      label: Text('List'),
                    ),
                    ButtonSegment(
                      value: _ViewMode.board,
                      icon: Icon(Icons.view_kanban_rounded, size: 18),
                      label: Text('Board'),
                    ),
                  ],
                  selected: {_viewMode},
                  onSelectionChanged: (value) =>
                      setState(() => _viewMode = value.first),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        documentsAsync.when(
          loading: () => LoadingStateWidget(
            message: 'Loading ${_kind.pluralLabel.toLowerCase()}...',
          ),
          error: (error, _) => ErrorStateWidget(
            message: buildActionErrorMessage(
              error,
              'Could not load ${_kind.pluralLabel.toLowerCase()}.',
            ),
            onRetry: () => invalidateDocuments(ref),
          ),
          data: (docs) {
            if (docs.isEmpty && _searchController.text.trim().isEmpty) {
              return EmptyStateWidget(
                title: 'No ${_kind.pluralLabel.toLowerCase()} yet',
                subtitle: _isInvoice
                    ? 'Create your first invoice, or convert an accepted estimate.'
                    : 'Create your first estimate to send a quote to a customer.',
                action: ElevatedButton.icon(
                  onPressed: () => _openEditor(),
                  icon: const Icon(Icons.add_rounded),
                  label: Text('New ${_kind.label.toLowerCase()}'),
                ),
              );
            }
            final filtered = docs.where(_matchesFilters).toList();
            if (!_isInvoice && _viewMode == _ViewMode.board) {
              return _EstimatesBoard(
                documents: filtered,
                customersById: customersById,
                busyIds: _busyIds,
                onOpen: (doc) => _openEditor(doc),
                onMove: _moveEstimate,
                onAction: (doc, action) => _onAction(doc, action),
                actionsFor: _actionsFor,
              );
            }
            return _buildTable(filtered, customersById);
          },
        ),
      ],
    );
  }

  bool _matchesFilters(SalesDocument doc) {
    if (_customerFilter != filterAllId && doc.customerId != _customerFilter) {
      return false;
    }
    switch (_statusFilter) {
      case filterAllId:
        return true;
      case _overdueFilter:
        return doc.isOverdue;
      case _openFilter:
        return doc.isInvoice &&
            !doc.isVoid &&
            doc.status != DocumentStatus.draft &&
            doc.balanceTotal > 0.005;
      default:
        return doc.status.key == _statusFilter;
    }
  }

  Widget _buildTable(
    List<SalesDocument> docs,
    Map<String, Customer> customersById,
  ) {
    final deletable = docs.where(_canDelete).map((d) => d.id).toSet();
    _selectedIds.removeWhere((id) => !deletable.contains(id));
    final allSelected =
        deletable.isNotEmpty && deletable.every(_selectedIds.contains);
    return AppDataTable(
      emptyTitle: 'Nothing matches these filters.',
      emptySubtitle: 'Clear the search or pick another status or customer.',
      toolbar: _selectedIds.isEmpty
          ? null
          : TableSelectionToolbar(
              count: _selectedIds.length,
              entityLabel: _kind.label.toLowerCase(),
              onDelete: _deleteSelected,
              onClear: () => setState(_selectedIds.clear),
            ),
      columns: [
        DataColumn(
          label: Checkbox(
            value: allSelected,
            onChanged: deletable.isEmpty
                ? null
                : (value) => setState(() {
                    if (value == true) {
                      _selectedIds.addAll(deletable);
                    } else {
                      _selectedIds.clear();
                    }
                  }),
          ),
        ),
        const DataColumn(label: Text('Number')),
        const DataColumn(label: Text('Customer')),
        const DataColumn(label: Text('Date')),
        DataColumn(label: Text(_isInvoice ? 'Due' : 'Valid until')),
        const DataColumn(label: Text('Total'), numeric: true),
        if (_isInvoice)
          const DataColumn(label: Text('Balance due'), numeric: true),
        const DataColumn(label: Text('Status')),
        const DataColumn(label: Text('Actions')),
      ],
      rows: [
        for (final doc in docs)
          DataRow(
            onSelectChanged: (_) => _openEditor(doc),
            cells: [
              DataCell(
                Checkbox(
                  value: _selectedIds.contains(doc.id),
                  onChanged: deletable.contains(doc.id)
                      ? (value) => setState(() {
                          if (value == true) {
                            _selectedIds.add(doc.id);
                          } else {
                            _selectedIds.remove(doc.id);
                          }
                        })
                      : null,
                ),
              ),
              DataCell(
                Text(
                  doc.number,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              DataCell(Text(_customerName(customersById, doc.customerId))),
              DataCell(Text(formatAppDate(doc.issueDate))),
              DataCell(_DueCell(document: doc)),
              DataCell(Text(formatMoney(doc.total))),
              if (_isInvoice)
                DataCell(
                  Text(
                    doc.isVoid ? '—' : formatMoney(doc.balanceTotal),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: doc.isOverdue ? AppColors.error : null,
                    ),
                  ),
                ),
              DataCell(DocumentStatusChip(document: doc)),
              DataCell(
                _busyIds.contains(doc.id)
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : _DocumentActionsMenu(
                        actions: _actionsFor(doc),
                        onSelected: (action) => _onAction(doc, action),
                      ),
              ),
            ],
          ),
      ],
    );
  }

  // ---------------------------------------------------------------- actions

  bool _canDelete(SalesDocument doc) => doc.status != DocumentStatus.converted;

  /// Extra warning for issued invoices: deleting removes them for good,
  /// together with any payments recorded against them.
  String _deleteWarning(Iterable<SalesDocument> docs) {
    final issued = docs.where((d) => d.isLocked).toList();
    if (issued.isEmpty) return '';
    final paid = issued.any((d) => d.paidTotal > 0.005);
    return paid
        ? ' Issued invoices are removed for good, and the payments recorded '
              'against them are deleted from Income too.'
        : ' Issued invoices are removed for good. To keep a record instead, '
              'void them.';
  }

  List<_DocAction> _actionsFor(SalesDocument doc) {
    final actions = <_DocAction>[
      _DocAction.edit,
      _DocAction.preview,
      _DocAction.download,
      _DocAction.duplicate,
    ];
    if (doc.status == DocumentStatus.draft) actions.add(_DocAction.markSent);
    if (doc.isEstimate) {
      if (doc.status == DocumentStatus.sent ||
          doc.status == DocumentStatus.viewed ||
          doc.status == DocumentStatus.declined ||
          doc.status == DocumentStatus.expired) {
        actions.add(_DocAction.markAccepted);
      }
      if (doc.status == DocumentStatus.sent ||
          doc.status == DocumentStatus.viewed ||
          doc.status == DocumentStatus.accepted) {
        actions.add(_DocAction.markDeclined);
      }
      if (doc.status != DocumentStatus.converted &&
          doc.status != DocumentStatus.declined) {
        actions.add(_DocAction.convert);
      }
      if (doc.status == DocumentStatus.converted &&
          doc.convertedDocumentId.isNotEmpty) {
        actions.add(_DocAction.openInvoice);
      }
    } else if (!doc.isVoid) {
      if (doc.status != DocumentStatus.draft && doc.balanceTotal > 0.005) {
        actions.add(_DocAction.recordPayment);
        actions.add(_DocAction.markPaid);
      }
      if (doc.paidTotal > 0.005) actions.add(_DocAction.payments);
      if (doc.status != DocumentStatus.draft && doc.paidTotal <= 0.005) {
        actions.add(_DocAction.voidInvoice);
      }
    }
    if (_canDelete(doc)) actions.add(_DocAction.delete);
    return actions;
  }

  Future<void> _onAction(SalesDocument doc, _DocAction action) async {
    switch (action) {
      case _DocAction.edit:
        await _openEditor(doc);
      case _DocAction.preview:
        await showDocumentPdfPreview(context, doc);
      case _DocAction.download:
        await _runBusy(doc, () async {
          final bytes = await EstimatePdfService.generate(doc);
          await Printing.sharePdf(bytes: bytes, filename: '${doc.number}.pdf');
        }, 'Could not generate the PDF.');
      case _DocAction.duplicate:
        await _duplicate(doc);
      case _DocAction.markSent:
        await _setStatus(doc, DocumentStatus.sent, 'Marked as sent.');
      case _DocAction.markAccepted:
        await _setStatus(doc, DocumentStatus.accepted, 'Estimate accepted.');
      case _DocAction.markDeclined:
        await _setStatus(doc, DocumentStatus.declined, 'Estimate declined.');
      case _DocAction.convert:
        await _convert(doc);
      case _DocAction.openInvoice:
        final invoice = await ref
            .read(documentsRepositoryProvider)
            .getById(doc.convertedDocumentId);
        if (!mounted || invoice == null) return;
        context.go(RoutePaths.invoices);
        await openDocumentEditor(context, DocumentKind.invoice, invoice);
      case _DocAction.recordPayment:
        await showRecordPaymentDialog(context, doc);
      case _DocAction.markPaid:
        await _runBusy(doc, () async {
          await ref.read(documentsRepositoryProvider).markPaid(doc.id);
          _refreshAfterPayment();
          if (mounted) {
            ToastHelper.showSuccess(context, '${doc.number} marked as paid.');
          }
        }, 'Could not record the payment.');
      case _DocAction.payments:
        await showRecordPaymentDialog(context, doc, historyOnly: true);
      case _DocAction.voidInvoice:
        await showVoidInvoiceDialog(context, doc);
      case _DocAction.delete:
        await showDeleteConfirmation(
          context,
          entityLabel: _kind.label.toLowerCase(),
          message:
              'Delete ${doc.number}? This cannot be undone.${_deleteWarning([doc])}',
          onConfirmAsync: () async {
            await ref.read(documentsRepositoryProvider).delete(doc.id);
            invalidateDocuments(ref);
            ref.invalidate(incomesControllerProvider);
          },
        );
    }
  }

  void _refreshAfterPayment() {
    invalidateDocuments(ref);
    ref.invalidate(incomesControllerProvider);
  }

  Future<void> _runBusy(
    SalesDocument doc,
    Future<void> Function() task,
    String fallback,
  ) async {
    setState(() => _busyIds.add(doc.id));
    try {
      await task();
    } catch (error) {
      if (mounted) {
        ToastHelper.showError(
          context,
          buildActionErrorMessage(error, fallback),
        );
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(doc.id));
    }
  }

  Future<void> _setStatus(
    SalesDocument doc,
    DocumentStatus status,
    String message,
  ) {
    return _runBusy(doc, () async {
      await ref.read(documentsRepositoryProvider).updateStatus(doc.id, status);
      invalidateDocuments(ref);
      if (mounted) ToastHelper.showSuccess(context, '${doc.number}: $message');
    }, 'Could not update the status.');
  }

  Future<void> _moveEstimate(SalesDocument doc, DocumentStatus status) async {
    if (doc.status == status) return;
    if (status == DocumentStatus.converted) {
      await _convert(doc);
      return;
    }
    if (doc.status == DocumentStatus.converted) {
      ToastHelper.showWarning(
        context,
        'This estimate was already converted into an invoice.',
      );
      return;
    }
    await _setStatus(doc, status, 'Moved to ${status.label}.');
  }

  Future<void> _convert(SalesDocument doc) async {
    await _runBusy(doc, () async {
      final invoiceId = await ref
          .read(documentsRepositoryProvider)
          .convertToInvoice(doc.id);
      invalidateDocuments(ref);
      final invoice = await ref
          .read(documentsRepositoryProvider)
          .getById(invoiceId);
      if (!mounted) return;
      ToastHelper.showSuccess(
        context,
        'Invoice ${invoice?.number ?? ''} created from ${doc.number}.',
      );
      if (invoice != null) {
        context.go(RoutePaths.invoices);
        await openDocumentEditor(context, DocumentKind.invoice, invoice);
      }
    }, 'Could not convert the estimate.');
  }

  Future<void> _duplicate(SalesDocument doc) async {
    await _runBusy(doc, () async {
      final repo = ref.read(documentsRepositoryProvider);
      final lines = await repo.getLines(documentId: doc.id);
      final today = _today();
      final span = doc.dueDate.difference(doc.issueDate);
      final id = await repo.upsert(
        DocumentUpsertPayload(
          kind: doc.kind,
          customerId: doc.customerId,
          issueDate: today,
          dueDate: today.add(span.isNegative ? Duration.zero : span),
          paymentTerms: doc.paymentTerms,
          partialDeposit: doc.partialDeposit,
          number: '',
          poNumber: '',
          discountType: doc.discountType,
          discountValue: doc.discountValue,
          taxRateId: doc.taxRateId,
          taxRateName: doc.taxRateName,
          taxPercent: doc.taxPercent,
          shippingAmount: doc.shippingAmount,
          shippingTaxable: doc.shippingTaxable,
          notes: doc.notes,
          privateNotes: doc.privateNotes,
          terms: doc.terms,
          footer: doc.footer,
          status: DocumentStatus.draft,
          lines: [
            for (final line in lines)
              DocumentLineInput(
                productId: line.productId.isEmpty ? null : line.productId,
                concept: line.concept,
                description: line.description,
                unitPrice: line.unitPrice,
                unit: line.unit,
                discount: line.discount,
                quantity: line.quantity,
                taxable: line.taxable,
                amount: line.amount,
                order: line.order,
              ),
          ],
        ),
      );
      invalidateDocuments(ref);
      final copy = await repo.getById(id);
      if (mounted) {
        ToastHelper.showSuccess(
          context,
          'Draft ${copy?.number ?? ''} created from ${doc.number}.',
        );
      }
    }, 'Could not duplicate the document.');
  }

  Future<void> _deleteSelected() async {
    final ids = _selectedIds.toList();
    final selected =
        (ref
                    .read(
                      _isInvoice
                          ? invoicesControllerProvider
                          : estimatesControllerProvider,
                    )
                    .value ??
                const <SalesDocument>[])
            .where((d) => _selectedIds.contains(d.id));
    await showDeleteConfirmation(
      context,
      entityLabel: _kind.pluralLabel.toLowerCase(),
      message:
          'Delete ${ids.length} ${ids.length == 1 ? _kind.label.toLowerCase() : _kind.pluralLabel.toLowerCase()}? This cannot be undone.${_deleteWarning(selected)}',
      onConfirmAsync: () async {
        final repo = ref.read(documentsRepositoryProvider);
        for (final id in ids) {
          await repo.delete(id);
        }
        invalidateDocuments(ref);
        ref.invalidate(incomesControllerProvider);
        if (mounted) setState(_selectedIds.clear);
      },
    );
  }

  Future<void> _openEditor([SalesDocument? doc]) async {
    // New documents count toward the Free monthly limit.
    if (doc == null && !await ensureCanCreateDocument(context, ref)) return;
    if (!mounted) return;
    await openDocumentEditor(context, _kind, doc);
  }
}

String _customerName(Map<String, Customer> byId, String id) =>
    byId[id]?.displayName ?? 'Unknown customer';

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

// ------------------------------------------------------------------ widgets

enum _DocAction {
  edit('Edit', Icons.edit_outlined),
  preview('Preview', Icons.visibility_outlined),
  download('Download PDF', Icons.download_rounded),
  duplicate('Duplicate', Icons.copy_rounded),
  markSent('Mark as sent', Icons.send_rounded),
  markAccepted('Mark accepted', Icons.thumb_up_alt_outlined),
  markDeclined('Mark declined', Icons.thumb_down_alt_outlined),
  convert('Convert to invoice', Icons.receipt_long_rounded),
  openInvoice('Open invoice', Icons.open_in_new_rounded),
  recordPayment('Record payment', Icons.payments_outlined),
  markPaid('Mark paid in full', Icons.paid_rounded),
  payments('Payment history', Icons.history_rounded),
  voidInvoice('Void invoice', Icons.block_rounded),
  delete('Delete', Icons.delete_outline_rounded);

  const _DocAction(this.label, this.icon);
  final String label;
  final IconData icon;

  bool get destructive => this == delete || this == voidInvoice;
}

class _DocumentActionsMenu extends StatelessWidget {
  const _DocumentActionsMenu({required this.actions, required this.onSelected});

  final List<_DocAction> actions;
  final ValueChanged<_DocAction> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_DocAction>(
      tooltip: 'Actions',
      icon: const Icon(Icons.more_horiz_rounded),
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final action in actions) ...[
          if (action.destructive) const PopupMenuDivider(),
          PopupMenuItem(
            value: action,
            child: Row(
              children: [
                Icon(
                  action.icon,
                  size: 18,
                  color: action.destructive ? AppColors.error : null,
                ),
                const SizedBox(width: 10),
                Text(
                  action.label,
                  style: TextStyle(
                    color: action.destructive ? AppColors.error : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Status badge that also flags overdue invoices.
class DocumentStatusChip extends StatelessWidget {
  const DocumentStatusChip({required this.document, super.key});

  final SalesDocument document;

  @override
  Widget build(BuildContext context) {
    if (!document.isOverdue) return StatusBadge(status: document.status);
    final color = documentStatusColor(document.status, overdue: true);
    return Container(
      padding: EdgeInsets.zero,
      decoration: BoxDecoration(color: Colors.transparent),
      child: Text(
        'Overdue',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _DueCell extends StatelessWidget {
  const _DueCell({required this.document});

  final SalesDocument document;

  @override
  Widget build(BuildContext context) {
    final days = document.daysOverdueOn(DateTime.now());
    if (days <= 0) return Text(formatAppDate(document.dueDate));
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(formatAppDate(document.dueDate)),
        Text(
          '$days day${days == 1 ? '' : 's'} late',
          style: TextStyle(color: AppColors.error, fontSize: 11),
        ),
      ],
    );
  }
}

class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({required this.kind, required this.documents});

  final DocumentKind kind;
  final List<SalesDocument> documents;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final List<_SummaryData> cards;
    if (kind == DocumentKind.invoice) {
      final open = documents.where(
        (d) =>
            !d.isVoid &&
            d.status != DocumentStatus.draft &&
            d.balanceTotal > 0.005,
      );
      final overdue = open.where((d) => d.isOverdueOn(today));
      final monthStart = DateTime(today.year, today.month);
      final paidThisMonth = documents
          .where(
            (d) =>
                d.status == DocumentStatus.paid &&
                !d.updatedAt.isBefore(monthStart),
          )
          .fold<double>(0, (sum, d) => sum + d.total);
      final drafts = documents.where((d) => d.status == DocumentStatus.draft);
      cards = [
        _SummaryData(
          'Outstanding',
          formatMoney(open.fold<double>(0, (s, d) => s + d.balanceTotal)),
          '${open.length} open invoice${open.length == 1 ? '' : 's'}',
          AppColors.primary,
        ),
        _SummaryData(
          'Overdue',
          formatMoney(overdue.fold<double>(0, (s, d) => s + d.balanceTotal)),
          '${overdue.length} past due',
          AppColors.error,
        ),
        _SummaryData(
          'Paid this month',
          formatMoney(paidThisMonth),
          'Invoices settled in full',
          AppColors.success,
        ),
        _SummaryData(
          'Drafts',
          '${drafts.length}',
          formatMoney(drafts.fold<double>(0, (s, d) => s + d.total)),
          AppColors.textSecondary,
        ),
      ];
    } else {
      final pending = documents.where(
        (d) =>
            d.status == DocumentStatus.sent ||
            d.status == DocumentStatus.viewed,
      );
      final won = documents.where((d) => d.status.isClosedWon);
      final decided = documents.where(
        (d) => d.status.isClosedWon || d.status == DocumentStatus.declined,
      );
      final winRate = decided.isEmpty ? 0 : won.length * 100 / decided.length;
      cards = [
        _SummaryData(
          'Awaiting response',
          formatMoney(pending.fold<double>(0, (s, d) => s + d.total)),
          '${pending.length} sent',
          AppColors.primary,
        ),
        _SummaryData(
          'Won',
          formatMoney(won.fold<double>(0, (s, d) => s + d.total)),
          '${won.length} accepted or converted',
          AppColors.success,
        ),
        _SummaryData(
          'Win rate',
          '${winRate.toStringAsFixed(0)}%',
          'Of decided estimates',
          AppColors.warning,
        ),
        _SummaryData(
          'Drafts',
          '${documents.where((d) => d.status == DocumentStatus.draft).length}',
          'Not sent yet',
          AppColors.textSecondary,
        ),
      ];
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1000
            ? 4
            : constraints.maxWidth >= 560
            ? 2
            : 1;
        final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final card in cards)
              SizedBox(
                width: width,
                child: _SummaryCard(data: card),
              ),
          ],
        );
      },
    );
  }
}

class _SummaryData {
  const _SummaryData(this.label, this.value, this.caption, this.color);
  final String label;
  final String value;
  final String caption;
  final Color color;
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.data});

  final _SummaryData data;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.container,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: data.color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                data.label,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            data.value,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            data.caption,
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------- kanban board

class _EstimatesBoard extends StatelessWidget {
  const _EstimatesBoard({
    required this.documents,
    required this.customersById,
    required this.busyIds,
    required this.onOpen,
    required this.onMove,
    required this.onAction,
    required this.actionsFor,
  });

  final List<SalesDocument> documents;
  final Map<String, Customer> customersById;
  final Set<String> busyIds;
  final ValueChanged<SalesDocument> onOpen;
  final Future<void> Function(SalesDocument, DocumentStatus) onMove;
  final Future<void> Function(SalesDocument, _DocAction) onAction;
  final List<_DocAction> Function(SalesDocument) actionsFor;

  static const _columns = [
    DocumentStatus.draft,
    DocumentStatus.sent,
    DocumentStatus.accepted,
    DocumentStatus.declined,
    DocumentStatus.converted,
  ];

  DocumentStatus _columnOf(SalesDocument doc) {
    if (doc.status == DocumentStatus.viewed) return DocumentStatus.sent;
    if (doc.status == DocumentStatus.expired) return DocumentStatus.declined;
    return doc.status;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 620,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _columns.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final status = _columns[index];
          final items = documents.where((d) => _columnOf(d) == status).toList();
          return SizedBox(
            width: 300,
            child: DragTarget<SalesDocument>(
              onWillAcceptWithDetails: (details) =>
                  _columnOf(details.data) != status,
              onAcceptWithDetails: (details) => onMove(details.data, status),
              builder: (context, candidate, _) {
                final highlighted = candidate.isNotEmpty;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  decoration: BoxDecoration(
                    color: AppColors.container,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: highlighted ? AppColors.ink : AppColors.border,
                      width: highlighted ? 1.5 : 1,
                    ),
                  ),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: documentStatusColor(status),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                status.label,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              '${items.length} · ${formatMoney(items.fold<double>(0, (s, d) => s + d.total), decimalDigits: 0)}',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: AppColors.border),
                      Expanded(
                        child: items.isEmpty
                            ? Center(
                                child: Text(
                                  'Drop estimates here',
                                  style: TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.all(10),
                                itemCount: items.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, i) {
                                  final doc = items[i];
                                  final card = _BoardCard(
                                    document: doc,
                                    customer: _customerName(
                                      customersById,
                                      doc.customerId,
                                    ),
                                    busy: busyIds.contains(doc.id),
                                    actions: actionsFor(doc),
                                    onTap: () => onOpen(doc),
                                    onAction: (a) => onAction(doc, a),
                                  );
                                  return Draggable<SalesDocument>(
                                    data: doc,
                                    feedback: Material(
                                      color: Colors.transparent,
                                      child: SizedBox(width: 280, child: card),
                                    ),
                                    childWhenDragging: Opacity(
                                      opacity: 0.35,
                                      child: card,
                                    ),
                                    child: card,
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _BoardCard extends StatelessWidget {
  const _BoardCard({
    required this.document,
    required this.customer,
    required this.busy,
    required this.actions,
    required this.onTap,
    required this.onAction,
  });

  final SalesDocument document;
  final String customer;
  final bool busy;
  final List<_DocAction> actions;
  final VoidCallback onTap;
  final ValueChanged<_DocAction> onAction;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      document.number,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      customer,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      formatMoney(document.total),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Valid until ${formatAppDate(document.dueDate)}',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              busy
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : _DocumentActionsMenu(
                      actions: actions,
                      onSelected: onAction,
                    ),
            ],
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- the editor

/// Opens the create/edit dialog for an estimate or invoice.
Future<void> openDocumentEditor(
  BuildContext context,
  DocumentKind kind, [
  SalesDocument? document,
]) {
  return showAppDialog<void>(
    barrierDismissible: false,
    context: context,
    builder: (_) => ModalBase(
      title: document == null
          ? 'New ${kind.label.toLowerCase()}'
          : '${kind.label} ${document.number}',
      child: _DocumentEditor(kind: kind, document: document),
    ),
  );
}

class _LineDraft {
  _LineDraft({
    this.productId,
    String concept = '',
    String description = '',
    double quantity = 1,
    double unitPrice = 0,
    double discount = 0,
    this.unit = '',
    this.taxable = true,
  }) : concept = TextEditingController(text: concept),
       description = TextEditingController(text: description),
       quantity = TextEditingController(text: _plainNumber(quantity)),
       unitPrice = TextEditingController(
         text: unitPrice == 0 ? '' : unitPrice.toStringAsFixed(2),
       ),
       discount = TextEditingController(
         text: discount == 0 ? '' : _plainNumber(discount),
       ),
       conceptFocus = FocusNode();

  factory _LineDraft.fromLine(DocumentLine line) => _LineDraft(
    productId: line.productId.isEmpty ? null : line.productId,
    concept: line.concept,
    description: line.description,
    quantity: line.quantity,
    unitPrice: line.unitPrice,
    discount: line.discount,
    unit: line.unit,
    taxable: line.taxable,
  );

  final Key key = UniqueKey();
  String? productId;
  String unit;
  bool taxable;
  final TextEditingController concept;
  final TextEditingController description;
  final TextEditingController quantity;
  final TextEditingController unitPrice;
  final TextEditingController discount;
  final FocusNode conceptFocus;

  double get qty => parseNumericText(quantity.text) ?? 0;
  double get price => parseNumericText(unitPrice.text) ?? 0;
  double get discountPercent =>
      (parseNumericText(discount.text) ?? 0).clamp(0, 100).toDouble();
  bool get isBlank => concept.text.trim().isEmpty && price == 0;

  TotalsLine get totalsLine => TotalsLine(
    quantity: qty,
    unitPrice: price,
    discountPercent: discountPercent,
    taxable: taxable,
  );

  void dispose() {
    concept.dispose();
    description.dispose();
    quantity.dispose();
    unitPrice.dispose();
    discount.dispose();
    conceptFocus.dispose();
  }
}

String _plainNumber(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value
      .toStringAsFixed(4)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

class _DocumentEditor extends ConsumerStatefulWidget {
  const _DocumentEditor({required this.kind, this.document});

  final DocumentKind kind;
  final SalesDocument? document;

  @override
  ConsumerState<_DocumentEditor> createState() => _DocumentEditorState();
}

class _DocumentEditorState extends ConsumerState<_DocumentEditor> {
  final _numberController = TextEditingController();
  final _poController = TextEditingController();
  final _discountController = TextEditingController();
  final _shippingController = TextEditingController();
  final _depositController = TextEditingController();
  late final quill.QuillController _notes;
  late final quill.QuillController _terms;
  late final quill.QuillController _footer;
  late final quill.QuillController _privateNotes;
  final List<_LineDraft> _lines = [];

  String? _customerId;
  late DateTime _issueDate;
  late DateTime _dueDate;
  PaymentTerms _terms_ = PaymentTerms.net30;
  String _discountType = 'amount';
  String _taxRateId = '';
  bool _shippingTaxable = false;
  bool _loading = true;
  bool _defaultsApplied = false;
  DocumentStatus? _saving;
  String _suggestedNumber = '';

  SalesDocument? get _doc => widget.document;
  bool get _isInvoice => widget.kind == DocumentKind.invoice;
  bool get _numberLocked => _doc?.isLocked ?? false;
  bool get _readOnly => _doc?.isVoid ?? false;

  @override
  void initState() {
    super.initState();
    final doc = _doc;
    final today = _today();
    _issueDate = doc?.issueDate ?? today;
    _dueDate = doc?.dueDate ?? today.add(const Duration(days: 30));
    _terms_ = doc?.paymentTerms ?? PaymentTerms.net30;
    _customerId = doc?.customerId;
    _numberController.text = doc?.number ?? '';
    _poController.text = doc?.poNumber ?? '';
    _discountType = doc?.discountType == 'percent' ? 'percent' : 'amount';
    _discountController.text = (doc?.discountValue ?? 0) == 0
        ? ''
        : _plainNumber(doc!.discountValue);
    _shippingController.text = (doc?.shippingAmount ?? 0) == 0
        ? ''
        : doc!.shippingAmount.toStringAsFixed(2);
    _depositController.text = (doc?.partialDeposit ?? 0) == 0
        ? ''
        : doc!.partialDeposit.toStringAsFixed(2);
    _taxRateId = doc?.taxRateId ?? '';
    _shippingTaxable = doc?.shippingTaxable ?? false;
    _notes = buildRichTextController(doc?.notes);
    _terms = buildRichTextController(doc?.terms);
    _footer = buildRichTextController(doc?.footer);
    _privateNotes = buildRichTextController(doc?.privateNotes);
    unawaited(_load());
  }

  Future<void> _load() async {
    final repo = ref.read(documentsRepositoryProvider);
    try {
      if (_doc != null) {
        final lines = await repo.getLines(documentId: _doc!.id);
        _lines.addAll(lines.map(_LineDraft.fromLine));
      }
      _suggestedNumber = await repo.nextNumber(widget.kind);
      if (_doc == null) _numberController.text = _suggestedNumber;
    } catch (_) {
      // Editor still works; the repository assigns a number on save.
    }
    if (_lines.isEmpty) _lines.add(_LineDraft());
    if (mounted) setState(() => _loading = false);
  }

  void _applyCompanyDefaults(CompanyProfile company) {
    if (_defaultsApplied || _doc != null) return;
    _defaultsApplied = true;
    _taxRateId = company.taxes.defaultRate;
    _shippingTaxable = company.taxes.shippingTaxable;
    if (_isInvoice) {
      _terms_ = company.defaultPaymentTerms;
      _dueDate = _terms_.dueDateFrom(_issueDate);
    } else {
      _dueDate = _issueDate.add(Duration(days: company.estimateValidDays));
    }
    if (!richTextControllerHasContent(_notes)) {
      replaceRichTextControllerContent(_notes, company.notesDefault);
    }
    if (!richTextControllerHasContent(_terms)) {
      final terms = [
        company.termsDefault,
        if (_isInvoice && company.paymentInstructions.trim().isNotEmpty)
          company.paymentInstructions,
      ].where((t) => richTextPlainTextFromStorage(t).trim().isNotEmpty);
      replaceRichTextControllerContent(
        _terms,
        terms.map(richTextPlainTextFromStorage).join('\n\n'),
      );
    }
    if (!richTextControllerHasContent(_footer)) {
      replaceRichTextControllerContent(_footer, company.footerDefault);
    }
    if (!richTextControllerHasContent(_privateNotes)) {
      replaceRichTextControllerContent(
        _privateNotes,
        company.privateNotesDefault,
      );
    }
  }

  @override
  void dispose() {
    _numberController.dispose();
    _poController.dispose();
    _discountController.dispose();
    _shippingController.dispose();
    _depositController.dispose();
    _notes.dispose();
    _terms.dispose();
    _footer.dispose();
    _privateNotes.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------ helpers

  CompanyTaxRate? _rateFor(CompanyProfile? company) {
    if (_taxRateId.isEmpty || company == null) return null;
    for (final rate in company.taxes.rates) {
      if (rate.id == _taxRateId) return rate;
    }
    return null;
  }

  double _taxPercentFor(CompanyProfile? company) {
    final rate = _rateFor(company);
    if (rate != null) return rate.effectivePercent;
    // Rate was removed from settings: keep the one stored on the document.
    if (_doc != null && _doc!.taxRateId == _taxRateId) return _doc!.taxPercent;
    return 0;
  }

  DocumentTotals _totals(CompanyProfile? company, Customer? customer) {
    return DocumentTotals.compute(
      lines: _lines.where((l) => !l.isBlank).map((l) => l.totalsLine).toList(),
      discountType: _discountType,
      discountValue: parseNumericText(_discountController.text) ?? 0,
      taxPercent: _taxPercentFor(company),
      shipping: parseNumericText(_shippingController.text) ?? 0,
      shippingTaxable: _shippingTaxable,
      taxExempt: customer?.isExemptOn(_issueDate) ?? false,
    );
  }

  Future<void> _pickDate({required bool due}) async {
    final picked = await showAppDatePicker(
      context: context,
      initialDate: due ? _dueDate : _issueDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (due) {
        _dueDate = picked;
        if (_isInvoice) _terms_ = PaymentTerms.custom;
      } else {
        final span = _dueDate.difference(_issueDate);
        _issueDate = picked;
        if (_isInvoice && _terms_ != PaymentTerms.custom) {
          _dueDate = _terms_.dueDateFrom(picked);
        } else {
          _dueDate = picked.add(span.isNegative ? Duration.zero : span);
        }
      }
    });
  }

  void _onCustomerChanged(String? id, List<Customer> customers) {
    setState(() {
      _customerId = id;
      if (_isInvoice && _doc == null && id != null) {
        final customer = customers.where((c) => c.id == id).firstOrNull;
        if (customer != null) {
          _terms_ = customer.paymentTerms;
          if (_terms_ != PaymentTerms.custom) {
            _dueDate = _terms_.dueDateFrom(_issueDate);
          }
        }
      }
    });
  }

  void _applyProduct(_LineDraft line, Product product) {
    setState(() {
      line.productId = product.id;
      line.concept.text = product.name;
      line.description.text = product.description;
      line.unitPrice.text = product.basePrice.toStringAsFixed(2);
      line.unit = product.unit;
      line.taxable = product.taxable;
      if (line.qty <= 0) line.quantity.text = '1';
    });
  }

  void _addLine() => setState(() => _lines.add(_LineDraft()));

  void _removeLine(_LineDraft line) {
    setState(() {
      _lines.remove(line);
      if (_lines.isEmpty) _lines.add(_LineDraft());
    });
    line.dispose();
  }

  // --------------------------------------------------------------- save

  Future<void> _save(DocumentStatus status) async {
    final company = ref.read(companyProfileControllerProvider).value;
    final customerId = _customerId;
    if (customerId == null || customerId.isEmpty) {
      ToastHelper.showWarning(context, 'Choose a customer first.');
      return;
    }
    final lines = _lines.where((l) => !l.isBlank).toList();
    if (lines.isEmpty) {
      ToastHelper.showWarning(context, 'Add at least one line item.');
      return;
    }
    for (final line in lines) {
      if (line.concept.text.trim().isEmpty) {
        ToastHelper.showWarning(context, 'Every line item needs a name.');
        return;
      }
      if (line.qty <= 0) {
        ToastHelper.showWarning(
          context,
          'Quantity must be greater than 0 for "${line.concept.text.trim()}".',
        );
        return;
      }
    }
    if (_dueDate.isBefore(_issueDate)) {
      ToastHelper.showWarning(
        context,
        _isInvoice
            ? 'The due date cannot be before the invoice date.'
            : 'The valid-until date cannot be before the estimate date.',
      );
      return;
    }
    final rate = _rateFor(company);
    setState(() => _saving = status);
    try {
      final repo = ref.read(documentsRepositoryProvider);
      await repo.upsert(
        DocumentUpsertPayload(
          id: _doc?.id,
          kind: widget.kind,
          customerId: customerId,
          issueDate: _issueDate,
          dueDate: _dueDate,
          paymentTerms: _isInvoice ? _terms_ : PaymentTerms.custom,
          partialDeposit: parseNumericText(_depositController.text) ?? 0,
          number: _numberController.text.trim(),
          poNumber: _poController.text.trim(),
          discountType: _discountType,
          discountValue: parseNumericText(_discountController.text) ?? 0,
          taxRateId: _taxRateId,
          taxRateName: rate?.name ?? _doc?.taxRateName ?? '',
          taxPercent: _taxPercentFor(company),
          shippingAmount: parseNumericText(_shippingController.text) ?? 0,
          shippingTaxable: _shippingTaxable,
          notes: serializeRichTextController(_notes),
          privateNotes: serializeRichTextController(_privateNotes),
          terms: serializeRichTextController(_terms),
          footer: serializeRichTextController(_footer),
          status: status,
          lines: [
            for (var i = 0; i < lines.length; i++)
              DocumentLineInput(
                productId: lines[i].productId,
                concept: lines[i].concept.text.trim(),
                description: lines[i].description.text.trim(),
                unitPrice: lines[i].price,
                unit: lines[i].unit,
                discount: lines[i].discountPercent,
                quantity: lines[i].qty,
                taxable: lines[i].taxable,
                amount: lines[i].totalsLine.netAmount,
                order: i,
              ),
          ],
        ),
      );
      invalidateDocuments(ref);
      if (!mounted) return;
      Navigator.of(context).pop();
      ToastHelper.showSuccess(
        context,
        _doc == null
            ? '${widget.kind.label} created.'
            : '${widget.kind.label} ${_doc!.number} saved.',
      );
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not save the document.'),
      );
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  // -------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final company = ref.watch(companyProfileControllerProvider).value;
    final customers =
        ref.watch(customersControllerProvider).value ?? const <Customer>[];
    final products =
        ref.watch(productsControllerProvider).value ?? const <Product>[];
    if (company != null) _applyCompanyDefaults(company);

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final customer = customers.where((c) => c.id == _customerId).firstOrNull;
    final totals = _totals(company, customer);
    final rate = _rateFor(company);
    final exempt = customer?.isExemptOn(_issueDate) ?? false;
    final paid = _doc?.paidTotal ?? 0;
    final deposit = parseNumericText(_depositController.text) ?? 0;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 12),
            child: AbsorbPointer(
              absorbing: _readOnly,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_readOnly)
                    _Banner(
                      color: AppColors.error,
                      icon: Icons.block_rounded,
                      text:
                          'This invoice is void${_doc!.voidReason.isEmpty ? '' : ': ${_doc!.voidReason}'}. It is kept for your records and cannot be edited.',
                    ),
                  if (!_readOnly && _numberLocked)
                    _Banner(
                      color: AppColors.primary,
                      icon: Icons.lock_outline_rounded,
                      text:
                          'This invoice has been issued, so its number is locked. To cancel it, void it (keeps a record) or delete it.',
                    ),
                  _buildHeader(company, customers, customer, exempt),
                  const SizedBox(height: 12),
                  _Section(
                    title: 'Line items',
                    icon: Icons.list_alt_rounded,
                    child: _buildLines(products),
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final notes = _buildNotes();
                      final summary = _buildSummary(
                        company,
                        totals,
                        rate,
                        exempt,
                        paid,
                        deposit,
                      );
                      if (constraints.maxWidth < 900) {
                        return Column(
                          children: [
                            notes,
                            const SizedBox(height: 12),
                            summary,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: notes),
                          const SizedBox(width: 12),
                          Expanded(flex: 2, child: summary),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _buildFooterButtons(),
      ],
    );
  }

  Widget _buildHeader(
    CompanyProfile? company,
    List<Customer> customers,
    Customer? customer,
    bool exempt,
  ) {
    final sorted = [...customers]
      ..sort(
        (a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
      );
    final customerBlock = _Section(
      title: 'Bill to',
      icon: Icons.person_outline_rounded,
      child: customers.isEmpty
          ? EmptyFieldState(
              hintText: 'No customers yet.',
              message: 'Add a customer before creating this document.',
              buttonLabel: 'Add customer',
              onPressed: () {
                Navigator.of(context).pop();
                context.go('${RoutePaths.customers}?create=1');
              },
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: customer?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    hintText: 'Select a customer',
                  ),
                  items: [
                    for (final c in sorted)
                      DropdownMenuItem(
                        value: c.id,
                        child: Text(
                          c.displayName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) => _onCustomerChanged(id, customers),
                ),
                if (customer != null) ...[
                  const SizedBox(height: 10),
                  _AddressPreview(customer: customer),
                ],
                if (exempt) ...[
                  const SizedBox(height: 10),
                  _Banner(
                    color: AppColors.success,
                    icon: Icons.verified_outlined,
                    text:
                        'Tax-exempt customer (${customer!.exemptionReason.label}${customer.exemptionCertificate.isEmpty ? '' : ', certificate ${customer.exemptionCertificate}'}). No sales tax will be charged.',
                    dense: true,
                  ),
                ],
              ],
            ),
    );

    final datesBlock = _Section(
      title: 'Dates & terms',
      icon: Icons.event_outlined,
      child: Column(
        children: [
          _DateField(
            label: _isInvoice ? 'Invoice date' : 'Estimate date',
            value: _issueDate,
            onTap: () => _pickDate(due: false),
          ),
          const SizedBox(height: 10),
          if (_isInvoice) ...[
            FormFieldWrapper(
              label: 'Payment terms',
              child: DropdownButtonFormField<PaymentTerms>(
                initialValue: _terms_,
                isExpanded: true,
                items: [
                  for (final t in PaymentTerms.values)
                    DropdownMenuItem(value: t, child: Text(t.label)),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _terms_ = value;
                    if (value != PaymentTerms.custom) {
                      _dueDate = value.dueDateFrom(_issueDate);
                    }
                  });
                },
              ),
            ),
            const SizedBox(height: 10),
          ],
          _DateField(
            label: _isInvoice ? 'Due date' : 'Valid until',
            value: _dueDate,
            onTap: () => _pickDate(due: true),
          ),
        ],
      ),
    );

    final refBlock = _Section(
      title: 'Reference',
      icon: Icons.tag_rounded,
      child: Column(
        children: [
          FormFieldWrapper(
            label: '${widget.kind.label} #',
            child: TextFormField(
              controller: _numberController,
              readOnly: _numberLocked,
              decoration: InputDecoration(
                helperText: _numberLocked
                    ? 'Locked after the invoice is issued.'
                    : _suggestedNumber.isEmpty
                    ? null
                    : 'Next in sequence: $_suggestedNumber',
                suffixIcon: _numberLocked
                    ? const Icon(Icons.lock_outline_rounded, size: 18)
                    : null,
              ),
            ),
          ),
          const SizedBox(height: 10),
          FormFieldWrapper(
            label: 'P.O. number',
            child: TextFormField(
              controller: _poController,
              decoration: const InputDecoration(
                hintText: 'Customer purchase order (optional)',
              ),
            ),
          ),
          const SizedBox(height: 10),
          FormFieldWrapper(
            label: _isInvoice ? 'Deposit requested' : 'Deposit required',
            child: _MoneyField(
              controller: _depositController,
              onChanged: () => setState(() {}),
            ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 980) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: customerBlock),
              const SizedBox(width: 12),
              Expanded(child: datesBlock),
              const SizedBox(width: 12),
              Expanded(child: refBlock),
            ],
          );
        }
        return Column(
          children: [
            customerBlock,
            const SizedBox(height: 12),
            datesBlock,
            const SizedBox(height: 12),
            refBlock,
          ],
        );
      },
    );
  }

  Widget _buildLines(List<Product> products) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 860;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: const [
                    Expanded(flex: 6, child: _ColumnLabel('Item')),
                    SizedBox(width: 8),
                    SizedBox(width: 80, child: _ColumnLabel('Qty')),
                    SizedBox(width: 8),
                    SizedBox(width: 120, child: _ColumnLabel('Rate')),
                    SizedBox(width: 8),
                    SizedBox(width: 80, child: _ColumnLabel('Disc. %')),
                    SizedBox(width: 8),
                    SizedBox(width: 64, child: _ColumnLabel('Taxable')),
                    SizedBox(width: 8),
                    SizedBox(
                      width: 110,
                      child: _ColumnLabel('Amount', end: true),
                    ),
                    SizedBox(width: 40),
                  ],
                ),
              ),
            for (final line in _lines)
              _LineRow(
                key: line.key,
                line: line,
                wide: wide,
                products: products,
                onChanged: () => setState(() {}),
                onProduct: (p) => _applyProduct(line, p),
                onRemove: () => _removeLine(line),
              ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _addLine,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add line item'),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildNotes() {
    return _Section(
      title: 'Notes & terms',
      icon: Icons.sticky_note_2_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RichField(
            label: 'Notes to customer',
            controller: _notes,
            placeholder: 'Thank you for your business!',
          ),
          _RichField(
            label: _isInvoice ? 'Terms & payment instructions' : 'Terms',
            controller: _terms,
            placeholder: _isInvoice
                ? 'e.g. Pay by ACH to account ... or mail a check to ...'
                : 'Scope, assumptions and acceptance terms',
          ),
          _RichField(
            label: 'Footer',
            controller: _footer,
            placeholder: 'Shown at the bottom of the PDF',
          ),
          _RichField(
            label: 'Private notes (not shown to the customer)',
            controller: _privateNotes,
            placeholder: 'Internal notes',
          ),
        ],
      ),
    );
  }

  Widget _buildSummary(
    CompanyProfile? company,
    DocumentTotals totals,
    CompanyTaxRate? rate,
    bool exempt,
    double paid,
    double deposit,
  ) {
    final rates = company?.taxes.rates ?? const <CompanyTaxRate>[];
    final rateIds = rates.map((r) => r.id).toSet();
    final keepsLegacyRate =
        _taxRateId.isNotEmpty && !rateIds.contains(_taxRateId);
    final taxLabel = exempt
        ? 'Sales tax (exempt)'
        : rate != null
        ? 'Sales tax — ${rate.displayLabel}'
        : _taxPercentFor(company) > 0
        ? 'Sales tax (${_plainNumber(_taxPercentFor(company))}%)'
        : 'Sales tax';
    final balance = (totals.total - paid).clamp(0, double.infinity).toDouble();

    return _Section(
      title: 'Summary',
      icon: Icons.calculate_outlined,
      child: Column(
        children: [
          _SummaryRow('Subtotal', formatMoney(totals.subtotal)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: LayoutBuilder(
              builder: (context, box) {
                final type = SizedBox(
                  width: 96,
                  child: DropdownButtonFormField<String>(
                    initialValue: _discountType,
                    isDense: true,
                    items: const [
                      DropdownMenuItem(value: 'amount', child: Text('\$')),
                      DropdownMenuItem(value: 'percent', child: Text('%')),
                    ],
                    onChanged: (v) =>
                        setState(() => _discountType = v ?? 'amount'),
                  ),
                );
                final value = _MoneyField(
                  controller: _discountController,
                  onChanged: () => setState(() {}),
                );
                // Narrow: label on its own line, controls share the row.
                if (box.maxWidth < 340) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Discount'),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          type,
                          const SizedBox(width: 8),
                          Expanded(child: value),
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    const Expanded(child: Text('Discount')),
                    type,
                    const SizedBox(width: 8),
                    SizedBox(width: 120, child: value),
                  ],
                );
              },
            ),
          ),
          if (totals.discount > 0)
            _SummaryRow('', '-${formatMoney(totals.discount)}', muted: true),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                const Expanded(child: Text('Shipping & handling')),
                SizedBox(
                  width: 120,
                  child: _MoneyField(
                    controller: _shippingController,
                    onChanged: () => setState(() {}),
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Shipping is taxable',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              Switch(
                value: _shippingTaxable,
                onChanged: (v) => setState(() => _shippingTaxable = v),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FormFieldWrapper(
            label: 'Sales tax rate',
            child: DropdownButtonFormField<String>(
              initialValue: _taxRateId,
              isExpanded: true,
              items: [
                const DropdownMenuItem(value: '', child: Text('No sales tax')),
                for (final r in rates)
                  DropdownMenuItem(value: r.id, child: Text(r.displayLabel)),
                if (keepsLegacyRate)
                  DropdownMenuItem(
                    value: _taxRateId,
                    child: Text(
                      '${_doc?.taxRateName ?? 'Previous rate'} (${_plainNumber(_doc?.taxPercent ?? 0)}%)',
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _taxRateId = v ?? ''),
            ),
          ),
          if (rates.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Add your state and local rates in Settings → Taxes.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            ),
          const SizedBox(height: 10),
          _SummaryRow(
            'Taxable amount',
            formatMoney(totals.taxableSubtotal),
            muted: true,
          ),
          _SummaryRow(taxLabel, formatMoney(totals.tax)),
          Divider(color: AppColors.border),
          _SummaryRow('Total', formatMoney(totals.total), strong: true),
          if (deposit > 0)
            _SummaryRow('Deposit due', formatMoney(deposit), muted: true),
          if (_isInvoice) ...[
            _SummaryRow('Amount paid', formatMoney(paid)),
            _SummaryRow('Balance due', formatMoney(balance), strong: true),
          ],
        ],
      ),
    );
  }

  Widget _buildFooterButtons() {
    final doc = _doc;
    final isDraft = doc == null || doc.status == DocumentStatus.draft;
    Widget spinnerOr(DocumentStatus status, IconData icon) => _saving == status
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(icon);

    final buttons = <Widget>[
      if (doc != null)
        OutlinedButton.icon(
          onPressed: () => showDocumentPdfPreview(context, doc),
          icon: const Icon(Icons.visibility_outlined),
          label: const Text('Preview saved PDF'),
        ),
      if (doc != null && doc.isInvoice && !doc.isVoid && !isDraft)
        OutlinedButton.icon(
          onPressed: () async {
            Navigator.of(context).pop();
            await showRecordPaymentDialog(context, doc);
          },
          icon: const Icon(Icons.payments_outlined),
          label: const Text('Record payment'),
        ),
      OutlinedButton(
        onPressed: _saving != null ? null : () => Navigator.of(context).pop(),
        child: Text(_readOnly ? 'Close' : 'Cancel'),
      ),
      if (!_readOnly && isDraft)
        OutlinedButton.icon(
          onPressed: _saving != null ? null : () => _save(DocumentStatus.draft),
          icon: spinnerOr(DocumentStatus.draft, Icons.save_outlined),
          label: const Text('Save draft'),
        ),
      if (!_readOnly)
        ElevatedButton.icon(
          onPressed: _saving != null
              ? null
              : () => _save(isDraft ? DocumentStatus.sent : doc.status),
          icon: spinnerOr(
            isDraft ? DocumentStatus.sent : doc.status,
            isDraft ? Icons.send_rounded : Icons.save_rounded,
          ),
          label: Text(isDraft ? 'Save & mark sent' : 'Save changes'),
        ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 520) {
          return Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            runSpacing: 10,
            children: buttons,
          );
        }
        // Phones: the main action first and full width, the rest in pairs.
        final primary = buttons.last is ElevatedButton ? buttons.last : null;
        final rest = primary == null
            ? buttons
            : buttons.sublist(0, buttons.length - 1);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (primary != null) SizedBox(height: 48, child: primary),
            for (var i = 0; i < rest.length; i += 2) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: SizedBox(height: 46, child: rest[i])),
                  if (i + 1 < rest.length) ...[
                    const SizedBox(width: 8),
                    Expanded(child: SizedBox(height: 46, child: rest[i + 1])),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.line,
    required this.wide,
    required this.products,
    required this.onChanged,
    required this.onProduct,
    required this.onRemove,
    super.key,
  });

  final _LineDraft line;
  final bool wide;
  final List<Product> products;
  final VoidCallback onChanged;
  final ValueChanged<Product> onProduct;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final item = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ProductAutocomplete(
          line: line,
          products: products,
          onSelected: onProduct,
          onChanged: onChanged,
        ),
        const SizedBox(height: 6),
        TextField(
          controller: line.description,
          minLines: 1,
          maxLines: 3,
          style: const TextStyle(fontSize: 13),
          decoration: const InputDecoration(
            hintText: 'Description (optional)',
            isDense: true,
          ),
        ),
      ],
    );
    final qty = _NumberField(
      controller: line.quantity,
      hint: '1',
      decimals: 4,
      onChanged: onChanged,
    );
    final price = _MoneyField(controller: line.unitPrice, onChanged: onChanged);
    final discount = _NumberField(
      controller: line.discount,
      hint: '0',
      onChanged: onChanged,
    );
    final taxable = Checkbox(
      value: line.taxable,
      onChanged: (v) {
        line.taxable = v ?? false;
        onChanged();
      },
    );
    final amount = Text(
      formatMoney(line.totalsLine.netAmount),
      textAlign: TextAlign.end,
      style: const TextStyle(fontWeight: FontWeight.w600),
    );
    final remove = IconButton(
      tooltip: 'Remove line',
      onPressed: onRemove,
      icon: const Icon(Icons.close_rounded, size: 18),
    );

    if (wide) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 6, child: item),
            const SizedBox(width: 8),
            SizedBox(width: 80, child: qty),
            const SizedBox(width: 8),
            SizedBox(width: 120, child: price),
            const SizedBox(width: 8),
            SizedBox(width: 80, child: discount),
            const SizedBox(width: 8),
            SizedBox(width: 64, child: Center(child: taxable)),
            const SizedBox(width: 8),
            SizedBox(
              width: 110,
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: amount,
              ),
            ),
            SizedBox(width: 40, child: remove),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: item),
              remove,
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: FormFieldWrapper(label: 'Qty', child: qty),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: FormFieldWrapper(label: 'Rate', child: price),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FormFieldWrapper(label: 'Disc. %', child: discount),
              ),
            ],
          ),
          Row(
            children: [
              taxable,
              const Text('Taxable'),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(fit: BoxFit.scaleDown, child: amount),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProductAutocomplete extends StatelessWidget {
  const _ProductAutocomplete({
    required this.line,
    required this.products,
    required this.onSelected,
    required this.onChanged,
  });

  final _LineDraft line;
  final List<Product> products;
  final ValueChanged<Product> onSelected;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<Product>(
      textEditingController: line.concept,
      focusNode: line.conceptFocus,
      displayStringForOption: (p) => p.name,
      optionsBuilder: (value) {
        final query = value.text.trim().toLowerCase();
        final active = products.where((p) => p.active);
        if (query.isEmpty) return active.take(8);
        return active
            .where(
              (p) =>
                  p.name.toLowerCase().contains(query) ||
                  p.sku.toLowerCase().contains(query),
            )
            .take(8);
      },
      onSelected: onSelected,
      fieldViewBuilder: (context, controller, focusNode, onSubmit) {
        return TextField(
          controller: controller,
          focusNode: focusNode,
          onChanged: (_) {
            line.productId = null;
            onChanged();
          },
          decoration: const InputDecoration(
            hintText: 'Product or service',
            isDense: true,
            prefixIcon: Icon(Icons.search_rounded, size: 18),
          ),
        );
      },
      optionsViewBuilder: (context, onSelect, options) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(12),
            color: AppColors.container,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280, maxWidth: 460),
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                shrinkWrap: true,
                children: [
                  for (final p in options)
                    ListTile(
                      dense: true,
                      onTap: () => onSelect(p),
                      leading: Icon(
                        p.type == ProductType.service
                            ? Icons.handyman_outlined
                            : Icons.inventory_2_outlined,
                        size: 18,
                      ),
                      title: Text(p.name),
                      subtitle: Text(
                        [
                          if (p.sku.isNotEmpty) p.sku,
                          p.taxable ? 'Taxable' : 'Non-taxable',
                        ].join(' · '),
                      ),
                      trailing: Text(formatMoney(p.basePrice)),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------- small form widgets

class _Section extends StatelessWidget {
  const _Section({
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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.container,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.color,
    required this.icon,
    required this.text,
    this.dense = false,
  });

  final Color color;
  final IconData icon;
  final String text;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(bottom: dense ? 0 : 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F2F2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddressPreview extends StatelessWidget {
  const _AddressPreview({required this.customer});

  final Customer customer;

  @override
  Widget build(BuildContext context) {
    final lines = [
      ...customer.billingAddress.lines,
      if (customer.email.isNotEmpty) customer.email,
      if (customer.phone.isNotEmpty) customer.phone,
    ];
    return Text(
      lines.join('\n'),
      style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final DateTime value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FormFieldWrapper(
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: const InputDecoration(
            suffixIcon: Icon(Icons.calendar_today_outlined, size: 16),
          ),
          child: Text(formatAppDate(value)),
        ),
      ),
    );
  }
}

class _MoneyField extends StatelessWidget {
  const _MoneyField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: (_) => onChanged(),
      textAlign: TextAlign.end,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: const [
        NumericTextInputFormatter(useGrouping: true, maxDecimalDigits: 2),
      ],
      decoration: const InputDecoration(
        hintText: '0.00',
        prefixText: '\$ ',
        isDense: true,
      ),
    );
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.decimals = 2,
  });

  final TextEditingController controller;
  final String hint;
  final VoidCallback onChanged;
  final int decimals;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: (_) => onChanged(),
      textAlign: TextAlign.end,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [NumericTextInputFormatter(maxDecimalDigits: decimals)],
      decoration: InputDecoration(hintText: hint, isDense: true),
    );
  }
}

class _RichField extends StatelessWidget {
  const _RichField({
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
      padding: const EdgeInsets.only(bottom: 12),
      child: FormFieldWrapper(
        label: label,
        child: AppRichTextEditor(
          controller: controller,
          placeholder: placeholder,
          editorHeight: 110,
        ),
      ),
    );
  }
}

class _ColumnLabel extends StatelessWidget {
  const _ColumnLabel(this.text, {this.end = false});

  final String text;
  final bool end;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: end ? TextAlign.end : TextAlign.start,
      style: TextStyle(
        color: AppColors.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow(
    this.label,
    this.value, {
    this.strong = false,
    this.muted = false,
  });

  final String label;
  final String value;
  final bool strong;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
      fontSize: strong ? 16 : 14,
      color: muted ? AppColors.textMuted : AppColors.textPrimary,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- payments

/// Records a payment against an invoice and lists the existing ones.
Future<void> showRecordPaymentDialog(
  BuildContext context,
  SalesDocument invoice, {
  bool historyOnly = false,
}) {
  return showAppDialog<void>(
    context: context,
    builder: (_) =>
        _RecordPaymentDialog(invoice: invoice, historyOnly: historyOnly),
  );
}

class _RecordPaymentDialog extends ConsumerStatefulWidget {
  const _RecordPaymentDialog({
    required this.invoice,
    required this.historyOnly,
  });

  final SalesDocument invoice;
  final bool historyOnly;

  @override
  ConsumerState<_RecordPaymentDialog> createState() =>
      _RecordPaymentDialogState();
}

class _RecordPaymentDialogState extends ConsumerState<_RecordPaymentDialog> {
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _notes = TextEditingController();
  DateTime _date = _today();
  PaymentMethod _method = PaymentMethod.ach;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _amount.text = widget.invoice.balanceTotal.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _refresh() {
    invalidateDocuments(ref);
    ref.invalidate(incomesControllerProvider);
  }

  Future<void> _submit() async {
    final amount = parseNumericText(_amount.text) ?? 0;
    if (amount <= 0) {
      ToastHelper.showWarning(context, 'Enter an amount greater than \$0.00.');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(documentsRepositoryProvider)
          .recordPayment(
            documentId: widget.invoice.id,
            amount: amount,
            date: _date,
            method: _method,
            reference: _reference.text.trim(),
            notes: _notes.text.trim(),
          );
      _refresh();
      if (!mounted) return;
      Navigator.of(context).pop();
      ToastHelper.showSuccess(
        context,
        '${formatMoney(amount)} recorded on ${widget.invoice.number}.',
      );
    } catch (error) {
      if (mounted) {
        ToastHelper.showError(
          context,
          buildActionErrorMessage(error, 'Could not record the payment.'),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deletePayment(Income payment) async {
    try {
      await ref.read(incomesRepositoryProvider).delete(payment.id);
      _refresh();
      if (mounted) ToastHelper.showSuccess(context, 'Payment removed.');
    } catch (error) {
      if (mounted) {
        ToastHelper.showError(
          context,
          buildActionErrorMessage(error, 'Could not remove the payment.'),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final invoice = widget.invoice;
    final payments =
        (ref.watch(incomesControllerProvider).value ?? const <Income>[])
            .where((i) => i.documentId == invoice.id)
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final paid = payments.fold<double>(0, (s, p) => s + p.amount);
    final balance = (invoice.total - paid).clamp(0, double.infinity).toDouble();
    final canRecord = !widget.historyOnly && !invoice.isVoid && balance > 0.005;

    return AlertDialog(
      title: Text(
        canRecord
            ? 'Record payment · ${invoice.number}'
            : 'Payments · ${invoice.number}',
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SummaryRow('Invoice total', formatMoney(invoice.total)),
              _SummaryRow('Paid so far', formatMoney(paid)),
              _SummaryRow('Balance due', formatMoney(balance), strong: true),
              if (canRecord) ...[
                const SizedBox(height: 14),
                FormFieldWrapper(
                  label: 'Amount',
                  child: _MoneyField(controller: _amount, onChanged: () {}),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _DateField(
                        label: 'Payment date',
                        value: _date,
                        onTap: () async {
                          final picked = await showAppDatePicker(
                            context: context,
                            initialDate: _date,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) setState(() => _date = picked);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FormFieldWrapper(
                        label: 'Method',
                        child: DropdownButtonFormField<PaymentMethod>(
                          initialValue: _method,
                          isExpanded: true,
                          items: [
                            for (final m in PaymentMethod.values)
                              DropdownMenuItem(value: m, child: Text(m.label)),
                          ],
                          onChanged: (m) =>
                              setState(() => _method = m ?? PaymentMethod.ach),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                FormFieldWrapper(
                  label: _method.referenceLabel,
                  child: TextField(controller: _reference),
                ),
                const SizedBox(height: 10),
                FormFieldWrapper(
                  label: 'Notes',
                  child: TextField(controller: _notes, maxLines: 2),
                ),
              ],
              if (payments.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Payment history',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                for (final p in payments)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: const Icon(Icons.check_circle_outline_rounded),
                    title: Text(
                      '${formatMoney(p.amount)} · ${p.paymentMethod.label}',
                    ),
                    subtitle: Text(
                      [
                        formatAppDate(p.date),
                        if (p.reference.isNotEmpty) p.reference,
                      ].join(' · '),
                    ),
                    trailing: invoice.isVoid
                        ? null
                        : IconButton(
                            tooltip: 'Remove payment',
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () => _deletePayment(p),
                          ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(canRecord ? 'Cancel' : 'Close'),
        ),
        if (canRecord)
          ElevatedButton(
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Record payment'),
          ),
      ],
    );
  }
}

/// Voids an issued invoice: it stays on record with a reason.
Future<void> showVoidInvoiceDialog(
  BuildContext context,
  SalesDocument invoice,
) {
  return showAppDialog<void>(
    context: context,
    builder: (_) => _VoidDialog(invoice: invoice),
  );
}

class _VoidDialog extends ConsumerStatefulWidget {
  const _VoidDialog({required this.invoice});

  final SalesDocument invoice;

  @override
  ConsumerState<_VoidDialog> createState() => _VoidDialogState();
}

class _VoidDialogState extends ConsumerState<_VoidDialog> {
  final _reason = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_reason.text.trim().isEmpty) {
      ToastHelper.showWarning(
        context,
        'Add a short reason for the audit trail.',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(documentsRepositoryProvider)
          .voidDocument(widget.invoice.id, reason: _reason.text.trim());
      invalidateDocuments(ref);
      if (!mounted) return;
      Navigator.of(context).pop();
      ToastHelper.showSuccess(context, '${widget.invoice.number} voided.');
    } catch (error) {
      if (mounted) {
        ToastHelper.showError(
          context,
          buildActionErrorMessage(error, 'Could not void the invoice.'),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Void ${widget.invoice.number}?'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'A void invoice keeps its number and stays in your records, '
              'but no longer counts toward sales, sales tax or receivables. '
              'This cannot be undone.',
            ),
            const SizedBox(height: 12),
            FormFieldWrapper(
              label: 'Reason',
              child: TextField(
                controller: _reason,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'e.g. Billed in error, customer cancelled order',
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.error),
          onPressed: _saving ? null : _submit,
          child: const Text('Void invoice'),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------- PDF preview

Future<void> showDocumentPdfPreview(
  BuildContext context,
  SalesDocument document,
) {
  return showAppDialog<void>(
    context: context,
    builder: (dialogContext) {
      final media = MediaQuery.of(dialogContext).size;
      return Dialog(
        insetPadding: EdgeInsets.all(media.width < 600 ? 12 : 24),
        child: SizedBox(
          width: (media.width - 32).clamp(320.0, 1100.0).toDouble(),
          height: (media.height - 32).clamp(420.0, 820.0).toDouble(),
          child: _DocumentPdfPreviewDialog(document: document),
        ),
      );
    },
  );
}

class _DocumentPdfPreviewDialog extends StatefulWidget {
  const _DocumentPdfPreviewDialog({required this.document});

  final SalesDocument document;

  @override
  State<_DocumentPdfPreviewDialog> createState() =>
      _DocumentPdfPreviewDialogState();
}

class _DocumentPdfPreviewDialogState extends State<_DocumentPdfPreviewDialog> {
  static const _timeout = Duration(seconds: 25);
  late Future<Uint8List> _pdfFuture;
  Uint8List? _lastBytes;
  String? _actionKey;

  SalesDocument get _doc => widget.document;

  Future<Uint8List> _withTimeout(Future<Uint8List> future) => future.timeout(
    _timeout,
    onTimeout: () =>
        throw TimeoutException('Generating the PDF took too long. Try again.'),
  );

  @override
  void initState() {
    super.initState();
    _pdfFuture = _withTimeout(EstimatePdfService.prewarmPreview(_doc));
    unawaited(EstimatePdfService.prewarmFull(_doc));
  }

  void _regenerate() {
    setState(() {
      _pdfFuture = _withTimeout(
        EstimatePdfService.generate(_doc, useCache: false, fastPreview: true),
      );
    });
  }

  Future<void> _run(String key, Future<void> Function(Uint8List) action) async {
    if (_actionKey != null) return;
    setState(() => _actionKey = key);
    try {
      final bytes = await _withTimeout(EstimatePdfService.prewarmFull(_doc));
      await action(bytes);
    } catch (error) {
      if (mounted) {
        ToastHelper.showError(
          context,
          buildActionErrorMessage(error, 'Could not generate the PDF.'),
        );
      }
    } finally {
      if (mounted) setState(() => _actionKey = null);
    }
  }

  Widget _icon(String key, IconData icon) => _actionKey == key
      ? const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
      : Icon(icon, size: 16);

  @override
  Widget build(BuildContext context) {
    final busy = _actionKey != null;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_doc.kind.label} preview',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_doc.number} · quick view, page 1',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => _run(
                              'print',
                              (bytes) => Printing.layoutPdf(
                                onLayout: (_) async => bytes,
                                name: '${_doc.number}.pdf',
                              ),
                            ),
                      icon: _icon('print', Icons.print_rounded),
                      label: const Text('Print'),
                    ),
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => _run(
                              'download',
                              (bytes) => Printing.sharePdf(
                                bytes: bytes,
                                filename: '${_doc.number}.pdf',
                              ),
                            ),
                      icon: _icon('download', Icons.download_rounded),
                      label: const Text('Download PDF'),
                    ),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: busy ? null : _regenerate,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: busy
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Container(height: 1, color: AppColors.border),
          Expanded(
            child: FutureBuilder<Uint8List>(
              future: _pdfFuture,
              builder: (context, snapshot) {
                if (snapshot.hasData) _lastBytes = snapshot.data;
                final bytes = snapshot.data ?? _lastBytes;
                if (snapshot.hasError && bytes == null) {
                  return ErrorStateWidget(
                    message: buildActionErrorMessage(
                      snapshot.error!,
                      'Could not generate the preview.',
                    ),
                    onRetry: _regenerate,
                  );
                }
                if (bytes == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                final dpi = MediaQuery.of(context).devicePixelRatio >= 2
                    ? 112.0
                    : 96.0;
                return PdfPreview.builder(
                  build: (_) async => bytes,
                  pages: const [0],
                  dpi: dpi,
                  canChangePageFormat: false,
                  canChangeOrientation: false,
                  allowSharing: false,
                  allowPrinting: false,
                  useActions: false,
                  maxPageWidth: 900,
                  padding: EdgeInsets.zero,
                  pdfFileName: '${_doc.number}.pdf',
                  pagesBuilder: (context, pages) => ListView(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
                    children: [
                      for (final page in pages)
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 880),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              decoration: BoxDecoration(
                                color: AppColors.white,
                                borderRadius: BorderRadius.circular(8),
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
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Free plan: how many documents are left this month, with an upgrade link.
class _FreeUsageNote extends ConsumerWidget {
  const _FreeUsageNote();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sub = ref.watch(subscriptionProvider).value;
    if (sub == null || sub.isPro) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: AppStaggered(
        offset: const Offset(0, 8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
          decoration: BoxDecoration(
            color: const Color(0xFFF2F2F2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Expanded(child: DocumentUsageMeter(subscription: sub)),
              const SizedBox(width: 14),
              TextButton(
                onPressed: () => showUpgradeDialog(
                  context,
                  feature: ProFeature.unlimitedDocuments,
                ),
                style: TextButton.styleFrom(foregroundColor: AppColors.primary),
                child: const Text('Go unlimited →'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
