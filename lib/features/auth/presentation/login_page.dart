import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/auth/application/auth_controller.dart';
import 'package:invoicevelo/features/auth/presentation/auth_layout.dart';
import 'package:invoicevelo/core/data/seed_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pin_code_fields/pin_code_fields.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  static final Uri _termsUri = Uri.parse('https://invoicevelo.com/terms');
  static final Uri _privacyUri = Uri.parse('https://invoicevelo.com/privacy');

  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  String _otpCode = '';

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final otpSent = auth.otpEmail != null;
    String? safeRedirectTo() {
      final raw =
          GoRouterState.of(context).uri.queryParameters['redirect']?.trim() ??
          '';
      if (raw.isEmpty) return null;
      var value = raw;
      if (value.startsWith('/#/')) value = value.substring(2);
      if (value.startsWith('#/')) value = value.substring(1);
      final uri = Uri.tryParse(value);
      if (uri == null) return null;
      if (uri.scheme.isNotEmpty || uri.host.isNotEmpty) return null;
      final path = (uri.fragment.startsWith('/') && uri.path == '/')
          ? uri.fragment
          : uri.path;
      if (!path.startsWith('/')) return null;
      if (path == RoutePaths.login || path == RoutePaths.recover) return null;
      return Uri(
        path: path,
        queryParameters: uri.queryParameters.isEmpty
            ? null
            : uri.queryParameters,
      ).toString();
    }

    ref.listen(authControllerProvider, (previous, next) {
      if (next.error != null && next.error != previous?.error) {
        ToastHelper.showError(context, next.error!);
      }
      if (next.otpEmail != null &&
          next.otpEmail != previous?.otpEmail &&
          !next.isAuthenticated) {
        ToastHelper.showSuccess(context, 'Code sent to ${next.otpEmail}.');
      }
      if (next.isAuthenticated) {
        ToastHelper.showSuccess(context, 'Signed in.');
        final redirect = safeRedirectTo();
        context.go(redirect ?? RoutePaths.workspaceSetup);
      }
    });

    return AuthSplitLayout(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppStaggered(
              offset: const Offset(0, 18),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 360),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0.06, 0),
                      end: Offset.zero,
                    ).animate(a),
                    child: child,
                  ),
                ),
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topLeft,
                  children: [...previous, ?current],
                ),
                child: Text(
                  otpSent ? 'Check your email.' : 'Welcome back.',
                  key: ValueKey('title-$otpSent'),
                  style: TextStyle(
                    fontSize: 52,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                    letterSpacing: -1.8,
                    height: 1.04,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            AppStaggered(
              index: 1,
              step: const Duration(milliseconds: 80),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 360),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0.06, 0),
                      end: Offset.zero,
                    ).animate(a),
                    child: child,
                  ),
                ),
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topLeft,
                  children: [...previous, ?current],
                ),
                child: Text(
                  key: ValueKey('subtitle-$otpSent'),
                  otpSent
                      ? 'Enter the 8-digit code we sent to ${auth.otpEmail ?? 'your email'}.'
                      : 'Sign in with your work email. We\'ll send you a one-time code — no password needed.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 16,
                    height: 1.45,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 32),
            AppStaggered(
              index: 2,
              step: const Duration(milliseconds: 80),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 380),
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.94, end: 1.0).animate(a),
                    child: child,
                  ),
                ),
                child: !otpSent
                    ? TextFormField(
                        key: const ValueKey('email-field'),
                        controller: _email,
                        autofocus: true,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.go,
                        autofillHints: const [AutofillHints.email],
                        onFieldSubmitted: auth.isLoading
                            ? null
                            : (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: 'Work email',
                          hintText: 'you@company.com',
                          prefixIcon: Icon(
                            Icons.mail_outline_rounded,
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                        ),
                        validator: (value) {
                          final v = (value ?? '').trim();
                          return RegExp(
                                r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                              ).hasMatch(v)
                              ? null
                              : 'Enter a valid email.';
                        },
                      )
                    : LayoutBuilder(
                        key: const ValueKey('pin-field'),
                        builder: (context, constraints) {
                          const digits = 8;
                          const gap = 8.0;
                          final fieldWidth =
                              ((constraints.maxWidth - gap * (digits - 1)) /
                                      digits)
                                  .clamp(30.0, 54.0);
                          return PinCodeTextField(
                            appContext: context,
                            autoFocus: true,
                            keyboardType: TextInputType.number,
                            length: digits,
                            animationType: AnimationType.scale,
                            animationDuration: const Duration(
                              milliseconds: 220,
                            ),
                            enableActiveFill: true,
                            autoDisposeControllers: false,
                            textStyle: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                            ),
                            cursorColor: AppColors.ink,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            pinTheme: PinTheme(
                              shape: PinCodeFieldShape.box,
                              borderRadius: BorderRadius.circular(14),
                              fieldHeight: fieldWidth * 1.15,
                              fieldWidth: fieldWidth,
                              inactiveColor: AppColors.border,
                              selectedColor: AppColors.ink,
                              activeColor: AppColors.ink,
                              inactiveFillColor: AppColors.white,
                              selectedFillColor: AppColors.white,
                              activeFillColor: AppColors.white,
                            ),
                            beforeTextPaste: (_) => true,
                            onChanged: (value) => _otpCode = value,
                            onCompleted: (_) => _verifyCode(),
                          );
                        },
                      ),
              ),
            ),
            const SizedBox(height: 20),
            AppStaggered(
              index: 3,
              step: const Duration(milliseconds: 80),
              child: AppArrowButton(
                label: otpSent ? 'Verify and sign in' : 'Send code',
                loading: auth.isLoading,
                onPressed: otpSent ? _verifyCode : _submit,
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              child: !otpSent
                  ? const SizedBox(width: double.infinity)
                  : AppStaggered(
                      key: const ValueKey('otp-actions'),
                      offset: const Offset(0, -8),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton.icon(
                              onPressed: auth.isLoading ? null : _changeEmail,
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                size: 16,
                              ),
                              label: const Text('Use another email'),
                            ),
                            TextButton(
                              onPressed: auth.isLoading
                                  ? null
                                  : () => _submit(resend: true),
                              child: const Text('Resend code'),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 20),
            const AppStaggered(
              index: 4,
              step: Duration(milliseconds: 80),
              child: InfoNote(
                text: 'Secure email access. We never ask for a password.',
              ),
            ),
            const SizedBox(height: 20),
            AppStaggered(
              index: 5,
              step: const Duration(milliseconds: 80),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  Text(
                    'Just looking around?',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                    ),
                  ),
                  if (!otpSent)
                    _LinkText(
                      'Explore the demo company →',
                      auth.isLoading
                          ? () {}
                          : () {
                              _email.text = demoAccountEmail;
                              _submit();
                            },
                      fontSize: 14,
                    )
                  else
                    Text(
                      'Use $demoAccountEmail with any 8-digit code.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            AppStaggered(
              index: 6,
              step: const Duration(milliseconds: 80),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  Text(
                    'By continuing you agree to the',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                  _LinkText('Terms of Service', () => _openLegalUrl(_termsUri)),
                  Text(
                    'and',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                  _LinkText('Privacy Policy', () => _openLegalUrl(_privacyUri)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit({bool resend = false}) async {
    if (ref.read(authControllerProvider).isLoading) return;
    if (!_formKey.currentState!.validate()) return;
    final auth = ref.read(authControllerProvider);
    final email = (resend ? (auth.otpEmail ?? '') : _email.text).trim();
    if (email.isEmpty) {
      ToastHelper.showError(
        context,
        'Email not found; cannot resend the code.',
      );
      return;
    }
    final ok = await ref
        .read(authControllerProvider.notifier)
        .requestOtp(email);
    if (!resend) {
      _otpCode = '';
    }
    if (resend && ok && mounted) {
      ToastHelper.showSuccess(context, 'Code resent to $email.');
    }
  }

  Future<void> _verifyCode() async {
    if (_otpCode.trim().length != 8) return;
    final email = (ref.read(authControllerProvider).otpEmail ?? _email.text)
        .trim();
    if (email.isEmpty) {
      ToastHelper.showError(
        context,
        'Email not found; cannot verify the code.',
      );
      return;
    }
    await ref
        .read(authControllerProvider.notifier)
        .verifyOtp(email, _otpCode.trim());
  }

  void _changeEmail() {
    _otpCode = '';
    ref.read(authControllerProvider.notifier).resetOtpFlow();
  }

  Future<void> _openLegalUrl(Uri uri) async {
    final opened = await launchUrl(uri, webOnlyWindowName: '_blank');
    if (!mounted || opened) return;
    ToastHelper.showError(context, 'Could not open the link.');
  }
}

class _LinkText extends StatefulWidget {
  const _LinkText(this.text, this.onTap, {this.fontSize = 12});

  final String text;
  final VoidCallback onTap;
  final double fontSize;

  @override
  State<_LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<_LinkText> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedSlide(
          offset: Offset(_hovered ? 0.03 : 0, 0),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutBack,
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 200),
            style: TextStyle(
              color: _hovered ? AppColors.primary : AppColors.textPrimary,
              fontSize: widget.fontSize,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.underline,
              decorationColor: _hovered
                  ? AppColors.primary
                  : AppColors.textPrimary,
            ),
            child: Text(widget.text),
          ),
        ),
      ),
    );
  }
}
