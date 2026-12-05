import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:flutter/material.dart';

class FinanceIconOption {
  const FinanceIconOption({
    required this.key,
    required this.label,
    required this.icon,
  });

  final String key;
  final String label;
  final IconData icon;
}

String _displayFinanceIconLabel(FinanceIconOption option) {
  if (!currentAppLocale().languageCode.toLowerCase().startsWith('en')) {
    return option.label;
  }
  return option.key
      .split('_')
      .map(
        (part) => part.isEmpty
            ? part
            : '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}',
      )
      .join(' ');
}

const List<FinanceIconOption> financeIconOptions = [
  FinanceIconOption(key: 'wallet', label: 'Wallet', icon: Icons.wallet_rounded),
  FinanceIconOption(
    key: 'payments',
    label: 'Payments',
    icon: Icons.payments_rounded,
  ),
  FinanceIconOption(
    key: 'attach_money',
    label: 'Money',
    icon: Icons.attach_money_rounded,
  ),
  FinanceIconOption(
    key: 'account_balance',
    label: 'Bank',
    icon: Icons.account_balance_rounded,
  ),
  FinanceIconOption(
    key: 'credit_card',
    label: 'Card',
    icon: Icons.credit_card_rounded,
  ),
  FinanceIconOption(
    key: 'receipt_long',
    label: 'Receipt',
    icon: Icons.receipt_long_rounded,
  ),
  FinanceIconOption(
    key: 'point_of_sale',
    label: 'Cashbox',
    icon: Icons.point_of_sale_rounded,
  ),
  FinanceIconOption(
    key: 'storefront',
    label: 'Store',
    icon: Icons.storefront_rounded,
  ),
  FinanceIconOption(
    key: 'shopping_cart',
    label: 'Cart',
    icon: Icons.shopping_cart_rounded,
  ),
  FinanceIconOption(
    key: 'shopping_bag',
    label: 'Bag',
    icon: Icons.shopping_bag_rounded,
  ),
  FinanceIconOption(
    key: 'inventory_2',
    label: 'Inventory',
    icon: Icons.inventory_2_rounded,
  ),
  FinanceIconOption(
    key: 'local_shipping',
    label: 'Shipping',
    icon: Icons.local_shipping_rounded,
  ),
  FinanceIconOption(key: 'sell', label: 'Sale', icon: Icons.sell_rounded),
  FinanceIconOption(
    key: 'savings',
    label: 'Savings',
    icon: Icons.savings_rounded,
  ),
  FinanceIconOption(
    key: 'trending_up',
    label: 'Payments',
    icon: Icons.trending_up_rounded,
  ),
  FinanceIconOption(
    key: 'trending_down',
    label: 'Expense',
    icon: Icons.trending_down_rounded,
  ),
  FinanceIconOption(
    key: 'insights',
    label: 'Report',
    icon: Icons.insights_rounded,
  ),
  FinanceIconOption(
    key: 'pie_chart',
    label: 'Chart',
    icon: Icons.pie_chart_rounded,
  ),
  FinanceIconOption(
    key: 'bar_chart',
    label: 'Bars',
    icon: Icons.bar_chart_rounded,
  ),
  FinanceIconOption(
    key: 'leaderboard',
    label: 'Ranking',
    icon: Icons.leaderboard_rounded,
  ),
  FinanceIconOption(
    key: 'campaign',
    label: 'Marketing',
    icon: Icons.campaign_rounded,
  ),
  FinanceIconOption(
    key: 'ads_click',
    label: 'Advertising',
    icon: Icons.ads_click_rounded,
  ),
  FinanceIconOption(key: 'public', label: 'Web', icon: Icons.public_rounded),
  FinanceIconOption(
    key: 'language',
    label: 'Language',
    icon: Icons.language_rounded,
  ),
  FinanceIconOption(key: 'groups', label: 'Team', icon: Icons.groups_rounded),
  FinanceIconOption(key: 'person', label: 'Person', icon: Icons.person_rounded),
  FinanceIconOption(
    key: 'person_add',
    label: 'New customer',
    icon: Icons.person_add_alt_1_rounded,
  ),
  FinanceIconOption(
    key: 'support_agent',
    label: 'Support',
    icon: Icons.support_agent_rounded,
  ),
  FinanceIconOption(key: 'badge', label: 'Payroll', icon: Icons.badge_rounded),
  FinanceIconOption(key: 'work', label: 'Work', icon: Icons.work_rounded),
  FinanceIconOption(
    key: 'business_center',
    label: 'Business',
    icon: Icons.business_center_rounded,
  ),
  FinanceIconOption(
    key: 'apartment',
    label: 'Office',
    icon: Icons.apartment_rounded,
  ),
  FinanceIconOption(
    key: 'home_work',
    label: 'Rent',
    icon: Icons.home_work_rounded,
  ),
  FinanceIconOption(
    key: 'construction',
    label: 'Construction',
    icon: Icons.construction_rounded,
  ),
  FinanceIconOption(key: 'build', label: 'Tool', icon: Icons.build_rounded),
  FinanceIconOption(
    key: 'handyman',
    label: 'Maintenance',
    icon: Icons.handyman_rounded,
  ),
  FinanceIconOption(
    key: 'engineering',
    label: 'Engineering',
    icon: Icons.engineering_rounded,
  ),
  FinanceIconOption(
    key: 'plumbing',
    label: 'Plumbing',
    icon: Icons.plumbing_rounded,
  ),
  FinanceIconOption(
    key: 'electrical_services',
    label: 'Electricity',
    icon: Icons.electrical_services_rounded,
  ),
  FinanceIconOption(
    key: 'electric_bolt',
    label: 'Electric bill',
    icon: Icons.electric_bolt_rounded,
  ),
  FinanceIconOption(
    key: 'water_drop',
    label: 'Water',
    icon: Icons.water_drop_rounded,
  ),
  FinanceIconOption(
    key: 'local_gas_station',
    label: 'Fuel',
    icon: Icons.local_gas_station_rounded,
  ),
  FinanceIconOption(
    key: 'commute',
    label: 'Transportation',
    icon: Icons.commute_rounded,
  ),
  FinanceIconOption(
    key: 'directions_car',
    label: 'Car',
    icon: Icons.directions_car_rounded,
  ),
  FinanceIconOption(key: 'flight', label: 'Travel', icon: Icons.flight_rounded),
  FinanceIconOption(key: 'hotel', label: 'Lodging', icon: Icons.hotel_rounded),
  FinanceIconOption(
    key: 'restaurant',
    label: 'Food',
    icon: Icons.restaurant_rounded,
  ),
  FinanceIconOption(
    key: 'local_cafe',
    label: 'Coffee',
    icon: Icons.local_cafe_rounded,
  ),
  FinanceIconOption(
    key: 'lunch_dining',
    label: 'Groceries',
    icon: Icons.lunch_dining_rounded,
  ),
  FinanceIconOption(
    key: 'medical_services',
    label: 'Health',
    icon: Icons.medical_services_rounded,
  ),
  FinanceIconOption(
    key: 'fitness_center',
    label: 'Gym',
    icon: Icons.fitness_center_rounded,
  ),
  FinanceIconOption(
    key: 'school',
    label: 'Education',
    icon: Icons.school_rounded,
  ),
  FinanceIconOption(
    key: 'menu_book',
    label: 'Courses',
    icon: Icons.menu_book_rounded,
  ),
  FinanceIconOption(
    key: 'computer',
    label: 'Computer',
    icon: Icons.computer_rounded,
  ),
  FinanceIconOption(
    key: 'laptop_mac',
    label: 'Laptop',
    icon: Icons.laptop_mac_rounded,
  ),
  FinanceIconOption(
    key: 'desktop_windows',
    label: 'Desk',
    icon: Icons.desktop_windows_rounded,
  ),
  FinanceIconOption(
    key: 'smartphone',
    label: 'Mobile',
    icon: Icons.smartphone_rounded,
  ),
  FinanceIconOption(
    key: 'headset_mic',
    label: 'Audio',
    icon: Icons.headset_mic_rounded,
  ),
  FinanceIconOption(key: 'print', label: 'Printing', icon: Icons.print_rounded),
  FinanceIconOption(
    key: 'devices',
    label: 'Devices',
    icon: Icons.devices_rounded,
  ),
  FinanceIconOption(key: 'cloud', label: 'Cloud', icon: Icons.cloud_rounded),
  FinanceIconOption(key: 'dns', label: 'Server', icon: Icons.dns_rounded),
  FinanceIconOption(
    key: 'router',
    label: 'Internet',
    icon: Icons.router_rounded,
  ),
  FinanceIconOption(
    key: 'security',
    label: 'Security',
    icon: Icons.security_rounded,
  ),
  FinanceIconOption(
    key: 'shield',
    label: 'Protection',
    icon: Icons.shield_rounded,
  ),
  FinanceIconOption(key: 'lock', label: 'Lock', icon: Icons.lock_rounded),
  FinanceIconOption(
    key: 'verified',
    label: 'Validated',
    icon: Icons.verified_rounded,
  ),
  FinanceIconOption(
    key: 'description',
    label: 'Document',
    icon: Icons.description_rounded,
  ),
  FinanceIconOption(key: 'folder', label: 'Folder', icon: Icons.folder_rounded),
  FinanceIconOption(
    key: 'inventory',
    label: 'Stock',
    icon: Icons.inventory_rounded,
  ),
  FinanceIconOption(
    key: 'qr_code_2',
    label: 'QR',
    icon: Icons.qr_code_2_rounded,
  ),
  FinanceIconOption(
    key: 'warehouse',
    label: 'Warehouse',
    icon: Icons.warehouse_rounded,
  ),
  FinanceIconOption(key: 'store', label: 'Branch', icon: Icons.store_rounded),
  FinanceIconOption(
    key: 'local_mall',
    label: 'Mall',
    icon: Icons.local_mall_rounded,
  ),
  FinanceIconOption(key: 'redeem', label: 'Gift', icon: Icons.redeem_rounded),
  FinanceIconOption(
    key: 'card_giftcard',
    label: 'Promotion',
    icon: Icons.card_giftcard_rounded,
  ),
  FinanceIconOption(
    key: 'loyalty',
    label: 'Loyalty',
    icon: Icons.loyalty_rounded,
  ),
  FinanceIconOption(
    key: 'workspace_premium',
    label: 'Destacado',
    icon: Icons.workspace_premium_rounded,
  ),
  FinanceIconOption(
    key: 'emoji_events',
    label: 'Award',
    icon: Icons.emoji_events_rounded,
  ),
  FinanceIconOption(
    key: 'celebration',
    label: 'Event',
    icon: Icons.celebration_rounded,
  ),
  FinanceIconOption(
    key: 'schedule',
    label: 'Schedule',
    icon: Icons.schedule_rounded,
  ),
  FinanceIconOption(
    key: 'calendar_month',
    label: 'Calendar',
    icon: Icons.calendar_month_rounded,
  ),
  FinanceIconOption(key: 'today', label: 'Today', icon: Icons.today_rounded),
  FinanceIconOption(
    key: 'event_repeat',
    label: 'Recurring',
    icon: Icons.event_repeat_rounded,
  ),
  FinanceIconOption(key: 'alarm', label: 'Alert', icon: Icons.alarm_rounded),
  FinanceIconOption(
    key: 'notifications',
    label: 'Notification',
    icon: Icons.notifications_rounded,
  ),
  FinanceIconOption(key: 'mail', label: 'Email', icon: Icons.mail_rounded),
  FinanceIconOption(key: 'call', label: 'Call', icon: Icons.call_rounded),
  FinanceIconOption(key: 'chat', label: 'Message', icon: Icons.chat_rounded),
  FinanceIconOption(
    key: 'forum',
    label: 'Conversation',
    icon: Icons.forum_rounded,
  ),
  FinanceIconOption(
    key: 'handshake',
    label: 'Agreement',
    icon: Icons.handshake_rounded,
  ),
  FinanceIconOption(key: 'gavel', label: 'Legal', icon: Icons.gavel_rounded),
  FinanceIconOption(
    key: 'account_balance_wallet',
    label: 'Wallet',
    icon: Icons.account_balance_wallet_rounded,
  ),
  FinanceIconOption(
    key: 'request_quote',
    label: 'Estimate',
    icon: Icons.request_quote_rounded,
  ),
  FinanceIconOption(key: 'paid', label: 'Collected', icon: Icons.paid_rounded),
  FinanceIconOption(
    key: 'price_check',
    label: 'Price',
    icon: Icons.price_check_rounded,
  ),
  FinanceIconOption(
    key: 'calculate',
    label: 'Calculation',
    icon: Icons.calculate_rounded,
  ),
  FinanceIconOption(
    key: 'percent',
    label: 'Percentage',
    icon: Icons.percent_rounded,
  ),
  FinanceIconOption(
    key: 'monitor_heart',
    label: 'KPI',
    icon: Icons.monitor_heart_rounded,
  ),
  FinanceIconOption(
    key: 'auto_graph',
    label: 'Trend',
    icon: Icons.auto_graph_rounded,
  ),
  FinanceIconOption(
    key: 'timeline',
    label: 'Timeline',
    icon: Icons.timeline_rounded,
  ),
  FinanceIconOption(key: 'star', label: 'Favorite', icon: Icons.star_rounded),
  FinanceIconOption(
    key: 'check_circle',
    label: 'Confirmed',
    icon: Icons.check_circle_rounded,
  ),
  FinanceIconOption(key: 'flag', label: 'Goal', icon: Icons.flag_rounded),
  FinanceIconOption(key: 'bolt', label: 'Fast', icon: Icons.bolt_rounded),
  FinanceIconOption(key: 'eco', label: 'Sustainable', icon: Icons.eco_rounded),
];

