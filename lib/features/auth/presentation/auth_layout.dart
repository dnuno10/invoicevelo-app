import 'package:flutter/material.dart';
import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';

/// Layout for the sign-in, recovery and onboarding screens: a white page with
/// the form on the left and, on wide screens, a bento of solid colour tiles on
/// the right.
class AuthSplitLayout extends StatelessWidget {
  const AuthSplitLayout({
    required this.child,
    this.maxFormWidth = 460,
    super.key,
  });

  final Widget child;
  final double maxFormWidth;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 1080;

    final form = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxFormWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppStaggered(
            offset: const Offset(0, -10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Image.asset(
                'assets/img/invoicevelo-logo.png',
                height: 56,
                fit: BoxFit.contain,
              ),
            ),
          ),
          const SizedBox(height: 48),
          child,
        ],
      ),
    );

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 56 : 24,
              vertical: 40,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1240),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 10,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: form,
                          ),
                        ),
                        const SizedBox(width: 64),
                        const Expanded(flex: 11, child: _WhyPanel()),
                      ],
                    )
                  : Center(child: form),
            ),
          ),
        ),
      ),
    );
  }
}

class _WhyPanel extends StatelessWidget {
  const _WhyPanel();

  static const _tiles = [
    (
      AppColors.tileBlue,
      Icons.description_outlined,
      'Estimates',
      '2 min',
      'From draft to sent',
      true,
    ),
    (
      AppColors.tileGreen,
      Icons.receipt_long_outlined,
      'Invoices',
      '1-click',
      'Convert an accepted estimate',
      false,
    ),
    (
      AppColors.tileOrange,
      Icons.percent_rounded,
      'Sales tax',
      '50 states',
      'State, county and city rates',
      true,
    ),
    (
      AppColors.tileDark,
      Icons.bar_chart_rounded,
      'Reports',
      '1099',
      'P&L, A/R aging and Schedule C',
      false,
    ),
  ];

  Widget _tile(int i) {
    final t = _tiles[i];
    return AppStaggered(
      index: i + 1,
      step: const Duration(milliseconds: 90),
      offset: const Offset(0, 22),
      scaleFrom: 0.94,
      child: BentoTile(
        color: t.$1,
        icon: t.$2,
        title: t.$3,
        value: t.$4,
        caption: t.$5,
        countUp: t.$6,
        minHeight: 190,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppStaggered(
          offset: const Offset(24, 0),
          child: Text(
            'Get paid faster.',
            style: TextStyle(
              fontSize: 44,
              fontWeight: FontWeight.w500,
              letterSpacing: -1.5,
              height: 1.05,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 28),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _tile(0)),
            const SizedBox(width: 14),
            Expanded(child: _tile(1)),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _tile(2)),
            const SizedBox(width: 14),
            Expanded(child: _tile(3)),
          ],
        ),
        const SizedBox(height: 22),
        for (final (i, line) in const [
          'Unlimited customers, estimates and invoices',
          'Partial payments, balances and reminders',
          'Ready for EIN, W-9 and 1099 workflows',
        ].indexed)
          AppStaggered(
            index: i + 5,
            step: const Duration(milliseconds: 90),
            offset: const Offset(-12, 0),
            child: _CheckLine(line, delayIndex: i + 5),
          ),
      ],
    );
  }
}

class _CheckLine extends StatelessWidget {
  const _CheckLine(this.text, {this.delayIndex = 0});

  final String text;
  final int delayIndex;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          AppStaggered(
            index: delayIndex + 2,
            step: const Duration(milliseconds: 90),
            offset: Offset.zero,
            scaleFrom: 0.3,
            child: Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.tileGreen,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Icon(
                Icons.check_rounded,
                size: 13,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 15),
            ),
          ),
        ],
      ),
    );
  }
}
