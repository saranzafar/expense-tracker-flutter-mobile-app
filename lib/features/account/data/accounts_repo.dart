import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'account_repo.dart';

/// The three calls the store needs from secure storage. Behind an interface so
/// tests run without the platform channel.
abstract interface class SecureKeyValue {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Android Keystore-backed storage (flutter_secure_storage). The refresh
/// tokens are credentials: they never go to SharedPreferences or a backup.
class FlutterSecureKeyValue implements SecureKeyValue {
  FlutterSecureKeyValue([FlutterSecureStorage? storage])
    : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;

  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

/// One remembered sign-in on this device.
@immutable
class RememberedAccount {
  const RememberedAccount({
    required this.userId,
    required this.email,
    required this.displayName,
    required this.provider,
    required this.refreshToken,
    this.needsReauth = false,
  });

  final String userId;
  final String email;
  final String displayName;

  /// Supabase's `app_metadata.provider`: `google` or `email`.
  final String provider;
  final String refreshToken;

  /// The stored refresh token was rejected (expired, revoked, or used
  /// elsewhere). The row stays listed as "Sign in again".
  final bool needsReauth;

  factory RememberedAccount.fromSession(Session s) {
    final u = s.user;
    final email = u.email ?? '';
    final meta = u.userMetadata ?? const {};
    String? pick(String k) {
      final v = meta[k];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    final name =
        pick('full_name') ??
        pick('name') ??
        (email.contains('@') ? email.split('@').first : 'Account');
    final provider = u.appMetadata['provider'];
    return RememberedAccount(
      userId: u.id,
      email: email,
      displayName: name,
      provider: provider is String ? provider : 'email',
      refreshToken: s.refreshToken ?? '',
    );
  }

  RememberedAccount copyWith({String? refreshToken, bool? needsReauth}) =>
      RememberedAccount(
        userId: userId,
        email: email,
        displayName: displayName,
        provider: provider,
        refreshToken: refreshToken ?? this.refreshToken,
        needsReauth: needsReauth ?? this.needsReauth,
      );

  Map<String, Object?> toJson() => {
    'userId': userId,
    'email': email,
    'displayName': displayName,
    'provider': provider,
    'refreshToken': refreshToken,
    'needsReauth': needsReauth,
  };

  static RememberedAccount? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['userId'];
    if (id is! String || id.isEmpty) return null;
    return RememberedAccount(
      userId: id,
      email: j['email'] as String? ?? '',
      displayName: j['displayName'] as String? ?? '',
      provider: j['provider'] as String? ?? 'email',
      refreshToken: j['refreshToken'] as String? ?? '',
      needsReauth: j['needsReauth'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RememberedAccount &&
      other.userId == userId &&
      other.email == email &&
      other.displayName == displayName &&
      other.provider == provider &&
      other.refreshToken == refreshToken &&
      other.needsReauth == needsReauth;

  @override
  int get hashCode => Object.hash(
    userId,
    email,
    displayName,
    provider,
    refreshToken,
    needsReauth,
  );
}

/// The remembered list, in the order accounts were first added, plus which
/// one holds the live Supabase session (null when signed out).
@immutable
class AccountsState {
  const AccountsState({this.accounts = const [], this.activeUserId});
  static const empty = AccountsState();

  final List<RememberedAccount> accounts;
  final String? activeUserId;

  RememberedAccount? byId(String id) {
    for (final a in accounts) {
      if (a.userId == id) return a;
    }
    return null;
  }

  RememberedAccount? get active =>
      activeUserId == null ? null : byId(activeUserId!);

  @override
  bool operator ==(Object other) =>
      other is AccountsState &&
      other.activeUserId == activeUserId &&
      listEquals(other.accounts, accounts);

  @override
  int get hashCode => Object.hash(activeUserId, Object.hashAll(accounts));
}

/// Multiple remembered sign-ins: "attach multiple accounts" means switching
/// between the user's own accounts on one device, never two live at once.
///
/// Every account's latest refresh token is kept in secure storage. Supabase
/// rotates refresh tokens, so [onAuthEvent] must see every auth event (it is
/// fed from `authSessionProvider`): a stale token, replayed later, is rejected
/// and can revoke the whole session family.
///
/// Switching is `auth.setSession(refreshToken)`. The outbox is already
/// per-user (`PendingOps.userId`), so the previous account's queued ops stay
/// parked until it is active again.
class AccountsRepo {
  AccountsRepo({required SecureKeyValue storage, required GoTrueClient auth})
    : _storage = storage,
      _auth = auth;

  final SecureKeyValue _storage;
  final GoTrueClient _auth;

  static const storageKey = 'accounts.v1';

  AccountsState _state = AccountsState.empty;
  Future<void>? _loading;
  Future<void> _tail = Future.value();
  final _changes = StreamController<AccountsState>.broadcast();

  AccountsState get state => _state;

  /// Awaited before the client's session is changed (switch, sign-out), so
  /// work bound to the outgoing account finishes first. Set by the group
  /// sync service to its `quiesce`. Errors are ignored.
  Future<void> Function()? beforeSessionChange;

  Future<void> _quiesce() async {
    try {
      await beforeSessionChange?.call();
    } catch (_) {}
  }

  /// The current list, then every change.
  Stream<AccountsState> watch() async* {
    await _ensureLoaded();
    yield _state;
    yield* _changes.stream;
  }

  Future<AccountsState> load() async {
    await _ensureLoaded();
    return _state;
  }

  /// The stored value could not be read or parsed. The next write must go
  /// through even if the in-memory state looks unchanged.
  bool _storeBroken = false;

  /// Drops an unreadable value so the next write starts clean. Never throws.
  Future<void> _discardStore() async {
    _storeBroken = true;
    try {
      await _storage.delete(storageKey);
    } catch (e) {
      debugPrint('[accounts] could not clear the store: ${e.runtimeType}');
    }
  }

  Future<void> _ensureLoaded() => _loading ??= () async {
    try {
      final raw = await _storage.read(storageKey);
      if (raw == null) return;
      final j = jsonDecode(raw);
      if (j is! Map) {
        debugPrint('[accounts] the store was not a map; starting empty');
        await _discardStore();
        return;
      }
      final list = [
        for (final a in (j['accounts'] as List? ?? const []))
          ?RememberedAccount.fromJson(a),
      ];
      final active = j['active'];
      // A merged event may already have landed before the read finished;
      // keep it on top of what was stored.
      final merged = [...list];
      for (final a in _state.accounts) {
        merged.removeWhere((b) => b.userId == a.userId);
        merged.add(a);
      }
      _state = AccountsState(
        accounts: merged,
        activeUserId: _state.activeUserId ?? (active is String ? active : null),
      );
    } catch (e) {
      // Unreadable (keystore reset after a restore, corrupt JSON): start
      // empty rather than block sign-in. The live session re-adds itself.
      // Type only: a FormatException quotes the source around the bad
      // offset, and the source holds refresh tokens.
      debugPrint('[accounts] could not read the store: ${e.runtimeType}');
      await _discardStore();
    }
  }();

  /// Serialises every mutation: auth events and user actions can interleave.
  Future<T> _locked<T>(Future<T> Function() body) {
    final next = _tail.then((_) async {
      await _ensureLoaded();
      return body();
    });
    _tail = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<void> _set(AccountsState s) async {
    if (s == _state && !_storeBroken) return;
    final changed = s != _state;
    _state = s;
    if (changed && !_changes.isClosed) _changes.add(s);
    final payload = jsonEncode({
      'active': s.activeUserId,
      'accounts': [for (final a in s.accounts) a.toJson()],
    });
    try {
      await _storage.write(storageKey, payload);
      _storeBroken = false;
    } catch (e) {
      debugPrint('[accounts] could not write the store: ${e.runtimeType}');
      // A store that cannot be decrypted can fail writes too: clear it once
      // and retry, so the live account is remembered again.
      await _discardStore();
      try {
        await _storage.write(storageKey, payload);
        _storeBroken = false;
      } catch (_) {}
    }
  }

  AccountsState _upsert(
    AccountsState s,
    RememberedAccount a, {
    required bool activate,
  }) {
    final i = s.accounts.indexWhere((b) => b.userId == a.userId);
    final list = [...s.accounts];
    if (i < 0) {
      list.add(a);
    } else {
      list[i] = a;
    }
    return AccountsState(
      accounts: list,
      activeUserId: activate ? a.userId : s.activeUserId,
    );
  }

  /// Feed every Supabase auth event here, in order.
  ///
  /// Events can arrive after the session has moved on (a switch, a restore),
  /// so each one is checked against the client's *current* session rather
  /// than trusted as-is.
  Future<void> onAuthEvent(
    AuthChangeEvent event,
    Session? session, {
    SignOutReason? reason,
  }) => _locked(() async {
    final live = _auth.currentSession;
    if (session != null) {
      if (live != null && live.user.id == session.user.id) {
        // The live session carries the newest rotated token.
        final a = RememberedAccount.fromSession(live);
        if (a.refreshToken.isEmpty) return;
        await _set(_upsert(_state, a, activate: true));
      } else if (_state.byId(session.user.id) == null) {
        // A stale event for an account we never stored: remember it, but
        // the stored token of a known account is never replaced by an
        // older event's.
        final a = RememberedAccount.fromSession(session);
        if (a.refreshToken.isNotEmpty) {
          await _set(_upsert(_state, a, activate: false));
        }
      }
      return;
    }
    // A null session while the client holds one is stale (e.g. the
    // sign-out a failed switch caused, already undone by _restore).
    if (live != null) return;
    final active = _state.active;
    if (active == null) return;
    if (event == AuthChangeEvent.signedOut &&
        reason == SignOutReason.userInitiated) {
      // Sign out removes the current account from the list.
      await _set(
        AccountsState(
          accounts: [
            for (final a in _state.accounts)
              if (a.userId != active.userId) a,
          ],
        ),
      );
      return;
    }
    // Anything else is involuntary: the refresh token was rejected.
    final expired = event == AuthChangeEvent.signedOut;
    await _set(
      AccountsState(
        accounts: [
          for (final a in _state.accounts)
            a.userId == active.userId && expired
                ? a.copyWith(needsReauth: true)
                : a,
        ],
      ),
    );
  });

  /// Makes [userId] the signed-in account. Throws [AccountException] when it
  /// can't; a rejected token marks the account "Sign in again" and the
  /// previous account stays (or is put back) signed in.
  Future<RememberedAccount> switchTo(String userId) => _locked(() async {
    final target = _state.byId(userId);
    if (target == null) {
      throw const AccountException('That account is no longer on this device.');
    }
    final current = _auth.currentSession;
    if (current?.user.id == userId) return target;
    if (target.needsReauth || target.refreshToken.isEmpty) {
      throw const AccountException('Sign in again to use this account.');
    }
    // Keep the outgoing account's newest token, belt and braces: the
    // event stream should already have delivered it.
    var s = _state;
    if (current != null && (current.refreshToken ?? '').isNotEmpty) {
      s = _upsert(s, RememberedAccount.fromSession(current), activate: true);
    }
    final previous = s.active;
    await _set(s);
    await _quiesce();

    try {
      final res = await _auth.setSession(target.refreshToken);
      final session = res.session;
      // gotrue answers a reused token with the *current* session, so the
      // user id must be checked, not just the absence of an error.
      if (session == null || session.user.id != userId) {
        throw const AuthException(
          'refresh returned another user',
          code: 'refresh_token_already_used',
        );
      }
      final updated = RememberedAccount.fromSession(session);
      await _set(_upsert(_state, updated, activate: true));
      return updated;
    } on AuthRetryableFetchException {
      await _restore(previous);
      throw const AccountException(
        'Network error. Check your connection and try again.',
      );
    } on SocketException {
      await _restore(previous);
      throw const AccountException(
        'Network error. Check your connection and try again.',
      );
    } on TimeoutException {
      await _restore(previous);
      throw const AccountException('The request timed out. Try again.');
    } on AuthException {
      await _set(
        AccountsState(
          accounts: [
            for (final a in _state.accounts)
              a.userId == userId ? a.copyWith(needsReauth: true) : a,
          ],
          activeUserId: _state.activeUserId,
        ),
      );
      await _restore(previous);
      throw AccountException(
        'Sign in again to use ${target.email.isEmpty ? 'this account' : target.email}.',
      );
    }
  });

  /// A failed refresh signs the client out (gotrue drops the session on a
  /// non-retryable error). Put the previous account back.
  Future<void> _restore(RememberedAccount? previous) async {
    if (previous == null) {
      if (_auth.currentSession == null && _state.activeUserId != null) {
        await _set(AccountsState(accounts: _state.accounts));
      }
      return;
    }
    if (_auth.currentSession?.user.id == previous.userId) {
      if (_state.activeUserId != previous.userId) {
        await _set(
          AccountsState(
            accounts: _state.accounts,
            activeUserId: previous.userId,
          ),
        );
      }
      return;
    }
    try {
      final latest = _state.byId(previous.userId) ?? previous;
      final res = await _auth.setSession(latest.refreshToken);
      final session = res.session;
      if (session != null) {
        await _set(
          _upsert(
            _state,
            RememberedAccount.fromSession(session),
            activate: true,
          ),
        );
        return;
      }
    } on AuthRetryableFetchException {
      await _leaveSwitchable();
      return;
    } on SocketException {
      await _leaveSwitchable();
      return;
    } on TimeoutException {
      await _leaveSwitchable();
      return;
    } on AuthException catch (e) {
      debugPrint('[accounts] previous account rejected: ${e.code}');
    } catch (e) {
      // Not a verdict on the token: keep it switchable so a tap retries.
      debugPrint(
        '[accounts] could not restore the previous account: ${e.runtimeType}',
      );
      await _leaveSwitchable();
      return;
    }
    await _set(
      AccountsState(
        accounts: [
          for (final a in _state.accounts)
            a.userId == previous.userId ? a.copyWith(needsReauth: true) : a,
        ],
      ),
    );
  }

  /// A transient failure says nothing about the token: nobody is signed in,
  /// but every account stays switchable, so a later tap retries.
  Future<void> _leaveSwitchable() async {
    if (_auth.currentSession != null) return;
    await _set(AccountsState(accounts: _state.accounts));
  }

  /// Runs [signOut] (the caller's Supabase sign-out or account deletion) and,
  /// if it succeeds, forgets the account that was active. A failure leaves
  /// the list as it was.
  Future<void> signOutCurrent(Future<void> Function() signOut) =>
      _locked(() async {
        final active = _state.activeUserId ?? _auth.currentSession?.user.id;
        await _quiesce();
        await signOut();
        await _set(
          AccountsState(
            accounts: [
              for (final a in _state.accounts)
                if (a.userId != active) a,
            ],
          ),
        );
      });

  /// Removes a signed-out account from this device. The active account goes
  /// through [signOutCurrent] instead.
  Future<void> forget(String userId) => _locked(() async {
    if (userId == _state.activeUserId) {
      throw const AccountException('Sign out of this account first.');
    }
    await _set(
      AccountsState(
        accounts: [
          for (final a in _state.accounts)
            if (a.userId != userId) a,
        ],
        activeUserId: _state.activeUserId,
      ),
    );
  });

  void dispose() => _changes.close();
}