FinanceIconOption financeIconByKey(String key) {
  return financeIconOptions.firstWhere(
    (option) => option.key == key,
    orElse: () => financeIconOptions.first,
  );
}

class FinanceIconAvatar extends StatelessWidget {
  FinanceIconAvatar({
    required this.iconKey,
    this.size = 34,
    this.backgroundColor,
    this.iconColor,
    super.key,
  });

  final String iconKey;
  final double size;
  final Color? backgroundColor;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final option = financeIconByKey(iconKey);
    // Coloured icon only: no tinted tile or border behind it.
    return SizedBox(
      width: size,
      height: size,
      child: Icon(
        option.icon,
        size: size * 0.62,
        color: iconColor ?? AppColors.primary,
      ),
    );
  }
}

class FinanceIconPicker extends StatefulWidget {
  FinanceIconPicker({
    required this.selectedKey,
    required this.onChanged,
    super.key,
  });

  final String selectedKey;
  final ValueChanged<String> onChanged;

  @override
  State<FinanceIconPicker> createState() => _FinanceIconPickerState();
}

class _FinanceIconPickerState extends State<FinanceIconPicker> {
  @override
  Widget build(BuildContext context) {
    final selected = financeIconByKey(widget.selectedKey);
    return Align(
      alignment: Alignment.centerLeft,
      child: IntrinsicWidth(
        child: InkWell(
          hoverDuration: const Duration(milliseconds: 240),
          borderRadius: BorderRadius.circular(14),
          onTap: () => _openPickerDialog(context),
          child: Container(
            padding: EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FinanceIconAvatar(
                  iconKey: selected.key,
                  size: 42,
                  backgroundColor: AppColors.white,
                ),
                SizedBox(width: 12),
                Flexible(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: 260),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _displayFinanceIconLabel(selected),
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          trText('Open a compact dialog to change it'),
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Phones: the whole tile opens the picker; a chevron
                // replaces the button.
                if (MediaQuery.sizeOf(context).width < 420) ...[
                  SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textSecondary,
                  ),
                ] else ...[
                  SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: () => _openPickerDialog(context),
                    icon: Icon(Icons.grid_view_rounded, size: 16),
                    label: Text(trText('Choose')),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openPickerDialog(BuildContext context) async {
    final selectedKey = await showAppDialog<String>(
      context: context,
      builder: (_) => _FinanceIconDialog(selectedKey: widget.selectedKey),
    );

    if (!mounted || selectedKey == null) return;
    widget.onChanged(selectedKey);
  }
}

class _FinanceIconDialog extends StatefulWidget {
  _FinanceIconDialog({required this.selectedKey});

  final String selectedKey;

  @override
  State<_FinanceIconDialog> createState() => _FinanceIconDialogState();
}

class _FinanceIconDialogState extends State<_FinanceIconDialog> {
  late final TextEditingController _searchController;
  String _query = '';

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
    final selected = financeIconByKey(widget.selectedKey);
    final visible = financeIconOptions.where((option) {
      if (_query.isEmpty) return true;
      final query = _query.toLowerCase();
      return _displayFinanceIconLabel(option).toLowerCase().contains(query) ||
          option.label.toLowerCase().contains(query) ||
          option.key.toLowerCase().contains(query);
    }).toList();

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: AppColors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 560,
        height: 560,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final headerMaxHeight = (constraints.maxHeight * 0.40).clamp(
                150.0,
                210.0,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: headerMaxHeight),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      trText('Select icon'),
                                      style: TextStyle(
                                        color: AppColors.textPrimary,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '${visible.length} icons available',
                                      style: TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Row(
                              children: [
                                FinanceIconAvatar(
                                  iconKey: selected.key,
                                  size: 42,
                                  backgroundColor: AppColors.white,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _displayFinanceIconLabel(selected),
                                        style: TextStyle(
                                          color: AppColors.textPrimary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        trText('Tap an icon to select it'),
                                        style: TextStyle(
                                          color: AppColors.textSecondary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _searchController,
                            onChanged: (value) =>
                                setState(() => _query = value.trim()),
                            decoration: InputDecoration(
                              hintText: trText('Search icon by name'),
                              prefixIcon: const Icon(Icons.search_rounded),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: GridView.builder(
                        itemCount: visible.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 6,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                              childAspectRatio: 1,
                            ),
                        itemBuilder: (context, index) {
                          final option = visible[index];
                          final isSelected = option.key == widget.selectedKey;
                          return Tooltip(
                            message: _displayFinanceIconLabel(option),
                            child: InkWell(
                              hoverDuration: const Duration(milliseconds: 240),
                              borderRadius: BorderRadius.circular(14),
                              onTap: () =>
                                  Navigator.of(context).pop(option.key),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppColors.tileBlue
                                      : AppColors.background,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: isSelected
                                        ? AppColors.tileBlue
                                        : AppColors.border,
                                  ),
                                ),
                                child: Icon(
                                  option.icon,
                                  color: isSelected
                                      ? Colors.white
                                      : AppColors.primary,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
