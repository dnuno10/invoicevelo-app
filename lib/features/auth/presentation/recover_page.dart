import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:invoicevelo/core/constants/app_colors.dart';
import 'package:invoicevelo/core/routing/route_paths.dart';
import 'package:invoicevelo/features/auth/application/auth_controller.dart';
import 'package:invoicevelo/features/auth/presentation/auth_layout.dart';
import 'package:invoicevelo/shared/widgets/app_widgets.dart';

class RecoverPage extends ConsumerStatefulWidget {
  const RecoverPage({super.key});

  @override
  ConsumerState<RecoverPage> createState() => _RecoverPageState();
}

class _RecoverPageState extends ConsumerState<RecoverPage> {
  final _emailController = TextEditingController();
  bool _sent = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _emailController.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      ToastHelper.showWarning(context, 'Enter a valid email.');
      return;
    }
    await ref.read(authControllerProvider.notifier).recoverPassword(email);
    if (!mounted) return;
    if (ref.read(authControllerProvider).error == null) {
      setState(() => _sent = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    return AuthSplitLayout(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _sent ? 'Check your inbox.' : 'Can\'t get in?',
            style: TextStyle(
              fontSize: 52,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
              letterSpacing: -1.8,
              height: 1.04,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            _sent
                ? 'If an account exists for ${_emailController.text.trim()}, you\'ll receive sign-in instructions in a few minutes. Check your spam folder too.'
                : 'Enter the email you use for InvoiceVelo and we\'ll send you instructions to regain access.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 16,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 32),
          if (!_sent) ...[
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                labelText: 'Work email',
                prefixIcon: Icon(
                  Icons.mail_outline_rounded,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: auth.isLoading ? null : _send,
                child: auth.isLoading
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: AppColors.white,
                        ),
                      )
                    : const Text('Send instructions'),
              ),
            ),
            if (auth.error != null) ...[
              const SizedBox(height: 10),
              Text(
                auth.error!,
                style: TextStyle(
                  color: AppColors.error,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ],
          ],
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => context.go(RoutePaths.login),
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: const Text('Back to sign in'),
          ),
        ],
      ),
    );
  }
}
