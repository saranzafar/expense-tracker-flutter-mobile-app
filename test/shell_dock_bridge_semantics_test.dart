import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/dev_seed.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/shared/island/island.dart';
import 'package:xpense_traker/shell/home_shell.dart';

/// What the Android accessibility bridge holds for one node: the fields it
/// reads when it builds an AccessibilityNodeInfo.
class _BridgeNode {
  _BridgeNode(this.label, this.hidden, this.rect, this.transform, this.children);
  final String label;
  final bool hidden;
  final Rect rect;
  final Float64List transform;
  final Int32List children;
}

/// The bridge's copy of the tree, built only from the SemanticsUpdates the
/// framework sends, so it sees exactly what the device sees.
final Map<int, _BridgeNode> _bridge = {};

class _BridgeBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() => _BridgeUpdate();
}

class _BridgeUpdate extends Fake implements ui.SemanticsUpdateBuilder {
  final ui.SemanticsUpdateBuilder _real = ui.SemanticsUpdateBuilder();
  final Map<int, _BridgeNode> _pending = {};

  @override
  void updateNode({
    required int id,
    required ui.SemanticsFlags flags,
    required int actions,
    required int maxValueLength,
    required int currentValueLength,
    required int textSelectionBase,
    required int textSelectionExtent,
    required int platformViewId,
    required int scrollChildren,
    required int scrollIndex,
    required int? traversalParent,
    required double scrollPosition,
    required double scrollExtentMax,
    required double scrollExtentMin,
    required Rect rect,
    required String identifier,
    required String label,
    List<ui.StringAttribute>? labelAttributes,
    required String value,
    List<ui.StringAttribute>? valueAttributes,
    required String increasedValue,
    List<ui.StringAttribute>? increasedValueAttributes,
    required String decreasedValue,
    List<ui.StringAttribute>? decreasedValueAttributes,
    required String hint,
    List<ui.StringAttribute>? hintAttributes,
    String? tooltip,
    TextDirection? textDirection,
    required Float64List transform,
    required Float64List hitTestTransform,
    required Int32List childrenInTraversalOrder,
    required Int32List childrenInHitTestOrder,
    required Int32List additionalActions,
    int headingLevel = 0,
    String? linkUrl,
    ui.SemanticsRole role = ui.SemanticsRole.none,
    required List<String>? controlsNodes,
    ui.SemanticsValidationResult validationResult =
        ui.SemanticsValidationResult.none,
    ui.SemanticsHitTestBehavior hitTestBehavior =
        ui.SemanticsHitTestBehavior.defer,
    required ui.SemanticsInputType inputType,
    required ui.Locale? locale,
    required String minValue,
    required String maxValue,
  }) {
    _pending[id] = _BridgeNode(
      label,
      flags.isHidden,
      rect,
      Float64List.fromList(transform),
      Int32List.fromList(childrenInTraversalOrder),
    );
  }

  @override
  void updateCustomAction({
    required int id,
    String? label,
    String? hint,
    int overrideId = -1,
  }) =>
      _real.updateCustomAction(
          id: id, label: label, hint: hint, overrideId: overrideId);

  @override
  ui.SemanticsUpdate build() {
    _bridge.addAll(_pending);
    // As AccessibilityBridge.updateSemantics does: anything the root no
    // longer reaches through childrenInTraversalOrder is dropped.
    final reached = <int>{};
    void visit(int id) {
      if (!reached.add(id)) return;
      for (final c in _bridge[id]?.children ?? Int32List(0)) {
        visit(c);
      }
    }

    if (_bridge.containsKey(0)) visit(0);
    _bridge.removeWhere((id, _) => !reached.contains(id));
    return _real.build();
  }
}

/// Labels the bridge would hand to uiautomator, each with its on-screen
/// bounds in physical pixels. Hidden children are skipped, as
/// AccessibilityBridge.createAccessibilityNodeInfo skips them.
Map<String, Rect> _bridgeLabels() {
  final out = <String, Rect>{};
  void walk(int id, Matrix4 parent) {
    final n = _bridge[id];
    if (n == null) return;
    final global = parent.multiplied(Matrix4.fromFloat64List(n.transform));
    if (n.label.isNotEmpty) {
      out[n.label] = MatrixUtils.transformRect(global, n.rect);
    }
    for (final c in n.children) {
      if (_bridge[c]?.hidden ?? true) continue;
      walk(c, global);
    }
  }

  walk(0, Matrix4.identity());
  return out;
}

const _dock = ['Home', 'Activity', 'Add', 'Groups', 'Money'];

void main() {
  _BridgeBinding();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  // Emulator report: uiautomator listed no dock nodes while Activity was the
  // current tab (on every switch, also after a cold start). This follows the
  // tree the way the Android bridge receives it, from the SemanticsUpdates
  // alone, on a phone-sized view with insets, a full demo ledger and the
  // Groups tab, and checks the dock reaches the bridge, unhidden and on
  // screen, on each tab.
  testWidgets('dock reaches the Android bridge on every tab', (t) async {
    final semantics = t.ensureSemantics();
    Future<void> settle() async {
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump();
    }

    const screen = Size(1080, 2400);
    t.view.physicalSize = screen;
    t.view.devicePixelRatio = 2.625;
    t.view.padding = const FakeViewPadding(top: 63, bottom: 63);
    t.view.viewPadding = const FakeViewPadding(top: 63, bottom: 63);
    addTearDown(t.view.reset);
    const channel = MethodChannel('dev.fluttercommunity.plus/connectivity');
    t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => <String>['wifi']);
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await t.runAsync(() => DevSeed.load(db));
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          connectivityProvider.overrideWith((ref) => const Stream.empty()),
          shellTabsProvider.overrideWithValue(const [
            ShellTab.home,
            ShellTab.records,
            ShellTab.groups,
            ShellTab.money,
          ]),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          builder: (context, child) => IslandHost(child: child!),
          home: const HomeShell(),
        ),
      ),
    );
    await settle();

    void expectDock(String tab) {
      final labels = _bridgeLabels();
      for (final name in _dock) {
        final rect = labels[name];
        expect(rect, isNotNull, reason: '$name missing on $tab');
        expect(
          (Offset.zero & screen).contains(rect!.center),
          isTrue,
          reason: '$name off screen on $tab: $rect',
        );
      }
    }

    expectDock('Home');
    for (var round = 0; round < 3; round++) {
      for (final tab in ['Activity', 'Groups', 'Money', 'Home']) {
        await t.tap(find.text(tab).last);
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await settle();
        expectDock(tab);
      }
    }

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    semantics.dispose();
  });
}
