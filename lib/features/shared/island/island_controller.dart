import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'island_state.dart';

/// Drives the one Dynamic Island the app mounts (`IslandHost`).
///
/// It holds one transient message and one ambient sync status and publishes
/// whichever ranks higher (see [IslandState]). Rules:
///  * a new transient replaces the current one only if it ranks the same or
///    higher; a lower one is dropped (returns `false`). Queuing it would show
///    a stale "Saved" 5s after the fact, which reads as a second save;
///  * a replaced undo is gone: its callback is never called;
///  * each state's timer starts when it is shown and is cancelled when it is
///    replaced, so a later message never inherits an earlier one's deadline;
///  * the ambient slot is last-writer-wins: it mirrors the sync layer's
///    current truth rather than competing with it.
class IslandController extends Notifier<IslandState> {
  IslandState? _transient;
  IslandState? _ambient;
  Timer? _transientTimer;
  Timer? _ambientTimer;
  bool _holdUndo = false;

  /// Whether an undo stays until it is used, replaced or dismissed instead
  /// of timing out. The island sets this from
  /// `MediaQuery.accessibleNavigation`: reaching a pill at the top of the
  /// screen with TalkBack inside 5s is not realistic, and swipe-delete has no
  /// other way back. Material's SnackBar makes the same exception.
  bool get holdUndo => _holdUndo;
  set holdUndo(bool hold) {
    if (hold == _holdUndo) return;
    _holdUndo = hold;
    final t = _transient;
    if (t is IslandUndo) _startTransientTimer(t);
  }

  @override
  IslandState build() {
    ref.onDispose(() {
      _transientTimer?.cancel();
      _ambientTimer?.cancel();
    });
    return const IslandIdle();
  }

  /// The transient message, whether or not it is the one showing.
  IslandState? get transient => _transient;

  /// The sync status, whether or not it is the one showing.
  IslandState? get ambient => _ambient;

  /// Shows [next] if it ranks high enough. Returns whether it was accepted.
  bool show(IslandState next) {
    switch (next) {
      case IslandIdle():
        dismiss();
        return true;
      case IslandSyncing() ||
            IslandSynced() ||
            IslandSyncProblem() ||
            IslandOffline():
        _setAmbient(next);
        return true;
      case IslandUndo() || IslandSaved() || IslandLive() || IslandInfo():
        final current = _transient;
        if (current != null && next.priority < current.priority) return false;
        _transient = next;
        _startTransientTimer(next);
        _publish();
        return true;
    }
  }

  void _startTransientTimer(IslandState next) {
    _transientTimer?.cancel();
    _transientTimer = null;
    if (next is IslandUndo && _holdUndo) return;
    _transientTimer = Timer(next.autoDismiss!, () {
      if (!identical(_transient, next)) return;
      _transient = null;
      _publish();
    });
  }

  // ── Transient ───────────────────────────────────────────────────────────
  bool showUndo(String label, VoidCallback onUndo) =>
      show(IslandUndo(label: label, onUndo: onUndo));

  /// [tone] defaults to mint, or money green when [subtitlePositive] (money
  /// coming to you). Pass [IslandTone.income] when an income was saved.
  bool showSaved(String title,
          {String? subtitle,
          bool subtitlePositive = false,
          IslandTone? tone,
          IconData? icon}) =>
      show(IslandSaved(
          title: title,
          subtitle: subtitle,
          subtitlePositive: subtitlePositive,
          tone: tone ??
              (subtitlePositive ? IslandTone.income : IslandTone.success),
          icon: icon));

  bool showLive(
          {required String avatar,
          required String title,
          required String subtitle}) =>
      show(IslandLive(avatar: avatar, title: title, subtitle: subtitle));

  bool showInfo(IconData icon, String text,
          {IslandTone tone = IslandTone.info}) =>
      show(IslandInfo(icon: icon, text: text, tone: tone));

  /// A failure the user should know about: soft red.
  bool showError(IconData icon, String text) =>
      showInfo(icon, text, tone: IslandTone.error);

  /// Something to be aware of (disconnected, nothing found): soft amber.
  bool showWarning(IconData icon, String text) =>
      showInfo(icon, text, tone: IslandTone.warning);

  /// A quiet confirmation with no good or bad news (copied, deleted).
  bool showNeutral(IconData icon, String text) =>
      showInfo(icon, text, tone: IslandTone.neutral);

  /// Runs the pending undo, once, and hides it. Returns false if there was
  /// nothing to undo (it already expired or was replaced).
  bool undo() {
    final u = _transient;
    if (u is! IslandUndo) return false;
    _transientTimer?.cancel();
    _transient = null;
    _publish();
    u.onUndo();
    return true;
  }

  /// Hides the transient message early. The sync status is not the user's
  /// to dismiss, so it stays.
  void dismiss() {
    _transientTimer?.cancel();
    _transient = null;
    _publish();
  }

  // ── Ambient (sync) ──────────────────────────────────────────────────────
  void setSyncing(int count) => _setAmbient(IslandSyncing(count));

  /// Ends a sync. Shows "Synced" for 1.5s only if a sync was showing: a drain
  /// that had nothing to send must not flash a confirmation nobody asked for.
  void setSynced() {
    if (_ambient is IslandSyncing) {
      _setAmbient(const IslandSynced());
    }
  }

  /// Ends a sync that the server refused [failed] ops in. Unlike
  /// [setSynced] it shows whatever was showing before: a refusal is news.
  void setProblem(int failed) => _setAmbient(IslandSyncProblem(failed));

  void setOffline(int queued) => _setAmbient(IslandOffline(queued));

  /// Back online: clears the offline pill (a sync status is left alone).
  void setOnline() {
    if (_ambient is IslandOffline) {
      _ambientTimer?.cancel();
      _ambient = null;
      _publish();
    }
  }

  /// Drops the sync status, whatever it is. For a drain that stopped on a
  /// transient failure: still "syncing" would be a lie, "synced" a worse one.
  void clearStatus() {
    if (_ambient == null) return;
    _ambientTimer?.cancel();
    _ambient = null;
    _publish();
  }

  void _setAmbient(IslandState next) {
    _ambientTimer?.cancel();
    _ambient = next;
    final hold = next.autoDismiss;
    if (hold != null) {
      _ambientTimer = Timer(hold, () {
        if (!identical(_ambient, next)) return;
        _ambient = null;
        _publish();
      });
    }
    _publish();
  }

  void _publish() {
    final t = _transient, a = _ambient;
    state = switch ((t, a)) {
      (null, null) => const IslandIdle(),
      (final t?, null) => t,
      (null, final a?) => a,
      (final t?, final a?) => t.priority >= a.priority ? t : a,
    };
  }
}

/// The app's one island. Read it with `ref.read(islandProvider.notifier)`.
final islandProvider =
    NotifierProvider<IslandController, IslandState>(IslandController.new);
