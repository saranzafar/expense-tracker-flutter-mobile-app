import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Launch must never show a Google prompt. On Android
/// `attemptLightweightAuthentication` is not silent: it falls through to the
/// account chooser, which is what put a Google sign-in in front of every cold
/// start. The Supabase session is the only persisted identity; Drive tokens are
/// fetched at backup time with no UI.
///
/// This is a source scan, like design_guard_test. If it fails, a Google call
/// that can show UI has moved to a place that runs without a tap.
void main() {
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  /// Code only: comment lines are explanations, not calls.
  String code(File f) => f
      .readAsLinesSync()
      .where((l) => !l.trimLeft().startsWith('//'))
      .join('\n');

  test('attemptLightweightAuthentication is not called anywhere in lib/', () {
    final hits = [
      for (final f in files)
        if (code(f).contains('attemptLightweightAuthentication')) f.path,
    ];
    expect(hits, isEmpty,
        reason: 'Not silent on Android; it shows the account chooser.');
  });

  test('the old silent() helper is gone', () {
    final hits = [
      for (final f in files)
        if (RegExp(r'\.silent\(').hasMatch(code(f))) f.path,
    ];
    expect(hits, isEmpty);
  });

  test('launch code never starts an interactive Google call', () {
    // main, the app root and the shell run without a user gesture.
    final launch = files.where((f) {
      final p = f.path.replaceAll(r'\', '/');
      return p == 'lib/main.dart' ||
          p == 'lib/app.dart' ||
          p.startsWith('lib/shell/');
    });
    expect(launch, isNotEmpty);
    final banned = RegExp(
      r'authenticate\(|authorizeScopes|authorizeDrive|\.signIn\(|'
      r'connect\(\)|interactive:\s*true|signInWithGoogle',
    );
    final hits = [
      for (final f in launch)
        if (banned.hasMatch(code(f))) f.path,
    ];
    expect(hits, isEmpty);
  });

  test('interactive Google calls live only in the sign-in and Drive layers', () {
    // Everything that can show Google UI, and where it is allowed to be called
    // from. Each caller is a tap handler: the sign-in drawer / onboarding
    // button (AccountRepo) and the Backup page (googleAuth connect()).
    final allowed = {
      'lib/features/backup/data/google_auth.dart',
      'lib/features/account/data/account_repo.dart',
    };
    final hits = [
      for (final f in files)
        if (!allowed.contains(f.path.replaceAll(r'\', '/')) &&
            RegExp(r'\.authenticate\(|authorizeScopes\(|authorizeDrive\(')
                .hasMatch(code(f)))
          f.path,
    ];
    expect(hits, isEmpty);
  });
}
