import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:invoicevelo/core/services/backend_providers.dart';
import 'package:invoicevelo/features/auth/data/auth_repository.dart';
import 'package:invoicevelo/features/estimates/application/estimate_pdf_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthState {
  AuthState({
    required this.isAuthenticated,
    this.isLoading = false,
    this.error,
    this.otpEmail,
  });

  final bool isAuthenticated;
  final bool isLoading;
  final String? error;
  final String? otpEmail;

  AuthState copyWith({
    bool? isAuthenticated,
    bool? isLoading,
    String? error,
    String? otpEmail,
  }) {
    return AuthState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      otpEmail: otpEmail ?? this.otpEmail,
    );
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return SupabaseAuthRepository(
    ref.watch(localDatabaseProvider),
    Supabase.instance.client,
  );
});

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    return AuthState(
      isAuthenticated: ref.read(authRepositoryProvider).hasSession,
    );
  }

  Future<bool> requestOtp(String email) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await ref.read(authRepositoryProvider).requestOtp(email: email);
      state = state.copyWith(isLoading: false, error: null, otpEmail: email);
      return true;
    } catch (error) {
      state = state.copyWith(
        isLoading: false,
        error: _humanizeError(error, 'We could not send the code.'),
      );
      return false;
    }
  }

  Future<bool> verifyOtp(String email, String token) async {
    state = state.copyWith(isLoading: true, error: null, otpEmail: email);
    try {
      final ok = await ref
          .read(authRepositoryProvider)
          .verifyOtp(email: email, token: token);
      if (ok) {
        ref.read(sessionEpochProvider.notifier).bump();
        ref.read(loginUpsellProvider.notifier).arm();
        state = AuthState(isAuthenticated: true, otpEmail: email);
        return true;
      }
      state = state.copyWith(
        isLoading: false,
        error: 'That code is not valid.',
      );
      return false;
    } catch (error) {
      state = state.copyWith(
        isLoading: false,
        error: _humanizeError(error, 'We could not verify the code.'),
      );
      return false;
    }
  }

  Future<void> signOut() async {
    await ref.read(authRepositoryProvider).signOut();
    EstimatePdfService.invalidateCompanyCache();
    ref.read(sessionEpochProvider.notifier).bump();
    state = AuthState(isAuthenticated: false);
  }

  void resetOtpFlow() {
    state = AuthState(isAuthenticated: state.isAuthenticated);
  }

  Future<void> recoverPassword(String email) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await ref.read(authRepositoryProvider).recoverPassword(email);
      state = state.copyWith(isLoading: false, error: null);
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        error: 'We could not send the recovery link.',
      );
    }
  }

  String _humanizeError(Object error, String fallback) {
    final message = error is StateError ? error.message : error.toString();
    final trimmed = message.trim();
    return trimmed.isEmpty ? fallback : trimmed;
  }
}
