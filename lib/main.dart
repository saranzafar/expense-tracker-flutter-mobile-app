import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/currency.dart';
import 'core/env.dart';
import 'features/account/data/account_providers.dart';
import 'features/backup/data/google_auth.dart';
import 'core/glass.dart';
import 'data/features.dart';
import 'data/providers.dart';
import 'data/settings_repo.dart';
import 'features/backup/data/backup_prefs.dart';
import 'features/reports/data/report_fonts.dart';
import 'features/notifications/data/reminder_prefs.dart';
import 'features/cat/data/cat_prefs.dart';
import 'features/diagnostics/data/app_logger.dart';
import 'features/diagnostics/data/diagnostics_prefs.dart';
import 'features/diagnostics/data/log_store.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // First, so an error while the database opens or Supabase starts is caught.
  final reportsEnabled = await DiagnosticsPrefsRepo().readEnabled();
  final logger = AppLogger(store: LogStore.standard(), enabled: reportsEnabled);
  installDiagnosticsHooks(logger);
  if (reportsEnabled) {
    logger.store!.purgeExpired();
  } else {
    logger.store!.clear();
  }
  // Draw behind the status and navigation bars; the palette supplies the
  // icon brightness for each theme (see AppPalette.overlayStyle).
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final settingsRepo = SettingsRepo();
  final backupRepo = BackupPrefsRepo();
  final themeMode = await settingsRepo.readThemeMode();
  final currency = await settingsRepo.readCurrency();
  final displayName = await settingsRepo.readDisplayName();
  final balanceHidden = await settingsRepo.readBalanceHidden();
  final backupPrefs = await backupRepo.read();
  final reminderPrefs = await ReminderPrefsRepo().read();
  final features = await FeaturesRepo().read();
  final catRepo = CatPrefsRepo();
  final catEnabled = await catRepo.readEnabled();
  final catSeed = await catRepo.readOrCreateSeed();
  final catLastSeen = await catRepo.readLastSeen();
  final catAbsenceHours = catLastSeen == null
      ? 0.0
      : DateTime.now().difference(catLastSeen).inMinutes / 60;
  await catRepo.writeLastSeen(DateTime.now());
  // Compiled before the first frame so the chrome never pops from flat blur to
  // refracted glass on launch. Failure is non-fatal; the blur path stands in.
  await LiquidGlassProgram.ensureLoaded();
  registerReportFontLicenses();

  // Accounts are optional. With either dart-define missing, Supabase is never
  // touched (its singleton throws if used uninitialised) and Groups is hidden.
  var supabaseReady = false;
  if (Env.supabaseConfigured) {
    try {
      await Supabase.initialize(
        url: Env.supabaseUrl,
        publishableKey: Env.supabaseAnonKey,
      );
      supabaseReady = true;
    } catch (e) {
      debugPrint('[main] Supabase.initialize failed: $e');
    }
  }
  // initialize() only configures the plugin; no account is requested here, so
  // this stays consistent with "silent sign-in only when backup is enabled".
  try {
    await GoogleIdentity().ensureInitialized();
  } catch (e) {
    debugPrint('[main] GoogleSignIn.initialize failed: $e');
  }

  runApp(
    ProviderScope(
      overrides: [
        appLoggerProvider.overrideWithValue(logger),
        errorReportsProvider.overrideWith(
          () => _PrefilledErrorReports(reportsEnabled),
        ),
        supabaseEnabledProvider.overrideWithValue(supabaseReady),
        opUserIdProvider.overrideWithValue(
          () => supabaseReady
              ? Supabase.instance.client.auth.currentUser?.id
              : null,
        ),
        themeModeProvider.overrideWith(() => _PrefilledThemeMode(themeMode)),
        currencyProvider.overrideWith(() => _PrefilledCurrency(currency)),
        displayNameProvider.overrideWith(
          () => _PrefilledDisplayName(displayName),
        ),
        balanceHiddenProvider.overrideWith(
          () => _PrefilledBalanceHidden(balanceHidden),
        ),
        backupPrefsProvider.overrideWith(
          () => _PrefilledBackupPrefs(backupPrefs),
        ),
        reminderPrefsProvider.overrideWith(
          () => _PrefilledReminderPrefs(reminderPrefs),
        ),
        featuresProvider.overrideWith(() => _PrefilledFeatures(features)),
        catEnabledProvider.overrideWith(() => _PrefilledCatEnabled(catEnabled)),
        catSeedProvider.overrideWithValue(catSeed),
        catAbsenceHoursProvider.overrideWithValue(catAbsenceHours),
      ],
      child: const XpenseApp(),
    ),
  );
}

class _PrefilledErrorReports extends ErrorReportsNotifier {
  _PrefilledErrorReports(this.initial);
  final bool initial;
  @override
  bool build() => initial;
}

class _PrefilledCatEnabled extends CatEnabledNotifier {
  _PrefilledCatEnabled(this.initial);
  final bool initial;
  @override
  bool build() => initial;
}

class _PrefilledDisplayName extends DisplayNameNotifier {
  _PrefilledDisplayName(this.initial);
  final String initial;
  @override
  String build() => initial;
}

class _PrefilledBalanceHidden extends BalanceHiddenNotifier {
  _PrefilledBalanceHidden(this.initial);
  final bool initial;
  @override
  bool build() => initial;
}

class _PrefilledThemeMode extends ThemeModeNotifier {
  _PrefilledThemeMode(this.initial);
  final ThemeMode initial;
  @override
  ThemeMode build() => initial;
}

class _PrefilledCurrency extends CurrencyNotifier {
  _PrefilledCurrency(this.initial);
  final CurrencyOption initial;
  @override
  CurrencyOption build() => initial;
}

class _PrefilledReminderPrefs extends ReminderPrefsNotifier {
  _PrefilledReminderPrefs(this.initial);
  final ReminderPrefs initial;
  @override
  ReminderPrefs build() => initial;
}

class _PrefilledFeatures extends FeaturesNotifier {
  _PrefilledFeatures(this.initial);
  final FeatureFlags initial;
  @override
  FeatureFlags build() => initial;
}

class _PrefilledBackupPrefs extends BackupPrefsNotifier {
  _PrefilledBackupPrefs(this.initial);
  final BackupPrefs initial;
  @override
  BackupPrefs build() => initial;
}
