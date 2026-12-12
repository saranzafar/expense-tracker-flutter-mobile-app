import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../backup/data/google_auth.dart';

/// A sign-in failure with text that is safe to show inline in the sheet.
class AccountException implements Exception {
  const AccountException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Where the `profiles` row goes. Behind an interface so [AccountRepo] can be
/// tested without a Postgres.
abstract interface class ProfileStore {
  /// Creates the row if it doesn't exist. Must NOT overwrite an existing one:
  /// the display name is editable later and a re-login must not undo that.
  Future<void> createIfMissing({
    required String userId,
    required String displayName,
  });
}

class SupabaseProfileStore implements ProfileStore {
  SupabaseProfileStore(this._client);
  final SupabaseClient _client;

  @override
  Future<void> createIfMissing({
    required String userId,
    required String displayName,
  }) async {
    await _client
        .from('profiles')
        .upsert(
          {'id': userId, 'display_name': displayName},
          onConflict: 'id',
          ignoreDuplicates: true,
        );
  }
}

/// Server-side account removal. Behind an interface for the same reason as
/// [ProfileStore].
abstract interface class AccountDeleter {
  /// Deletes the caller's server data and auth user. Throws on failure.
  Future<void> deleteMyAccount();
}

/// Calls the `delete-account` Edge Function, which verifies the caller's JWT,
/// runs `delete_my_account()` and removes the auth user with the service role.
class EdgeFunctionAccountDeleter implements AccountDeleter {
  EdgeFunctionAccountDeleter(this._client);
  final SupabaseClient _client;

  @override
  Future<void> deleteMyAccount() async {
    // invoke() throws FunctionException on non-2xx responses.
    await _client.functions.invoke('delete-account');
  }
}

/// Sign-in for Groups. The Supabase session is the app's only sign-in.
/// Drive is a permission asked for once on top of it, only when the caller
/// passes `alsoDrive` (the sign-in drawer's opt-in box). [signOut] leaves the
/// Google/Drive connection alone.
class AccountRepo {
  AccountRepo({
    required GoTrueClient auth,
    required ProfileStore profiles,
    required GoogleIdentity google,
    AccountDeleter? deleter,
  }) : _auth = auth,
       _profiles = profiles,
       _google = google,
       _deleter = deleter;

  final GoTrueClient _auth;
  final ProfileStore _profiles;
  final GoogleIdentity _google;
  final AccountDeleter? _deleter;

  static final _emailRe = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final _codeRe = RegExp(r'^\d{6}$');

  static String normalizeEmail(String raw) => raw.trim().toLowerCase();
  static bool isValidEmail(String raw) =>
      _emailRe.hasMatch(normalizeEmail(raw));
  static bool isValidCode(String raw) => _codeRe.hasMatch(raw);

  /// Returns false if the user dismissed the Google picker.
  ///
  /// With [alsoDrive] the Drive appData scope is requested in the same gesture,
  /// after the account is chosen and before the session is created. A refused
  /// or failed Drive grant never fails the sign-in: Groups still unlocks, and
  /// [onDriveConnected] simply is not called (Backup offers "Connect" later).
  Future<bool> signInWithGoogle({
    bool alsoDrive = false,
    void Function(String email, String? displayName)? onDriveConnected,
  }) async {
    final account = await _guard(() => _google.signIn());
    if (account == null) return false;
    final idToken = _google.idToken(account);
    if (idToken == null) {
      throw const AccountException(
        'Google did not return an ID token. Check the server client id.',
      );
    }
    var driveGranted = false;
    if (alsoDrive) {
      try {
        driveGranted = await _google.authorizeDrive();
      } catch (e) {
        debugPrint('[account] Drive grant at sign-in failed: $e');
      }
    }
    final res = await _guard(
      () => _auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
      ),
    );
    await _ensureProfile(
      res.user,
      preferredName: account.displayName,
      email: account.email,
    );
    if (driveGranted) onDriveConnected?.call(account.email, account.displayName);
    return true;
  }

  Future<void> sendEmailCode(String email) async {
    if (!isValidEmail(email)) {
      throw const AccountException('Enter a valid email address.');
    }
    await _guard(
      () => _auth.signInWithOtp(
        email: normalizeEmail(email),
        shouldCreateUser: true,
      ),
    );
  }

