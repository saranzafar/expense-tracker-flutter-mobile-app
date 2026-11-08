import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;

import '../../../core/env.dart';
import '../../../data/settings_repo.dart';
import 'backup_prefs.dart';

class GoogleSignInFailure implements Exception {
  final String message;
  GoogleSignInFailure(this.message);
  @override
  String toString() => message;
}

/// Thrown by Drive calls when the Drive scope isn't granted (or its token has
/// lapsed) and nobody is around to approve it. Interactive paths ask for the
/// scope instead of throwing.
class DriveAuthRequired implements Exception {
  const DriveAuthRequired();
  @override
  String toString() => 'Google Drive access needs to be re-approved.';
}

/// The one Google identity layer. Two consumers sit on top of it:
///
/// * Supabase takes an **ID token** ([idToken]) from [signIn].
/// * Drive backup takes **auth headers** ([driveHeaders]) for the appData scope.
///
/// In google_sign_in v7 the two are separate steps: identity yields an ID token
/// only, and scopes/access tokens come from `authorizationClient`. Neither
/// consumer implies the other, so signing in for Groups does not grant Drive
/// and connecting backup does not create a Supabase session.
class GoogleIdentity {
  GoogleIdentity([GoogleSignIn? instance])
      : _gs = instance ?? GoogleSignIn.instance;
  final GoogleSignIn _gs;

  static const driveScopes = [drive.DriveApi.driveAppdataScope];

  static Future<void>? _init;

  /// `initialize` may only run once. A failed attempt is forgotten so a later
  /// call can retry.
  Future<void> ensureInitialized() => _init ??= _gs
          .initialize(
        serverClientId:
            Env.googleServerClientId.isEmpty ? null : Env.googleServerClientId,
      )
          .catchError((Object e) {
        _init = null;
        throw e;
      });

  /// Interactive sign-in. Throws [GoogleSignInFailure] with a readable message;
  /// returns null if the user cancelled.
  Future<GoogleSignInAccount?> signIn() async {
    try {
      await ensureInitialized();
      return await _gs.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      debugPrint('[google_auth] ${e.code}: ${e.description}');
      throw GoogleSignInFailure(_translate(e));
    } catch (e) {
      debugPrint('[google_auth] unexpected: $e');
      throw GoogleSignInFailure(e.toString());
    }
  }

  /// Silent sign-in; null when there is nothing to restore. Never prompts.
  Future<GoogleSignInAccount?> silent() async {
    try {
      await ensureInitialized();
      return await _gs.attemptLightweightAuthentication();
    } catch (_) {
      return null; // offline, revoked, or no previous account
    }
  }

  /// The ID token for `supabase.auth.signInWithIdToken`.
  String? idToken(GoogleSignInAccount account) =>
      account.authentication.idToken;

  /// Drive auth headers for [account].
  ///
  /// With [interactive] false this only returns headers when the scope is
  /// already granted, and returns null otherwise. With true it may show the
  /// consent UI, so call it from a tap handler.
  Future<Map<String, String>?> driveHeaders(
    GoogleSignInAccount account, {
    bool interactive = false,
  }) async {
    try {
      return await account.authorizationClient
          .authorizationHeaders(driveScopes, promptIfNecessary: interactive);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw GoogleSignInFailure(_translate(e));
    }
  }

  Future<void> signOut() async {
    await ensureInitialized();
    await _gs.signOut();
  }

  String _translate(GoogleSignInException e) {
    switch (e.code) {
      case GoogleSignInExceptionCode.clientConfigurationError:
        // Deliberately doesn't say "debug": a release build signed with a
        // regenerated keystore hits this too, and naming the wrong keystore
        // sends you to the wrong fingerprint.
        return 'Sign-in not configured. The signing key of this build, or the '
            'server client id, is not registered in Google Cloud Console. '
            'See SETUP.md § 4.';
      case GoogleSignInExceptionCode.providerConfigurationError:
        return 'Google Play Services is missing or outdated on this device.';
      case GoogleSignInExceptionCode.interrupted:
        return 'Sign-in was interrupted. Try again.';
      case GoogleSignInExceptionCode.uiUnavailable:
        return "Google sign-in can't show right now. Try again.";
      case GoogleSignInExceptionCode.canceled:
        return 'Sign-in cancelled.';
      default:
        final d = e.description;
        // Network failures surface as unknownError with platform text.
        if (d != null && d.toLowerCase().contains('network')) {
          return 'Network error. Check your internet connection.';
        }
        return 'Sign-in failed${d == null ? '' : ': $d'}';
    }
  }
}

final googleIdentityProvider =
    Provider<GoogleIdentity>((_) => GoogleIdentity());

/// The Google account Drive backup runs as. Null unless the user opted in to
/// backup: silent sign-in happens ONLY when `backupPrefs.enabled`.
class GoogleAuthNotifier extends Notifier<GoogleSignInAccount?> {
  @override
  GoogleSignInAccount? build() {
    // Offline-first: never attempt a silent sign-in unless the user opted in.
    final enabled = ref.watch(backupPrefsProvider.select((p) => p.enabled));
    if (enabled) {
      // ignore: discarded_futures
      _silent();
    }
    return null;
  }

  Future<void> _silent() async {
    final acc = await ref.read(googleIdentityProvider).silent();
    if (acc != null) {
      state = acc;
      // ignore: discarded_futures
      ref.read(displayNameProvider.notifier).setFromGoogle(acc.displayName);
    }
  }

  /// Interactive: signs in, then asks for the Drive scope in the same gesture.
  /// Returns null if the user cancelled either step.
  Future<GoogleSignInAccount?> signIn() async {
    final identity = ref.read(googleIdentityProvider);
    final acc = await identity.signIn();
    if (acc == null) return null;
    final headers = await identity.driveHeaders(acc, interactive: true);
    if (headers == null) return null;
    state = acc;
    // ignore: discarded_futures
    ref.read(displayNameProvider.notifier).setFromGoogle(acc.displayName);
    return acc;
  }

  /// Headers for a Drive call. Silent: throws [DriveAuthRequired] rather than
  /// popping consent UI from a background backup.
  Future<Map<String, String>> driveHeaders() async {
    final acc = state;
    if (acc == null) throw const DriveAuthRequired();
    final h = await ref.read(googleIdentityProvider).driveHeaders(acc);
    if (h == null) throw const DriveAuthRequired();
    return h;
  }

  Future<void> signOut() async {
    try {
      await ref.read(googleIdentityProvider).signOut();
    } finally {
      state = null;
    }
  }
}

final googleAuthProvider =
    NotifierProvider<GoogleAuthNotifier, GoogleSignInAccount?>(
        GoogleAuthNotifier.new);
