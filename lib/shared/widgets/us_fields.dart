import 'package:flutter/material.dart';
import 'package:invoicevelo/shared/widgets/searchable_dropdown.dart';
import 'package:flutter/services.dart';
import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/shared/enums/app_enums.dart';
import 'package:invoicevelo/shared/models/domain_models.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';

/// 12345 or 12345-6789.
final RegExp usZipPattern = RegExp(r'^\d{5}(-\d{4})?$');

String? validateUsZip(String? value, {bool required = false}) {
  final v = (value ?? '').trim();
  if (v.isEmpty) return required ? 'ZIP code is required.' : null;
  if (!usZipPattern.hasMatch(v)) return 'Use 5 digits (78701) or ZIP+4.';
  return null;
}

String? validateEmail(String? value, {bool required = false}) {
  final v = (value ?? '').trim();
  if (v.isEmpty) return required ? 'Email is required.' : null;
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)) {
    return 'Enter a valid email.';
  }
  return null;
}

String? validateUsPhone(String? value) {
  final digits = (value ?? '').replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return null;
  if (digits.length == 10 || (digits.length == 11 && digits.startsWith('1'))) {
    return null;
  }
  return 'Use a 10-digit US number.';
}

/// EIN: 12-3456789.
String? validateEin(String? value) {
  final v = (value ?? '').trim();
  if (v.isEmpty) return null;
  if (!RegExp(r'^\d{2}-?\d{7}$').hasMatch(v)) return 'Format: 12-3456789.';
  return null;
}

/// Formats as (512) 555-0100 while typing.
class UsPhoneInputFormatter extends TextInputFormatter {
  const UsPhoneInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 10 && digits.startsWith('1')) {
      digits = digits.substring(1);
    }
    if (digits.length > 10) digits = digits.substring(0, 10);
    final text = formatUsPhone(digits);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

String formatUsPhone(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.isEmpty) return '';
  if (d.length <= 3) return '($d';
  if (d.length <= 6) return '(${d.substring(0, 3)}) ${d.substring(3)}';
  return '(${d.substring(0, 3)}) ${d.substring(3, 6)}-${d.substring(6, d.length.clamp(6, 10))}';
}

/// EIN as 12-3456789 while typing.
class EinInputFormatter extends TextInputFormatter {
  const EinInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var d = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (d.length > 9) d = d.substring(0, 9);
    final text = d.length <= 2 ? d : '${d.substring(0, 2)}-${d.substring(2)}';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Holds the text controllers of one postal address.
class AddressControllers {
  AddressControllers([PostalAddress address = const PostalAddress()])
    : street = TextEditingController(text: address.street),
      suite = TextEditingController(text: address.apartmentSuite),
      city = TextEditingController(text: address.city),
      zip = TextEditingController(text: address.postalCode),
      state = address.state.trim().toUpperCase(),
      country = address.country.trim().isEmpty
          ? 'United States'
          : address.country;

  final TextEditingController street;
  final TextEditingController suite;
  final TextEditingController city;
  final TextEditingController zip;
  String state;
  String country;

  bool get isUs {
    final c = country.trim().toLowerCase();
    return c.isEmpty || c == 'united states' || c == 'us' || c == 'usa';
  }

  PostalAddress get value => PostalAddress(
    street: street.text.trim(),
    apartmentSuite: suite.text.trim(),
    city: city.text.trim(),
    state: state.trim(),
    postalCode: zip.text.trim(),
    country: country.trim().isEmpty ? 'United States' : country.trim(),
  );

  void dispose() {
    street.dispose();
    suite.dispose();
    city.dispose();
    zip.dispose();
  }
}

/// Street / suite / city / state / ZIP, in US order.
class UsAddressFields extends StatefulWidget {
  const UsAddressFields({
    required this.controllers,
    this.requireZip = false,
    super.key,
  });

  final AddressControllers controllers;
  final bool requireZip;

  @override
  State<UsAddressFields> createState() => _UsAddressFieldsState();
}

class _UsAddressFieldsState extends State<UsAddressFields> {
  @override
  Widget build(BuildContext context) {
    final c = widget.controllers;
    final knownState = usStates.any((s) => s.code == c.state);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormFieldWrapper(
          label: 'Street address',
          child: TextFormField(
            controller: c.street,
            decoration: const InputDecoration(hintText: '123 Main St'),
          ),
        ),
        const SizedBox(height: 10),
        FormFieldWrapper(
          label: 'Apt, suite, unit (optional)',
          child: TextFormField(
            controller: c.suite,
            decoration: const InputDecoration(hintText: 'Suite 200'),
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final city = FormFieldWrapper(
              label: 'City',
              child: TextFormField(controller: c.city),
            );
            final state = FormFieldWrapper(
              label: 'State',
              child: c.isUs
                  ? AppSearchableDropdown<String>(
                      value: knownState ? c.state : null,
                      options: [for (final s in usStates) s.code],
                      labelOf: usStateName,
                      subtitleOf: (code) => code,
                      selectedLabelOf: (code) => '$code — ${usStateName(code)}',
                      hint: 'Select',
                      searchHint: 'Search states…',
                      onChanged: (v) => setState(() => c.state = v),
                    )
                  : TextFormField(
                      initialValue: c.state,
                      decoration: const InputDecoration(
                        hintText: 'State / province',
                      ),
                      onChanged: (v) => c.state = v,
                    ),
            );
            final zip = FormFieldWrapper(
              label: c.isUs ? 'ZIP code' : 'Postal code',
              child: TextFormField(
                controller: c.zip,
                keyboardType: TextInputType.number,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: c.isUs
                    ? (v) => validateUsZip(v, required: widget.requireZip)
                    : null,
                decoration: InputDecoration(hintText: c.isUs ? '78701' : ''),
              ),
            );
            if (constraints.maxWidth < 520) {
              return Column(
                children: [
                  city,
                  const SizedBox(height: 10),
                  state,
                  const SizedBox(height: 10),
                  zip,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 4, child: city),
                const SizedBox(width: 10),
                Expanded(flex: 3, child: state),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: zip),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        FormFieldWrapper(
          label: 'Country',
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: c.isUs ? 'United States' : 'Other',
            items: const [
              DropdownMenuItem(
                value: 'United States',
                child: Text('United States'),
              ),
              DropdownMenuItem(value: 'Other', child: Text('Outside the US')),
            ],
            onChanged: (v) => setState(() {
              c.country = v == 'United States' ? 'United States' : 'Other';
              if (!c.isUs) c.state = '';
            }),
          ),
        ),
        if (!c.isUs) ...[
          const SizedBox(height: 6),
          Text(
            'Foreign customers are generally not charged US sales tax on exported goods. Confirm with your tax advisor.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ],
      ],
    );
  }
}

/// Small titled block used inside forms.
class FormBlock extends StatelessWidget {
  const FormBlock({
    required this.title,
    required this.child,
    this.icon,
    this.subtitle,
    super.key,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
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
              if (icon != null) ...[
                Icon(icon, size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Label + switch row.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.helper,
    super.key,
  });

  final String label;
  final String? helper;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (helper != null)
                Text(
                  helper!,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
            ],
          ),
        ),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }
}
