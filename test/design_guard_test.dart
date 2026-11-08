import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Locks the design-system pass (docs/plans/xpense-v2/02-design-system-pass.md,
/// sections 2C and 2E). The tokens live in `lib/core/`; everything outside it
/// must go through them.
///
/// If this fails, don't add an exception first. Look for the token
/// (`AppSpacing`, `AppRadii`, `AppIconSize`, `AppTextStyles`, `AppMotion`,
/// `AppRoute`). If there genuinely isn't one and the value is used in two or
/// more places, add one to `lib/core/`. Only a one-off with a real reason goes
/// in the allowlists below.
void main() {
  // `path:line-substring` pairs that are allowed to break a rule. Keep empty
  // unless there is a real reason, and say what it is.
  const durationAllowlist = <String>[
    // (none: SnackBar durations use `Duration(seconds: …)`, which is not
    // matched, and debounce timers live in lib/core/debounce.dart.)
  ];

  final files = <File>[
    for (final e in Directory('lib').listSync(recursive: true))
      if (e is File &&
          e.path.endsWith('.dart') &&
          !e.path.endsWith('.g.dart') &&
          !e.path.replaceAll(r'\', '/').startsWith('lib/core/'))
        e,
  ];

  /// Every violation of [pattern], as `path:line  text`.
  List<String> scan(RegExp pattern, {List<String> allow = const []}) {
    final out = <String>[];
    for (final f in files) {
      final src = f.readAsStringSync();
      for (final m in pattern.allMatches(src)) {
        final line = '\n'.allMatches(src.substring(0, m.start)).length + 1;
        final hit = '${f.path}:$line  ${m.group(0)!.replaceAll('\n', ' ')}';
        if (allow.any(hit.contains)) continue;
        out.add(hit);
      }
    }
    return out;
  }

  void expectNone(List<String> offenders, String fix) {
    expect(offenders, isEmpty,
        reason: '${offenders.join('\n')}\n\n$fix');
  }

  test('pages are pushed through AppRoute, not MaterialPageRoute', () {
    expectNone(scan(RegExp(r'MaterialPageRoute\(')),
        'Use AppRoute.push / AppRoute.replace / AppRoute.page.');
  });

  test('corner radii come from AppRadii', () {
    expectNone(scan(RegExp(r'BorderRadius\.circular\(\s*\d')),
        'Use BorderRadius.circular(AppRadii.x).');
  });

  test('EdgeInsets values come from AppSpacing', () {
    // Matches the whole argument list (it may span lines) and flags any bare
    // non-zero number in it. `0` is allowed: it is "none", not a magic value.
    final call = RegExp(
        r'EdgeInsets\.(?:all|symmetric|only|fromLTRB)\(((?:[^()]|\([^()]*\))*)\)');
    final bareNumber = RegExp(r'(?<![\w.])(?:[1-9]\d*(?:\.\d+)?|0\.\d+)(?![\w.])');
    final out = <String>[];
    for (final f in files) {
      final src = f.readAsStringSync();
      for (final m in call.allMatches(src)) {
        if (!bareNumber.hasMatch(m.group(1)!)) continue;
        final line = '\n'.allMatches(src.substring(0, m.start)).length + 1;
        out.add('${f.path}:$line  ${m.group(0)!.replaceAll(RegExp(r'\s+'), ' ')}');
      }
    }
    expectNone(out, 'Use AppSpacing.x (e.g. EdgeInsets.all(AppSpacing.lg)).');
  });

  test('SizedBox gaps come from AppSpacing', () {
    expectNone(scan(RegExp(r'SizedBox\(\s*(?:width|height):\s*\d')),
        'Use SizedBox(height: AppSpacing.x). For a fixed-size box that is not '
        'a gap, name the constant.');
  });

  test('animation durations come from AppMotion', () {
    expectNone(
        scan(RegExp(r'Duration\(\s*milliseconds:'), allow: durationAllowlist),
        'Use AppMotion.fast / med / slow / expand / page / instant / pulse.');
  });

  test('font sizes come from AppTextStyles', () {
    expectNone(scan(RegExp(r'fontSize:\s*\d')),
        'Add or reuse a style in AppTextStyles instead of overriding fontSize.');
  });
}
