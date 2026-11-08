import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../backup/data/google_auth.dart';
import 'account_repo.dart';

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
final authSessionProvider = StreamProvider<Session?>((ref) async* {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) {
    yield null;
    return;
  }
  yield client.auth.currentSession;
  await for (final e in client.auth.onAuthStateChange) {
    yield e.session;
  }
});

final isSignedInProvider = Provider<bool>(
    (ref) => ref.watch(authSessionProvider).valueOrNull != null);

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
