import 'package:flutter/widgets.dart';

/// What a message means, which sets the colour of its glyph disc. The pill
/// itself stays dark in every tone: colour is a small accent on the disc, not
/// a fill, so a message reads as calm rather than alarming.
enum IslandTone {
  /// Plain ink. Deleted, undo, "copied".
  neutral,

  /// Mint. Saved, connected, synced.
  success,

  /// Money green. An income or money-to-you event was saved.
  income,

  /// Soft violet. Information that needs no action.
  info,

  /// Soft amber. Offline, disconnected, something to know about.
  warning,

  /// Soft red. Something failed, or a sync op was refused.
  error,
}

/// What the Dynamic Island is showing. Highest [priority] wins.
///
/// Two kinds share the island:
///  * **transient** messages the user caused (undo, saved, live, info), each on
///    its own timer;
///  * **ambient** sync status (syncing, synced, problem, offline), which persists until
///    the sync layer changes it.
/// The controller keeps one of each and shows whichever ranks higher, so a
/// "Saved" never loses the offline state underneath it: when it times out,
/// the offline pill comes back.
@immutable
sealed class IslandState {
  const IslandState();

  /// Higher shows first. Brief §4 order: undo > saved > live > syncing/synced
  /// > offline > info.
  int get priority;

  /// When the island hides this state on its own. `null` = until replaced.
  Duration? get autoDismiss;

  /// Spoken by the live region. Kept on the state so tests and the widget
  /// agree on one string.
  String get semanticsLabel;

  /// The tone of the leading disc.
  IslandTone get tone => IslandTone.neutral;

  /// Ambient states are the sync status line; everything else is transient.
  bool get isAmbient => false;

  /// Whether the pill opens wide (two lines, actions) or stays compact.
  bool get expanded => false;

  // ── Timings (brief §4) ────────────────────────────────────────────────
  static const Duration undoWindow = Duration(seconds: 5);
  static const Duration savedMin = Duration(seconds: 2, milliseconds: 400);
  static const Duration savedMax = Duration(seconds: 3, milliseconds: 200);
  static const Duration syncedHold = Duration(seconds: 1, milliseconds: 500);

  /// Long enough to read and tap. Not forever: the Groups sync chip keeps
  /// saying "Problem" for as long as anything is parked, and a pill that never
  /// left would sit over every screen's title.
  static const Duration problemHold = Duration(seconds: 5);
  static const Duration liveHold = savedMax;
  static const Duration infoHold = savedMin;

  /// Longer messages stay up longer, within the 2.4–3.2s band: reading time
  /// scales with length, and a fixed hold cuts long ones off mid-sentence.
  static Duration readingTime(String text) {
    const shortChars = 16, longChars = 48;
    final f = ((text.length - shortChars) / (longChars - shortChars))
        .clamp(0.0, 1.0);
    return savedMin + (savedMax - savedMin) * f;
  }
}

/// Nothing to show. The island is hidden.
final class IslandIdle extends IslandState {
  const IslandIdle();
  @override
  int get priority => 0;
  @override
  Duration? get autoDismiss => null;
  @override
  String get semanticsLabel => '';
}

/// A destructive action just happened and can be taken back for 5s.
final class IslandUndo extends IslandState {
  const IslandUndo({required this.label, required this.onUndo});
  final String label;
  final VoidCallback onUndo;
  @override
  int get priority => 60;
  @override
  Duration get autoDismiss => IslandState.undoWindow;
  @override
  String get semanticsLabel => '$label. Undo available';
  // Plain ink glyph; the drain ring around it is mint.
  @override
  IslandTone get tone => IslandTone.neutral;
  @override
  bool get expanded => true;
}

/// Something was saved. "Saved · Rs 4,800 Dining".
final class IslandSaved extends IslandState {
  const IslandSaved({
    required this.title,
    this.subtitle,
    this.subtitlePositive = false,
    this.tone = IslandTone.success,
    this.icon,
  });
  final String title;

  /// Mint for a save; [IslandTone.income] for money to you.
  @override
  final IslandTone tone;

  /// The disc glyph. `null` picks one from [tone].
  final IconData? icon;
  final String? subtitle;

  /// The subtitle is money coming to you ("you lent Rs 4,114"): green.
  final bool subtitlePositive;
  @override
  int get priority => 50;
  @override
  Duration get autoDismiss =>
      IslandState.readingTime(subtitle == null ? title : '$title $subtitle');
  @override
  String get semanticsLabel => subtitle == null ? title : '$title. $subtitle';
  @override
  bool get expanded => true;
}

/// Someone else changed a shared group (realtime).
final class IslandLive extends IslandState {
  const IslandLive(
      {required this.avatar, required this.title, required this.subtitle});

  /// The person's name; the island draws their monogram from it.
  final String avatar;
  final String title;
  final String subtitle;
  @override
  int get priority => 40;
  @override
  Duration get autoDismiss => IslandState.liveHold;
  @override
  String get semanticsLabel => '$title. $subtitle';
  @override
  bool get expanded => true;
}

/// [count] queued operations are being sent.
final class IslandSyncing extends IslandState {
  const IslandSyncing(this.count);
  final int count;
  @override
  int get priority => 30;
  @override
  Duration? get autoDismiss => null;
  @override
  bool get isAmbient => true;
  @override
  IslandTone get tone => IslandTone.info;
  @override
  String get semanticsLabel => count > 0 ? 'Syncing $count' : 'Syncing';
}

/// The queue just emptied. Shows for 1.5s, then the island hides.
final class IslandSynced extends IslandState {
  const IslandSynced();
  @override
  int get priority => 30;
  @override
  Duration get autoDismiss => IslandState.syncedHold;
  @override
  bool get isAmbient => true;
  @override
  String get semanticsLabel => 'Synced';
  @override
  IslandTone get tone => IslandTone.success;
}

/// The server permanently refused [failed] queued operations (they are
/// parked with `lastError`). Shown instead of "Synced" when a sync run ends
/// with new refusals; tapping it opens the sheet that lists them.
final class IslandSyncProblem extends IslandState {
  const IslandSyncProblem(this.failed);
  final int failed;
  @override
  int get priority => 30;
  @override
  Duration get autoDismiss => IslandState.problemHold;
  @override
  bool get isAmbient => true;
  @override
  IslandTone get tone => IslandTone.error;
  @override
  String get semanticsLabel =>
      'Sync problem. $failed change${failed == 1 ? '' : 's'} couldn’t sync';
}

/// No network; [queued] operations are waiting.
final class IslandOffline extends IslandState {
  const IslandOffline(this.queued);
  final int queued;
  @override
  int get priority => 20;
  @override
  Duration? get autoDismiss => null;
  @override
  bool get isAmbient => true;
  @override
  IslandTone get tone => IslandTone.warning;
  @override
  String get semanticsLabel =>
      queued > 0 ? 'Offline. $queued queued' : 'Offline';
}

/// A short notice ("Code copied"). Soft violet unless told otherwise.
final class IslandInfo extends IslandState {
  const IslandInfo(
      {required this.icon, required this.text, this.tone = IslandTone.info});
  final IconData icon;
  @override
  final IslandTone tone;
  final String text;
  @override
  int get priority => 10;
  @override
  Duration get autoDismiss => IslandState.infoHold;
  @override
  String get semanticsLabel => text;
}
