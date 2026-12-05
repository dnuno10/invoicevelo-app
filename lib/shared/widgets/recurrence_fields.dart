import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter/material.dart';

class WeekdayOption {
  const WeekdayOption({required this.value, required this.label});

  final int value;
  final String label;
}

const List<WeekdayOption> weekdayOptions = [
  WeekdayOption(value: 1, label: 'Mon'),
  WeekdayOption(value: 2, label: 'Tue'),
  WeekdayOption(value: 3, label: 'Wed'),
  WeekdayOption(value: 4, label: 'Thu'),
  WeekdayOption(value: 5, label: 'Fri'),
  WeekdayOption(value: 6, label: 'Sat'),
  WeekdayOption(value: 7, label: 'Sun'),
];

String weekdaySummary(Iterable<int> values) {
  final labels = weekdayOptions
      .where((option) => values.contains(option.value))
      .map((option) => trText(option.label))
      .toList();
  if (labels.isEmpty) return trText('No days selected');
  return labels.join(', ');
}

class RecurrenceConfigurationCard extends StatelessWidget {
  RecurrenceConfigurationCard({
    required this.title,
    required this.isRecurring,
    required this.frequency,
    required this.selectedWeekdays,
    required this.onRecurringChanged,
    required this.onFrequencyChanged,
    required this.onToggleWeekday,
    this.startDateController,
    this.startDateLabel = 'Start date',
    this.startDateHintText = 'YYYY-MM-DD',
    this.startDateHelperText,
    this.onStartDateTap,
    this.titleIcon,
    super.key,
  });

  final String title;
  final bool isRecurring;
  final RecurrenceFrequency frequency;
  final Set<int> selectedWeekdays;
  final ValueChanged<bool> onRecurringChanged;
  final ValueChanged<RecurrenceFrequency?> onFrequencyChanged;
  final ValueChanged<int> onToggleWeekday;
  final IconData? titleIcon;
  final TextEditingController? startDateController;
  final String startDateLabel;
  final String startDateHintText;
  final String? startDateHelperText;
  final VoidCallback? onStartDateTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
            ),
            padding: EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(
                        titleIcon ?? FontAwesomeIcons.arrowsRotate.data,
                        size: 14,
                        color: AppColors.textPrimary,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          trText(title),
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                AppSwitch(value: isRecurring, onChanged: onRecurringChanged),
              ],
            ),
          ),
          Container(height: 1, color: AppColors.border),
          Padding(
            padding: EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trText(
                    isRecurring
                        ? 'Activate a rule to generate the entry recurrently.'
                        : 'Disable this option if the entry happens only once.',
                  ),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.4,
                  ),
                ),
                if (isRecurring) ...[
                  SizedBox(height: 12),
                  if (startDateController != null) ...[
                    FormFieldWrapper(
                      label: startDateLabel,
                      child: TextField(
                        controller: startDateController,
                        readOnly: onStartDateTap != null,
                        onTap: onStartDateTap,
                        decoration: InputDecoration(
                          hintText: trText(startDateHintText),
                          suffixIcon: onStartDateTap == null
                              ? null
                              : const Icon(Icons.calendar_month_rounded),
                        ),
                      ),
                    ),
                    if (startDateHelperText != null) ...[
                      SizedBox(height: 8),
                      Text(
                        trText(startDateHelperText!),
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          height: 1.4,
                        ),
                      ),
                    ],
                    SizedBox(height: 12),
                  ],
                  FormFieldWrapper(
                    label: 'Frequency',
                    child: DropdownButtonFormField<RecurrenceFrequency>(
                      initialValue: frequency,
                      isExpanded: true,
                      menuMaxHeight: 320,
                      borderRadius: appMenuBorderRadius,
                      dropdownColor: AppColors.muted,
                      elevation: 0,
                      icon: appDropdownIcon,
                      style: appDropdownTextStyle,
                      decoration: appDropdownDecoration(),
                      items: RecurrenceFrequency.values
                          .map(
                            (option) => DropdownMenuItem(
                              value: option,
                              child: Text(
                                trText(option.label),
                                overflow: TextOverflow.ellipsis,
                                style: appDropdownTextStyle,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: onFrequencyChanged,
                    ),
                  ),
                  if (frequency.supportsWeekdaySelection) ...[
                    SizedBox(height: 12),
                    FormFieldWrapper(
                      label: 'Days of the week',
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: weekdayOptions
                            .map(
                              (option) => FilterChip(
                                selected: selectedWeekdays.contains(
                                  option.value,
                                ),
                                label: Text(trText(option.label)),
                                onSelected: (_) =>
                                    onToggleWeekday(option.value),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      weekdaySummary(selectedWeekdays),
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
