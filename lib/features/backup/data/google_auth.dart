import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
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
/// only, and scopes/access tokens come from `authorizationClient`.
///
/// **Nothing here runs at launch.** `attemptLightweightAuthentication` is not
/// used anywhere: on Android it is not silent (it falls through to the account
/// chooser), which is what put a Google prompt on every cold start. Every call
/// that can show UI is behind a tap; [driveHeaders] with `interactive: false`
/// only asks Play Services whether a token already exists, and never shows UI.
/// `test/no_launch_auth_test.dart` fails the build if that call comes back.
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

  /// Test hook: forget that `initialize` ran.
  @visibleForTesting
  static void resetForTest() => _init = null;

  /// Interactive sign-in (shows the account chooser). Returns null if the user
  /// cancelled. Every other failure, including the native ones that surface as
  /// a [PlatformException], becomes a [GoogleSignInFailure] with text that is
  /// safe to show, and is logged.
  Future<GoogleSignInAccount?> signIn() async {
    try {
      await ensureInitialized();
      return await _gs.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      debugPrint('[google_auth] signIn ${e.code}: ${e.description}');
      throw GoogleSignInFailure(_translate(e));
    } on PlatformException catch (e) {
      if (_isCancel(e)) return null;
      debugPrint('[google_auth] signIn platform ${e.code}: ${e.message}');
      throw GoogleSignInFailure(_platformText(e));
    } catch (e) {
      debugPrint('[google_auth] signIn unexpected: $e');
      throw GoogleSignInFailure("Google sign-in failed. Try again.");
    }
  }

  /// The ID token for `supabase.auth.signInWithIdToken`.
  String? idToken(GoogleSignInAccount account) =>
      account.authentication.idToken;

  /// Asks for the Drive appData scope, showing Google's consent UI if needed.
  /// Call from a tap handler only. True when granted, false when cancelled.
  Future<bool> authorizeDrive() async {
    final headers = await driveHeaders(interactive: true);
    return headers != null;
  }

  /// Drive auth headers for the signed-in Google account.
  ///
  /// With [interactive] false this asks Play Services for an existing grant and
  /// returns null when there is none (revoked, never granted, or Google needs
  /// the user). It never shows UI and never throws for auth reasons, so a
  /// background backup can call it. A network failure rethrows as
  /// [SocketException] so the caller can tell "offline" from "reconnect".
  ///
  /// With [interactive] true it may show the consent UI: tap handlers only.
  /// Returns null if the user cancelled.
  Future<Map<String, String>?> driveHeaders({bool interactive = false}) async {
    try {
      await ensureInitialized();
      return await _gs.authorizationClient
          .authorizationHeaders(driveScopes, promptIfNecessary: interactive);
    } on GoogleSignInException catch (e) {
      debugPrint(
          '[google_auth] drive(interactive=$interactive) ${e.code}: ${e.description}');
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      if (_looksOffline(e.description)) {
        throw SocketException(e.description ?? 'offline');
      }
      if (!interactive) return null;
      throw GoogleSignInFailure(_translate(e));
    } on PlatformException catch (e) {
      debugPrint('[google_auth] drive platform ${e.code}: ${e.message}');
      if (_isCancel(e)) return null;
      if (_looksOffline(e.message)) throw SocketException(e.message ?? 'offline');
      if (!interactive) return null;
      throw GoogleSignInFailure(_platformText(e));
    } on SocketException {
      rethrow;
    } catch (e) {
      debugPrint('[google_auth] drive unexpected: $e');
      if (!interactive) return null;
      throw GoogleSignInFailure('Google Drive access failed. Try again.');
    }
  }

  Future<void> signOut() async {
    try {
      await ensureInitialized();
      await _gs.signOut();
    } catch (e) {
      // Disconnecting must always succeed locally.
      debugPrint('[google_auth] signOut failed: $e');
    }
  }

  static bool _isCancel(PlatformException e) {
    final c = e.code.toLowerCase();
    return c.contains('cancel');
  }

  static bool _looksOffline(String? text) {
    final d = text?.toLowerCase() ?? '';
    return d.contains('network') || d.contains('unable to resolve host');
  }

  String _platformText(PlatformException e) {
    if (_looksOffline(e.message)) {
      return 'Network error. Check your internet connection.';
    }
    return 'Google sign-in failed. Try again.';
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
        if (_looksOffline(d)) {
          return 'Network error. Check your internet connection.';
        }
        return 'Sign-in failed${d == null ? '' : ': $d'}';
    }
  }
}

