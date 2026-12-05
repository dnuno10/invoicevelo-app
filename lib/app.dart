import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/localization/app_localization.dart';
import 'package:invoicevelo/core/routing/app_router.dart';
import 'package:invoicevelo/features/billing/presentation/upgrade_widgets.dart';
import 'package:invoicevelo/core/theme/app_theme.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';

class InvoiceVeloApp extends ConsumerWidget {
  const InvoiceVeloApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    installPlanLimitHandler();
    final router = ref.watch(appRouterProvider);
    final presentation = ref.watch(appPresentationSettingsProvider);
    final showThemeOverlay = ref.watch(themeOverlayVisibleProvider);
    syncAppPresentationSettings(presentation);
    AppColors.syncThemeMode(presentation.themeMode);
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'InvoiceVelo',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: presentation.themeMode,
      themeAnimationDuration: const Duration(milliseconds: 220),
      themeAnimationCurve: Curves.easeOutCubic,
      scrollBehavior: const _AppScrollBehavior(),
      builder: (context, child) => Stack(
        children: [
          KeyedSubtree(
            key: ValueKey(
              'app-${presentation.themeMode.name}-${presentation.locale.toLanguageTag()}',
            ),
            child: ToastViewport(child: child ?? const SizedBox.shrink()),
          ),
          IgnorePointer(
            ignoring: !showThemeOverlay,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeOutCubic,
              child: showThemeOverlay
                  ? ColoredBox(
                      key: const ValueKey('theme-loading-overlay'),
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: Center(
                        child: const SizedBox(
                          width: 30,
                          height: 30,
                          child: CircularProgressIndicator(strokeWidth: 2.8),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
      localizationsDelegates: const [
        quill.FlutterQuillLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: const [Locale('es', 'MX'), Locale('en', 'US')],
      locale: presentation.locale,
      routerConfig: router,
    );
  }
}

/// Soft edge bounce (macOS style) across the app.
/// Lists that set their own physics (e.g. NeverScrollable) are unaffected.
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(
        decelerationRate: ScrollDecelerationRate.fast,
      );
}
