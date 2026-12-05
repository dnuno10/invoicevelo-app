import 'dart:math' as math;

import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/billing/application/subscription_controller.dart';
import 'package:invoicevelo/features/billing/presentation/upgrade_widgets.dart';
import 'package:invoicevelo/features/customers/application/customers_controller.dart';
import 'package:invoicevelo/features/estimates/application/estimates_controller.dart';
import 'package:invoicevelo/features/reminders/application/reminders_controller.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:invoicevelo/shared/widgets/finance_icon_picker.dart';
import 'package:invoicevelo/shared/widgets/recurrence_fields.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class RemindersPage extends ConsumerStatefulWidget {
  const RemindersPage({super.key});

  @override
  ConsumerState<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends ConsumerState<RemindersPage> {
  bool _handledCreateRoute = false;
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _selectedDay = DateUtils.dateOnly(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final remindersAsync = ref.watch(remindersControllerProvider);
    final estimatesCatalog =
        ref.watch(estimatesControllerProvider).value ?? const <SalesDocument>[];
    final estimatesById = {
      for (final estimate in estimatesCatalog) estimate.id: estimate.folio,
    };
    final shouldCreate =
        GoRouterState.of(context).uri.queryParameters['create'] == '1';

    if (!shouldCreate) {
      _handledCreateRoute = false;
    } else if (!_handledCreateRoute) {
      _handledCreateRoute = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openReminderForm(context, initialDate: _selectedDay);
        if (mounted) {
          context.go(RoutePaths.reminders);
        }
      });
    }

    return ListView(
      children: [
        PageHeader(
          title: 'Reminders',
          subtitle: '',
          actions: [
            ElevatedButton.icon(
              onPressed: () =>
                  _openReminderForm(context, initialDate: _selectedDay),
              icon: const Icon(Icons.add_alert_rounded),
              label: Text(trText('New reminder')),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const ProGate(
          feature: ProFeature.autoReminders,
          compact: true,
          child: _AutomaticOverdueReminders(),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Reminders calendar',
          titleIcon: FontAwesomeIcons.calendarDays.data,
          child: remindersAsync.when(
            loading: LoadingSkeleton.new,
            error: (_, __) => ErrorStateWidget(
              message: 'Could not load reminders.',
              onRetry: () => ref.invalidate(remindersControllerProvider),
            ),
            data: (reminders) => _ReminderCalendarSection(
              reminders: reminders,
              estimatesById: estimatesById,
              selectedMonth: _selectedMonth,
              selectedDay: _selectedDay,
              onMonthChanged: (value) => setState(() {
                _selectedMonth = DateTime(value.year, value.month);
              }),
              onDaySelected: (value) =>
                  setState(() => _selectedDay = DateUtils.dateOnly(value)),
              onAddPressed: () =>
                  _openReminderForm(context, initialDate: _selectedDay),
              onEditPressed: (item) => _openReminderForm(
                context,
                item: item,
                initialDate: _selectedDay,
              ),
              onDeletePressed: _deleteReminder,
            ),
          ),
        ),
      ],
    );
  }

  void _openReminderForm(
    BuildContext context, {
    Reminder? item,
    DateTime? initialDate,
  }) {
    showAppDialog<void>(
      context: context,
      builder: (_) => ModalBase(
        title: item == null ? 'New reminder' : 'Edit reminder',
        child: _ReminderForm(item: item, initialDate: initialDate),
      ),
    );
  }

  Future<void> _deleteReminder(Reminder item) async {
    final confirmed = await showDeleteConfirmation(
      context,
      entityLabel: 'reminder',
      onConfirmAsync: () async {
        try {
          await ref.read(remindersRepositoryProvider).delete(item.id);
          if (!mounted) return;
          ref.invalidate(remindersControllerProvider);
          ToastHelper.showSuccess(context, 'Reminder deleted.');
        } catch (error) {
          if (!mounted) rethrow;
          ToastHelper.showError(
            context,
            buildActionErrorMessage(error, 'Could not delete the reminder.'),
          );
          rethrow;
        }
      },
    );
    if (!confirmed) return;
  }
}

class _ReminderCalendarSection extends StatelessWidget {
  const _ReminderCalendarSection({
    required this.reminders,
    required this.estimatesById,
    required this.selectedMonth,
    required this.selectedDay,
    required this.onMonthChanged,
    required this.onDaySelected,
    required this.onAddPressed,
    required this.onEditPressed,
    required this.onDeletePressed,
  });

  final List<Reminder> reminders;
  final Map<String, String> estimatesById;
  final DateTime selectedMonth;
  final DateTime selectedDay;
  final ValueChanged<DateTime> onMonthChanged;
  final ValueChanged<DateTime> onDaySelected;
  final VoidCallback onAddPressed;
  final ValueChanged<Reminder> onEditPressed;
  final ValueChanged<Reminder> onDeletePressed;

  @override
  Widget build(BuildContext context) {
    final monthStart = DateTime(selectedMonth.year, selectedMonth.month);
    final daysInMonth = DateTime(
      selectedMonth.year,
      selectedMonth.month + 1,
      0,
    ).day;
    final offset = monthStart.weekday - 1;
    final totalCells = (((offset + daysInMonth) / 7).ceil()) * 7;
    final counts = _reminderCountsForMonth(reminders, monthStart);
    final remindersOfSelectedDay = _remindersForDate(reminders, selectedDay);
    // Monday-first initials in the app's language (Jan 1 2024 was a Monday).
    final weekdayLabels = [
      for (var i = 0; i < 7; i++)
        DateFormat(
          'EEEEE',
          currentIntlLocale(),
        ).format(DateTime(2024, 1, 1 + i)),
    ];
    // Phones: tighter cells, centered day and a dot for reminders.
    final compact = MediaQuery.sizeOf(context).width < 600;
    final selectedLabel = DateFormat(
      'EEEE d MMMM yyyy',
      currentIntlLocale(),
    ).format(selectedDay);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => onMonthChanged(
                DateTime(selectedMonth.year, selectedMonth.month - 1),
              ),
              icon: const Icon(Icons.chevron_left_rounded),
              splashRadius: 20,
            ),
            Expanded(
              child: Text(
                DateFormat('MMMM yyyy', currentIntlLocale()).format(monthStart),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              onPressed: () => onMonthChanged(
                DateTime(selectedMonth.year, selectedMonth.month + 1),
              ),
              icon: const Icon(Icons.chevron_right_rounded),
              splashRadius: 20,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: weekdayLabels
              .map(
                (label) => Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              )
              .toList(growable: false),
        ),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            childAspectRatio: compact ? 1 : 1.08,
            crossAxisSpacing: compact ? 4 : 8,
            mainAxisSpacing: compact ? 4 : 8,
          ),
          itemCount: totalCells,
          itemBuilder: (context, index) {
            final dayNumber = index - offset + 1;
            final inMonth = dayNumber > 0 && dayNumber <= daysInMonth;
            final cellDate = inMonth
                ? DateTime(selectedMonth.year, selectedMonth.month, dayNumber)
                : null;
            final normalizedDate = cellDate == null
                ? null
                : _dateOnly(cellDate);
            final reminderCount = normalizedDate == null
                ? 0
                : (counts[_reminderDateKey(normalizedDate)] ?? 0);
            final isSelected =
                normalizedDate != null &&
                DateUtils.isSameDay(normalizedDate, selectedDay);
            final isToday =
                normalizedDate != null &&
                DateUtils.isSameDay(normalizedDate, DateTime.now());

            return InkWell(
              hoverDuration: const Duration(milliseconds: 240),
              borderRadius: BorderRadius.circular(16),
              onTap: normalizedDate == null
                  ? null
                  : () => onDaySelected(normalizedDate),
              child: Container(
                padding: EdgeInsets.all(compact ? 0 : 8),
                decoration: BoxDecoration(
                  color: !inMonth
                      ? AppColors.background
                      : isSelected
                      ? AppColors.tileBlue
                      : AppColors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isSelected
                        ? AppColors.tileBlue
                        : isToday
                        ? AppColors.ink
                        : AppColors.border,
                    width: isToday && !isSelected ? 1.5 : 1,
                  ),
                ),
                child: Stack(
                  alignment: compact
                      ? Alignment.center
                      : AlignmentDirectional.topStart,
                  children: [
                    Text(
                      inMonth ? '$dayNumber' : '',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: !inMonth
                            ? AppColors.textMuted
                            : isSelected
                            ? Colors.white
                            : AppColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (reminderCount > 0 && compact)
                      Align(
                        alignment: const Alignment(0, 0.72),
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? Colors.white
                                : AppColors.tileOrange,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    else if (reminderCount > 0)
                      Align(
                        alignment: Alignment.bottomRight,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? Colors.white
                                : AppColors.tileOrange,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '$reminderCount',
                            style: TextStyle(
                              color: isSelected
                                  ? AppColors.tileBlue
                                  : Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trText('Today\'s reminders'),
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _capitalizeFirst(selectedLabel),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: onAddPressed,
              icon: const Icon(Icons.add_task_rounded, size: 16),
              label: Text(trText('Add')),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (remindersOfSelectedDay.isEmpty)
          EmptyFieldState(
            hintText: 'No reminders for this day.',
            message: 'Pick another day or create a reminder for this date.',
            buttonLabel: 'New reminder',
            onPressed: onAddPressed,
          )
        else
          Column(
            children: remindersOfSelectedDay
                .map(
                  (item) => Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                      boxShadow: AppColors.softShadow,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FinanceIconAvatar(iconKey: item.iconKey, size: 34),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (item.description.trim().isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  item.description,
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 10,
                                runSpacing: 6,
                                children: [
                                  _ReminderMetaItem(
                                    icon: Icons.repeat_rounded,
                                    label: item.recurring
                                        ? _recurrenceDescription(
                                            item.recurrence,
                                            item.daysWeek,
                                          )
                                        : trText('This day only'),
                                    accent: AppColors.accent,
                                  ),
                                  if (item.customerName.trim().isNotEmpty)
                                    _ReminderMetaItem(
                                      icon: Icons.person_outline_rounded,
                                      label: item.customerName,
                                      accent: AppColors.primary,
                                    ),
                                  if ((estimatesById[item.estimateId] ?? '')
                                      .trim()
                                      .isNotEmpty)
                                    _ReminderMetaItem(
                                      icon: Icons.receipt_long_outlined,
                                      label: estimatesById[item.estimateId]!,
                                      accent: AppColors.success,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        RowActionMenu(
                          onSelected: (action) {
                            if (action == 'edit') {
                              onEditPressed(item);
                              return;
                            }
                            if (action == 'delete') {
                              onDeletePressed(item);
                            }
                          },
                          actions: [
                            PopupMenuItem(
                              value: 'edit',
                              child: Text(trText('Edit')),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(trText('Delete')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )
                .toList(growable: false),
          ),
      ],
    );
  }
}

class _ReminderForm extends ConsumerStatefulWidget {
  const _ReminderForm({this.item, this.initialDate});

  final Reminder? item;
  final DateTime? initialDate;

  @override
  ConsumerState<_ReminderForm> createState() => _ReminderFormState();
}

class _ReminderFormState extends ConsumerState<_ReminderForm> {
  late final ScrollController _scrollController;
  late final TextEditingController _dateController;
  late final TextEditingController _recurrenceStartDateController;
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final FocusNode _nameFocusNode;
  late final FocusNode _dateFocusNode;
  late final FocusNode _descriptionFocusNode;
  late final FocusNode _customerFocusNode;
  late final FocusNode _estimateFocusNode;
  String _iconKey = 'calendar_month';
  String _selectedClientId = '';
  String _selectedEstimateId = '';
  bool _recurring = false;
  RecurrenceFrequency _recurrence = RecurrenceFrequency.none;
  final Set<int> _daysWeek = <int>{};
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _nameFocusNode = FocusNode();
    _dateFocusNode = FocusNode();
    _descriptionFocusNode = FocusNode();
    _customerFocusNode = FocusNode();
    _estimateFocusNode = FocusNode();
    final item = widget.item;
    final fallbackDate = widget.initialDate ?? DateTime.now();
    _dateController = seededTextController(
      DateFormat('yyyy-MM-dd').format(item?.date ?? fallbackDate),
    );
    _recurrenceStartDateController = seededTextController(
      DateFormat(
        'yyyy-MM-dd',
      ).format(item?.recurrenceStartDate ?? item?.date ?? fallbackDate),
    );
    _nameController = seededTextController(item?.name ?? '');
    _descriptionController = seededTextController(item?.description ?? '');
    _iconKey = item?.iconKey ?? 'calendar_month';
    _selectedClientId = item?.customerId ?? '';
    _selectedEstimateId = item?.estimateId ?? '';
    _recurring = item?.recurring ?? false;
    _recurrence = item?.recurrence ?? RecurrenceFrequency.none;
    _daysWeek.addAll(item?.daysWeek ?? const <int>[]);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _dateController.dispose();
    _recurrenceStartDateController.dispose();
    _nameController.dispose();
    _descriptionController.dispose();
    _nameFocusNode.dispose();
    _dateFocusNode.dispose();
    _descriptionFocusNode.dispose();
    _customerFocusNode.dispose();
    _estimateFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final customers =
        ref.watch(customersControllerProvider).value ?? const <Customer>[];
    final estimates =
        ref.watch(estimatesControllerProvider).value ?? const <SalesDocument>[];
    final clientOptions = [
      (value: '', label: 'No customer'),
      ...customers.map(
        (item) => (
          value: item.id,
          label: item.name.trim().isEmpty ? item.company : item.name,
        ),
      ),
    ];
    final filteredEstimates = _selectedClientId.trim().isEmpty
        ? estimates
        : estimates
              .where((item) => item.customerId == _selectedClientId)
              .toList(growable: false);
    final estimateOptions = [
      (value: '', label: 'No invoice'),
      ...filteredEstimates.map((item) => (value: item.id, label: item.folio)),
    ];

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Scrollbar(
              controller: _scrollController,
              child: SingleChildScrollView(
                controller: _scrollController,
                child: Column(
                  children: [
                    SectionCard(
                      title: 'Reminder details',
                      titleIcon: FontAwesomeIcons.bell.data,
                      headerBackgroundColor: AppColors.background,
                      child: Column(
                        children: [
                          FormFieldWrapper(
                            label: 'Reminder icon',
                            child: Focus(
                              canRequestFocus: false,
                              skipTraversal: true,
                              child: FinanceIconPicker(
                                selectedKey: _iconKey,
                                onChanged: (value) =>
                                    setState(() => _iconKey = value),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _ResponsiveReminderFormRow(
                            left: FocusTraversalOrder(
                              order: NumericFocusOrder(1),
                              child: FormFieldWrapper(
                                label: 'Name',
                                child: TextField(
                                  focusNode: _nameFocusNode,
                                  controller: _nameController,
                                  textInputAction: TextInputAction.next,
                                  decoration: InputDecoration(
                                    hintText: trText('e.g. Call the customer'),
                                  ),
                                ),
                              ),
                            ),
                            right: FocusTraversalOrder(
                              order: NumericFocusOrder(2),
                              child: FormFieldWrapper(
                                label: 'Date',
                                child: TextField(
                                  focusNode: _dateFocusNode,
                                  controller: _dateController,
                                  readOnly: true,
                                  onTap: _pickReminderDate,
                                  decoration: InputDecoration(
                                    hintText: trText('YYYY-MM-DD'),
                                    suffixIcon: const Icon(
                                      Icons.calendar_month_rounded,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          FocusTraversalOrder(
                            order: NumericFocusOrder(3),
                            child: FormFieldWrapper(
                              label: 'Description',
                              child: TextField(
                                focusNode: _descriptionFocusNode,
                                controller: _descriptionController,
                                textInputAction: TextInputAction.next,
                                maxLines: 4,
                                decoration: InputDecoration(
                                  hintText: trText('Reminder or task details'),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _ResponsiveReminderFormRow(
                            left: FocusTraversalOrder(
                              order: NumericFocusOrder(4),
                              child: FormFieldWrapper(
                                label: 'Related customer',
                                child: DropdownButtonFormField<String>(
                                  focusNode: _customerFocusNode,
                                  initialValue:
                                      clientOptions.any(
                                        (item) =>
                                            item.value == _selectedClientId,
                                      )
                                      ? _selectedClientId
                                      : '',
                                  isExpanded: true,
                                  menuMaxHeight: 320,
                                  borderRadius: appMenuBorderRadius,
                                  dropdownColor: AppColors.muted,
                                  elevation: 0,
                                  icon: appDropdownIcon,
                                  style: appDropdownTextStyle,
                                  decoration: appDropdownDecoration(),
                                  items: clientOptions
                                      .map(
                                        (item) => DropdownMenuItem<String>(
                                          value: item.value,
                                          child: Text(
                                            trText(item.label),
                                            overflow: TextOverflow.ellipsis,
                                            style: appDropdownTextStyle,
                                          ),
                                        ),
                                      )
                                      .toList(growable: false),
                                  onChanged: (value) {
                                    setState(() {
                                      _selectedClientId = value ?? '';
                                      if (_selectedClientId.trim().isNotEmpty &&
                                          _selectedEstimateId
                                              .trim()
                                              .isNotEmpty) {
                                        final linkedEstimate = estimates.where(
                                          (item) =>
                                              item.id == _selectedEstimateId,
                                        );
                                        if (linkedEstimate.isNotEmpty &&
                                            linkedEstimate.first.customerId !=
                                                _selectedClientId) {
                                          _selectedEstimateId = '';
                                        }
                                      }
                                    });
                                  },
                                ),
                              ),
                            ),
                            right: FocusTraversalOrder(
                              order: NumericFocusOrder(5),
                              child: FormFieldWrapper(
                                label: 'Related estimate',
                                child: DropdownButtonFormField<String>(
                                  focusNode: _estimateFocusNode,
                                  initialValue:
                                      estimateOptions.any(
                                        (item) =>
                                            item.value == _selectedEstimateId,
                                      )
                                      ? _selectedEstimateId
                                      : '',
                                  isExpanded: true,
                                  menuMaxHeight: 320,
                                  borderRadius: appMenuBorderRadius,
                                  dropdownColor: AppColors.muted,
                                  elevation: 0,
                                  icon: appDropdownIcon,
                                  style: appDropdownTextStyle,
                                  decoration: appDropdownDecoration(),
                                  items: estimateOptions
                                      .map(
                                        (item) => DropdownMenuItem<String>(
                                          value: item.value,
                                          child: Text(
                                            trText(item.label),
                                            overflow: TextOverflow.ellipsis,
                                            style: appDropdownTextStyle,
                                          ),
                                        ),
                                      )
                                      .toList(growable: false),
                                  onChanged: (value) {
                                    if (value == null) return;
                                    setState(() {
                                      _selectedEstimateId = value;
                                      if (value.trim().isNotEmpty) {
                                        final linkedEstimate = estimates.where(
                                          (item) => item.id == value,
                                        );
                                        if (linkedEstimate.isNotEmpty &&
                                            linkedEstimate.first.customerId
                                                .trim()
                                                .isNotEmpty) {
                                          _selectedClientId =
                                              linkedEstimate.first.customerId;
                                        }
                                      }
                                    });
                                  },
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    RecurrenceConfigurationCard(
                      title: 'Reminder recurrence',
                      titleIcon: FontAwesomeIcons.arrowsRotate.data,
                      isRecurring: _recurring,
                      frequency: _recurrence,
                      selectedWeekdays: _daysWeek,
                      startDateController: _recurrenceStartDateController,
                      startDateLabel: 'Start date',
                      startDateHelperText:
                          'Reminder occurrences are calculated from this date.',
                      onStartDateTap: _pickRecurrenceStartDate,
                      onRecurringChanged: (value) {
                        setState(() {
                          _recurring = value;
                          if (!value) {
                            _recurrence = RecurrenceFrequency.none;
                            _daysWeek.clear();
                          }
                        });
                      },
                      onFrequencyChanged: (value) {
                        if (value == null) return;
                        setState(() {
                          _recurrence = value;
                          if (!value.supportsWeekdaySelection) {
                            _daysWeek.clear();
                          }
                        });
                      },
                      onToggleWeekday: (value) {
                        setState(() {
                          if (_daysWeek.contains(value)) {
                            _daysWeek.remove(value);
                          } else {
                            _daysWeek.add(value);
                          }
                        });
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: 10,
              children: [
                OutlinedButton(
                  onPressed: _isSaving
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: Text(trText('Cancel')),
                ),
                ElevatedButton.icon(
                  onPressed: _isSaving ? null : _save,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          widget.item == null
                              ? Icons.add_alert_rounded
                              : Icons.save_rounded,
                        ),
                  label: Text(
                    widget.item == null ? 'Create reminder' : 'Save reminder',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ToastHelper.showWarning(context, 'Enter the reminder name.');
      return;
    }

    final customers =
        ref.read(customersControllerProvider).value ?? const <Customer>[];
    final now = DateTime.now();
    final date = DateTime.tryParse(_dateController.text.trim()) ?? now;
    final startDate =
        DateTime.tryParse(_recurrenceStartDateController.text.trim()) ?? date;
    final customer = customers.where((item) => item.id == _selectedClientId);
    final item = Reminder(
      id: widget.item?.id ?? '',
      name: name,
      description: _descriptionController.text.trim(),
      date: date,
      recurrenceStartDate: _recurring ? startDate : null,
      endDate: widget.item?.endDate,
      active: true,
      recurring: _recurring,
      recurrence: _recurring ? _recurrence : RecurrenceFrequency.none,
      daysWeek: _recurring
          ? (() {
              final days = _daysWeek.toList();
              days.sort();
              return days;
            })()
          : const [],
      iconKey: _iconKey,
      customerId: _selectedClientId.trim(),
      customerName: customer.isEmpty
          ? widget.item?.customerName ?? ''
          : customer.first.name.trim().isEmpty
          ? customer.first.company
          : customer.first.name,
      documentId: _selectedEstimateId.trim(),
      createdAt: widget.item?.createdAt ?? now,
      updatedAt: now,
    );

    setState(() => _isSaving = true);
    try {
      await ref.read(remindersRepositoryProvider).upsert(item);
      ref.invalidate(remindersControllerProvider);
      if (!mounted) return;
      ToastHelper.showSuccess(
        context,
        widget.item == null ? 'Reminder created.' : 'Reminder updated.',
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ToastHelper.showError(
        context,
        buildActionErrorMessage(error, 'Could not save the reminder.'),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _pickReminderDate() async {
    final initialDate =
        DateTime.tryParse(_dateController.text.trim()) ?? DateTime.now();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      currentDate: initialDate,
      locale: currentAppLocale(),
      helpText: trText('Select a date'),
      cancelText: trText('Cancel'),
      confirmText: trText('OK'),
    );
    if (picked == null || !mounted) return;
    assignControllerText(
      _dateController,
      DateFormat('yyyy-MM-dd').format(picked),
    );
  }

  Future<void> _pickRecurrenceStartDate() async {
    final initialDate =
        DateTime.tryParse(_recurrenceStartDateController.text.trim()) ??
        DateTime.tryParse(_dateController.text.trim()) ??
        DateTime.now();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      currentDate: initialDate,
      locale: currentAppLocale(),
      helpText: trText('Select a date'),
      cancelText: trText('Cancel'),
      confirmText: trText('OK'),
    );
    if (picked == null || !mounted) return;
    assignControllerText(
      _recurrenceStartDateController,
      DateFormat('yyyy-MM-dd').format(picked),
    );
  }
}

class _ResponsiveReminderFormRow extends StatelessWidget {
  const _ResponsiveReminderFormRow({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 720) {
          return Column(children: [left, const SizedBox(height: 12), right]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 12),
            Expanded(child: right),
          ],
        );
      },
    );
  }
}

class _ReminderMetaItem extends StatelessWidget {
  const _ReminderMetaItem({
    required this.icon,
    required this.label,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.zero,
      decoration: BoxDecoration(color: Colors.transparent),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: accent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: accent,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _recurrenceDescription(
  RecurrenceFrequency frequency,
  List<int> daysWeek,
) {
  if (frequency.supportsWeekdaySelection) {
    return '${frequency.label} • ${weekdaySummary(daysWeek)}';
  }
  return frequency.label;
}

Map<String, int> _reminderCountsForMonth(List<Reminder> items, DateTime month) {
  final monthStart = DateTime(month.year, month.month);
  final monthEnd = DateTime(month.year, month.month + 1, 0);
  final counts = <String, int>{};
  for (
    var day = monthStart;
    !day.isAfter(monthEnd);
    day = day.add(const Duration(days: 1))
  ) {
    final normalized = _dateOnly(day);
    final total = items
        .where((item) => _reminderOccursOnDate(item, day))
        .length;
    if (total > 0) {
      counts[_reminderDateKey(normalized)] = total;
    }
  }
  return counts;
}

List<Reminder> _remindersForDate(List<Reminder> items, DateTime date) {
  final normalized = _dateOnly(date);
  final rows = items
      .where((item) => _reminderOccursOnDate(item, normalized))
      .toList(growable: false);
  rows.sort((a, b) {
    if (a.recurring != b.recurring) {
      return a.recurring ? 1 : -1;
    }
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return rows;
}

bool _reminderOccursOnDate(Reminder item, DateTime date) {
  if (!item.active) return false;
  final target = _dateOnly(date);
  final baseDate = _dateOnly(item.date);
  if (!item.recurring || item.recurrence == RecurrenceFrequency.none) {
    return DateUtils.isSameDay(baseDate, target);
  }

  final start = _dateOnly(item.recurrenceStartDate ?? item.date);
  if (target.isBefore(start)) return false;
  final end = item.endDate == null ? null : _dateOnly(item.endDate!);
  if (end != null && target.isAfter(end)) return false;

  switch (item.recurrence) {
    case RecurrenceFrequency.none:
      return DateUtils.isSameDay(baseDate, target);
    case RecurrenceFrequency.everyDay:
      return true;
    case RecurrenceFrequency.weekdays:
      return item.daysWeek.contains(target.weekday);
    case RecurrenceFrequency.weekend:
      return target.weekday == DateTime.saturday ||
          target.weekday == DateTime.sunday;
    case RecurrenceFrequency.everyWeek:
      return _matchesWeeklyInterval(target, start, 1);
    case RecurrenceFrequency.everyTwoWeeks:
      return _matchesWeeklyInterval(target, start, 2);
    case RecurrenceFrequency.everyFourWeeks:
      return _matchesWeeklyInterval(target, start, 4);
    case RecurrenceFrequency.everyMonth:
      return _matchesMonthlyInterval(target, start, 1);
    case RecurrenceFrequency.everyTwoMonths:
      return _matchesMonthlyInterval(target, start, 2);
    case RecurrenceFrequency.everyThreeMonths:
      return _matchesMonthlyInterval(target, start, 3);
    case RecurrenceFrequency.everyFourMonths:
      return _matchesMonthlyInterval(target, start, 4);
    case RecurrenceFrequency.everySixMonths:
      return _matchesMonthlyInterval(target, start, 6);
    case RecurrenceFrequency.everyYear:
      return _matchesYearlyInterval(target, start);
  }
}

bool _matchesWeeklyInterval(DateTime target, DateTime start, int everyWeeks) {
  final difference = target.difference(start).inDays;
  return difference >= 0 &&
      target.weekday == start.weekday &&
      difference % (7 * everyWeeks) == 0;
}

bool _matchesMonthlyInterval(DateTime target, DateTime start, int everyMonths) {
  final months = (target.year - start.year) * 12 + (target.month - start.month);
  if (months < 0 || months % everyMonths != 0) return false;
  final lastDay = DateTime(target.year, target.month + 1, 0).day;
  final expectedDay = math.min(start.day, lastDay);
  return target.day == expectedDay;
}

bool _matchesYearlyInterval(DateTime target, DateTime start) {
  if (target.year < start.year) return false;
  final lastDay = DateTime(target.year, start.month + 1, 0).day;
  final expectedDay = math.min(start.day, lastDay);
  return target.month == start.month && target.day == expectedDay;
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String _reminderDateKey(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

String _capitalizeFirst(String value) {
  if (value.isEmpty) return value;
  return '${value[0].toUpperCase()}${value.substring(1)}';
}

/// Pro: every overdue invoice shows up here automatically, most late first.
class _AutomaticOverdueReminders extends ConsumerWidget {
  const _AutomaticOverdueReminders();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invoices = ref.watch(invoicesControllerProvider).value ?? const [];
    final customers = {
      for (final c in ref.watch(customersControllerProvider).value ?? const [])
        c.id: c,
    };
    final today = DateUtils.dateOnly(DateTime.now());
    final overdue =
        invoices
            .where(
              (d) =>
                  !d.isVoid && d.isOverdueOn(today) && d.balanceTotal > 0.005,
            )
            .toList()
          ..sort((a, b) => a.dueDate.compareTo(b.dueDate));

    return SectionCard(
      title: 'Automatic reminders',
      titleIcon: Icons.notifications_active_outlined,
      child: overdue.isEmpty
          ? Row(
              children: [
                Icon(
                  Icons.check_circle_outline_rounded,
                  color: AppColors.success,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No overdue invoices. New ones will appear here automatically.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${overdue.length} overdue ${overdue.length == 1 ? 'invoice' : 'invoices'} · ${formatMoney(overdue.fold<double>(0, (sum, d) => sum + d.balanceTotal))} to collect',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 12),
                for (final (i, doc) in overdue.take(8).indexed)
                  AppStaggered(
                    index: i,
                    step: const Duration(milliseconds: 45),
                    child: _OverdueRow(
                      number: doc.number,
                      customer:
                          customers[doc.customerId]?.displayName ?? 'Customer',
                      daysLate: doc.daysOverdueOn(today),
                      balance: doc.balanceTotal,
                      onOpen: () => context.go(
                        Uri(
                          path: RoutePaths.invoices,
                          queryParameters: {'q': doc.number},
                        ).toString(),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _OverdueRow extends StatelessWidget {
  const _OverdueRow({
    required this.number,
    required this.customer,
    required this.daysLate,
    required this.balance,
    required this.onOpen,
  });

  final String number;
  final String customer;
  final int daysLate;
  final double balance;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final urgent = daysLate > 30;
    return AppPressable(
      onTap: onOpen,
      lift: 1,
      hoverScale: 1.005,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Icon(
              Icons.schedule_rounded,
              size: 20,
              color: urgent ? AppColors.error : AppColors.tileOrange,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$number · $customer',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    '$daysLate ${daysLate == 1 ? 'day' : 'days'} late',
                    style: TextStyle(
                      color: urgent ? AppColors.error : AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              formatMoney(balance),
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}