final googleIdentityProvider =
    Provider<GoogleIdentity>((_) => GoogleIdentity());

/// The Google account Drive backup runs as. Remembered, not re-asked.
@immutable
class GoogleLink {
  const GoogleLink({required this.email, this.displayName});
  final String email;
  final String? displayName;

  @override
  bool operator ==(Object other) =>
      other is GoogleLink &&
      other.email == email &&
      other.displayName == displayName;

  @override
  int get hashCode => Object.hash(email, displayName);
}

/// How Drive backup stands. [needsReconnect] is the one-tap state: backup was
/// on, but Google no longer vouches for it (access revoked, or a backup set up
/// before the account was remembered).
enum DriveStatus { off, connected, needsReconnect }

/// True once a background Drive call found no usable grant. In memory only: the
/// next successful call clears it, and a relaunch simply finds out again.
final driveReconnectFlagProvider = StateProvider<bool>((_) => false);

final driveStatusProvider = Provider<DriveStatus>((ref) {
  final prefs = ref.watch(backupPrefsProvider);
  if (prefs.googleEmail == null) {
    // Backup was on before the account was remembered (pre-2.1): one tap.
    return prefs.enabled ? DriveStatus.needsReconnect : DriveStatus.off;
  }
  return ref.watch(driveReconnectFlagProvider)
      ? DriveStatus.needsReconnect
      : DriveStatus.connected;
});

/// Drive's link to Google. Non-null when the account is remembered, which is
/// decided from preferences alone: building this never touches Google. It is
/// independent of the auto-backup switch (`enabled`), which can be off while
/// the account stays connected.
class GoogleAuthNotifier extends Notifier<GoogleLink?> {
  @override
  GoogleLink? build() {
    final email = ref.watch(backupPrefsProvider.select((p) => p.googleEmail));
    if (email == null) return null;
    return GoogleLink(email: email, displayName: _name);
  }

  String? _name;

  /// Remembers a Drive grant that already happened, e.g. in the sign-in drawer.
  Future<void> link(String email, {String? displayName}) async {
    _name = displayName;
    // Everything is read up front: saving the email rebuilds this notifier, and
    // a `ref.read` after that point is refused.
    final prefs = ref.read(backupPrefsProvider.notifier);
    final flag = ref.read(driveReconnectFlagProvider.notifier);
    final names = ref.read(displayNameProvider.notifier);
    await prefs.setDriveConnected(email);
    flag.state = false;
    if (displayName != null) {
      // ignore: discarded_futures
      names.setFromGoogle(displayName);
    }
  }

  /// Interactive: connects (or reconnects) Drive. Tap handlers only.
  ///
  /// With the account already remembered this is scope-only (Google's consent,
  /// no account chooser from us). Otherwise it signs in first. Returns the link,
  /// or null if the user cancelled.
  Future<GoogleLink?> connect() async {
    final identity = ref.read(googleIdentityProvider);
    var email = ref.read(backupPrefsProvider).googleEmail;
    String? name;
    if (email == null) {
      final acc = await identity.signIn();
      if (acc == null) return null;
      email = acc.email;
      name = acc.displayName;
    }
    if (!await identity.authorizeDrive()) return null;
    await link(email, displayName: name);
    return state;
  }

  /// Headers for a Drive call. Never shows UI: with no usable grant it flags
  /// "Reconnect" and throws [DriveAuthRequired].
  Future<Map<String, String>> driveHeaders() async {
    if (state == null) throw const DriveAuthRequired();
    final h = await ref.read(googleIdentityProvider).driveHeaders();
    if (h == null) {
      ref.read(driveReconnectFlagProvider.notifier).state = true;
      throw const DriveAuthRequired();
    }
    final flag = ref.read(driveReconnectFlagProvider.notifier);
    if (flag.state) flag.state = false;
    return h;
  }

  /// Disconnects Drive: backup off, account forgotten. Never throws.
  Future<void> disconnect() async {
    final identity = ref.read(googleIdentityProvider);
    final flag = ref.read(driveReconnectFlagProvider.notifier);
    final prefs = ref.read(backupPrefsProvider.notifier);
    try {
      await identity.signOut();
    } finally {
      flag.state = false;
      await prefs.clearDrive();
    }
  }
}

final googleAuthProvider =
    NotifierProvider<GoogleAuthNotifier, GoogleLink?>(GoogleAuthNotifier.new);
