import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../backup/data/google_auth.dart';
import 'account_repo.dart';
import 'accounts_repo.dart';

/// False unless `main()` initialised Supabase (both dart-defines present).
/// Overridden there. Groups and the account tile hide when this is false.
final supabaseEnabledProvider = Provider<bool>((_) => false);

/// Null when Supabase is not configured. Never touch `Supabase.instance`
/// directly: it throws if `initialize` was skipped.
final supabaseClientProvider = Provider<SupabaseClient?>((ref) {
  if (!ref.watch(supabaseEnabledProvider)) return null;
  return Supabase.instance.client;
});

/// The current session, or null when signed out / not configured. A failed
/// token refresh arrives here as null too.
///
/// Every event is also handed to [AccountsRepo.onAuthEvent], which keeps each
/// remembered account's rotating refresh token current. The shell listens to
/// this provider for the app's lifetime, so no event is missed.
///
/// When the user changes between two live sessions (switching account, or
/// "+ Add account" while signed in) a null is yielded in between. The shell's
/// post-sign-in hook fires on null → session, so the new account pulls and
/// drains exactly as after a fresh sign-in.
final authSessionProvider = StreamProvider<Session?>((ref) async* {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) {
    yield null;
    return;
  }
  final accounts = ref.read(accountsRepoProvider);
  var last = client.auth.currentSession;
  if (last != null) {
    // ignore: discarded_futures
    accounts?.onAuthEvent(AuthChangeEvent.initialSession, last);
  }
  yield last;
  await for (final e in client.auth.onAuthStateChange) {
    // ignore: discarded_futures
    accounts?.onAuthEvent(e.event, e.session, reason: e.signOutReason);
    final next = e.session;
    if (last != null && next != null && last.user.id != next.user.id) {
      yield null;
    }
    last = next;
    yield next;
  }
});

final isSignedInProvider = Provider<bool>(
  (ref) => ref.watch(authSessionProvider).valueOrNull != null,
);

/// Null when Supabase is not configured.
final accountRepoProvider = Provider<AccountRepo?>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return null;
  return AccountRepo(
    auth: client.auth,
    profiles: SupabaseProfileStore(client),
    deleter: EdgeFunctionAccountDeleter(client),
    google: ref.watch(googleIdentityProvider),
  );
});

/// On-device secure storage for remembered sessions. Overridable in tests.
final secureKeyValueProvider = Provider<SecureKeyValue>(
  (_) => FlutterSecureKeyValue(),
);

/// Remembered accounts and switching. Null when Supabase is not configured.
final accountsRepoProvider = Provider<AccountsRepo?>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return null;
  final repo = AccountsRepo(
    storage: ref.watch(secureKeyValueProvider),
    auth: client.auth,
  );
  ref.onDispose(repo.dispose);
  return repo;
});

/// The remembered list for the Accounts section in Settings.
final rememberedAccountsProvider = StreamProvider<AccountsState>((ref) {
  final repo = ref.watch(accountsRepoProvider);
  if (repo == null) return Stream.value(AccountsState.empty);
  return repo.watch();
});
