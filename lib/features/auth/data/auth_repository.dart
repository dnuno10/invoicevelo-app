import 'package:invoicevelo/core/data/local_database.dart';
import 'package:invoicevelo/core/data/seed_data.dart';
import 'package:invoicevelo/core/services/supabase_repositories.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract class AuthRepository {
  bool get hasSession;
  String? get sessionEmail;
  Future<void> requestOtp({required String email});
  Future<bool> verifyOtp({required String email, required String token});
  Future<void> signOut();
  Future<void> recoverPassword(String email);
}

/// Passwordless sign-in that runs fully on the device while the backend is
/// rebuilt. Any 8-digit code is accepted. Signing in with
/// [demoAccountEmail] loads a populated demo company.
class LocalAuthRepository implements AuthRepository {
  LocalAuthRepository(this._db);

  final LocalDatabase _db;

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  bool get hasSession => (_db.sessionEmail ?? '').isNotEmpty;

  @override
  String? get sessionEmail => _db.sessionEmail;

  @override
  Future<void> requestOtp({required String email}) async {
    if (!_emailPattern.hasMatch(email.trim())) {
      throw StateError('Enter a valid email address.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 350));
  }

  @override
  Future<bool> verifyOtp({required String email, required String token}) async {
    if (!RegExp(r'^\d{8}$').hasMatch(token.trim())) return false;
    final normalized = email.trim().toLowerCase();
    final previous = (_db.sessionEmail ?? '').toLowerCase();
    if (previous.isNotEmpty && previous != normalized) {
      // Different account on this device: start from a clean workspace.
      _db.clearAll();
    }
    _db.sessionEmail = normalized;
    if (normalized == demoAccountEmail && _db.company == null) {
      _db.currentUser = null;
      seedDemoCompany(_db, userEmail: normalized);
    }
    await _db.saveNow();
    return true;
  }

  @override
  Future<void> signOut() async {
    _db.sessionEmail = null;
    await _db.saveNow();
  }

  @override
  Future<void> recoverPassword(String email) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
  }
}

/// Email one-time-code sign-in with Supabase Auth.
///
/// Supabase sends the 8-digit code (see supabase/email-templates). Real
/// accounts keep their data in Supabase (see DataBackend); the demo account
/// ([demoAccountEmail]) stays fully on the device and accepts any code.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._db, this._client)
    : _local = LocalAuthRepository(_db);

  final LocalDatabase _db;
  final SupabaseClient _client;
  final LocalAuthRepository _local;

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  bool _isDemo(String email) => email.trim().toLowerCase() == demoAccountEmail;

  @override
  bool get hasSession {
    if (_isDemo(_db.sessionEmail ?? '')) return true;
    return _client.auth.currentSession != null;
  }

  @override
  String? get sessionEmail {
    if (_isDemo(_db.sessionEmail ?? '')) return _db.sessionEmail;
    return _client.auth.currentUser?.email ?? _db.sessionEmail;
  }

  @override
  Future<void> requestOtp({required String email}) async {
    final normalized = email.trim().toLowerCase();
    if (!_emailPattern.hasMatch(normalized)) {
      throw StateError('Enter a valid email address.');
    }
    if (_isDemo(normalized)) return _local.requestOtp(email: normalized);
    try {
      await _client.auth.signInWithOtp(
        email: normalized,
        shouldCreateUser: true,
      );
    } on AuthException catch (e) {
      throw StateError(_friendly(e));
    }
  }

  @override
  Future<bool> verifyOtp({required String email, required String token}) async {
    final normalized = email.trim().toLowerCase();
    if (_isDemo(normalized)) {
      // Leave any real session so data never mixes with the demo.
      if (_client.auth.currentSession != null) {
        try {
          await _client.auth.signOut();
        } catch (_) {}
      }
      SupabaseSession.reset();
      return _local.verifyOtp(email: normalized, token: token);
    }
    try {
      final response = await _client.auth.verifyOTP(
        type: OtpType.email,
        email: normalized,
        token: token.trim(),
      );
      if (response.session == null) return false;
    } on AuthException catch (e) {
      final message = e.message.toLowerCase();
      if (message.contains('expired') || message.contains('invalid')) {
        throw StateError(
          'That code is invalid or has expired. Request a new one.',
        );
      }
      throw StateError(_friendly(e));
    }
    final previous = (_db.sessionEmail ?? '').toLowerCase();
    if (previous.isNotEmpty && previous != normalized) {
      _db.clearAll();
    }
    _db.sessionEmail = normalized;
    await _db.saveNow();
    SupabaseSession.reset();
    return true;
  }

  @override
  Future<void> signOut() async {
    SupabaseSession.reset();
    try {
      await _client.auth.signOut();
    } catch (_) {
      // Already signed out on the server: clear the local session anyway.
    }
    await _local.signOut();
  }

  @override
  Future<void> recoverPassword(String email) => requestOtp(email: email);

  String _friendly(AuthException e) {
    final message = e.message.toLowerCase();
    if (e.statusCode == '429' || message.contains('rate limit')) {
      return 'Too many codes requested. Wait a minute and try again.';
    }
    if (message.contains('signups not allowed')) {
      return 'New sign-ups are disabled for this workspace.';
    }
    return e.message.isEmpty
        ? 'We could not reach the sign-in service.'
        : e.message;
  }
}