  Future<void> verifyEmailCode(String email, String code) async {
    if (!isValidCode(code)) {
      throw const AccountException('Enter the 6-digit code.');
    }
    final res = await _guard(
      () => _auth.verifyOTP(
        email: normalizeEmail(email),
        token: code,
        type: OtpType.email,
      ),
    );
    if (res.session == null) {
      throw const AccountException(
        'That code did not work. Request a new one.',
      );
    }
    await _ensureProfile(res.user, email: normalizeEmail(email));
  }

  /// Ends the Supabase session only.
  ///
  /// gotrue drops the local session (and emits signedOut) *before* it calls
  /// the logout endpoint, then rethrows a network failure. By then the user is
  /// signed out on this device, so reporting an error would contradict the
  /// screen. Treat it as success; the refresh token is simply not revoked
  /// server-side and expires on its own.
  Future<void> signOut() => _guard(() async {
    try {
      await _auth.signOut();
    } on Object catch (e) {
      final network =
          e is AuthRetryableFetchException ||
          e is SocketException ||
          e is TimeoutException;
      if (network && _auth.currentSession == null) {
        debugPrint(
          '[account] signed out locally; server revoke failed: '
          '${e.runtimeType}',
        );
        return;
      }
      rethrow;
    }
  });

  /// Deletes the server account, then ends the session locally. Local data
  /// (records, backup, cached groups) is left untouched; the cached groups stay
  /// readable but nothing syncs without a session.
  Future<void> deleteAccount() async {
    final deleter = _deleter;
    if (deleter == null) {
      throw const AccountException('Account deletion is not available.');
    }
    try {
      await _guard(deleter.deleteMyAccount);
    } on FunctionException catch (e) {
      throw AccountException(
        e.status == 401
            ? 'Your session has expired. Sign in again, then retry.'
            : 'Could not delete the account. Try again.',
      );
    }
    try {
      // The user no longer exists server-side, so a global sign-out would 401.
      await _auth.signOut(scope: SignOutScope.local);
    } catch (e) {
      debugPrint('[account] local sign-out after delete failed: $e');
    }
  }

  Future<void> _ensureProfile(
    User? user, {
    String? preferredName,
    required String email,
  }) async {
    if (user == null) return;
    var name = (preferredName ?? '').trim();
    if (name.isEmpty) name = email.split('@').first;
    if (name.length > 60) name = name.substring(0, 60);
    if (name.isEmpty) name = 'Me';
    try {
      await _profiles.createIfMissing(userId: user.id, displayName: name);
    } catch (e) {
      // The session is valid; the row is retried on the next sign-in. Failing
      // the whole sign-in over it would strand a user who is actually in.
      debugPrint('[account] profile upsert failed: $e');
    }
  }

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on AccountException {
      rethrow;
    } on GoogleSignInFailure catch (e) {
      throw AccountException(e.message);
    } on AuthRetryableFetchException {
      throw const AccountException(
        'Network error. Check your connection and try again.',
      );
    } on AuthException catch (e) {
      throw AccountException(_authMessage(e));
    } on SocketException {
      throw const AccountException(
        'Network error. Check your connection and try again.',
      );
    } on TimeoutException {
      throw const AccountException('The request timed out. Try again.');
    } on PlatformException catch (e) {
      debugPrint('[account] platform error ${e.code}: ${e.message}');
      throw const AccountException('Something went wrong. Try again.');
    } on ClientException catch (e) {
      debugPrint('[account] http error: $e');
      throw const AccountException(
        'Network error. Check your connection and try again.',
      );
    }
  }

  String _authMessage(AuthException e) {
    switch (e.code) {
      case 'over_email_send_rate_limit':
      case 'over_request_rate_limit':
        return 'Too many requests. Wait a minute and try again.';
      case 'otp_expired':
        return 'That code has expired. Request a new one.';
      case 'invalid_credentials':
        return 'That code is not right.';
    }
    final m = e.message.toLowerCase();
    if (m.contains('expired') || m.contains('invalid')) {
      return 'That code is invalid or has expired.';
    }
    if (m.contains('rate limit') || e.statusCode == '429') {
      return 'Too many requests. Wait a minute and try again.';
    }
    return e.message;
  }
}
