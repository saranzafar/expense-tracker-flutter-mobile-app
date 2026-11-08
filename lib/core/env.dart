/// Build-time configuration, injected with `--dart-define-from-file=env/dev.json`
/// (see SETUP.md § 5). Every value is empty when the define is absent, and the
/// app must then behave exactly as it did before accounts existed.
abstract final class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// The *web* OAuth client id. google_sign_in v7 on Android needs it both for
  /// the ID token Supabase verifies and, in practice, to initialise at all.
  static const googleServerClientId =
      String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

  /// Groups needs both Supabase values. Missing either hides Groups entirely.
  static const supabaseConfigured =
      supabaseUrl != '' && supabaseAnonKey != '';
}
