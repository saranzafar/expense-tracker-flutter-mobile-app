/// The Dart half of the home-screen widgets (home_widget).
///
/// Android draws the widgets itself (XML + RemoteViews); this class only
/// writes the one string the balance widget shows and reads which widget
/// button launched the app.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import 'notification_route.dart';

const kBalanceWidgetProvider = 'BalanceWidgetProvider';
const kQuickAddWidgetProvider = 'QuickAddWidgetProvider';

/// What the balance widget shows. A mask when the user has not opted in or
/// "Hide amounts" is on, so a locked phone's home screen never leaks money.
class BalanceWidgetText {
  const BalanceWidgetText(this.value, this.caption);
  final String value;
  final String caption;

  static const mask = '••••';

  /// [formatted] is only read when the widget may show it.
  factory BalanceWidgetText.resolve({
    required bool widgetEnabled,
    required bool amountsHidden,
    required String Function() formatted,
  }) {
    if (!widgetEnabled) {
      return const BalanceWidgetText(mask, 'Turn on in Xpense settings');
    }
    if (amountsHidden) return const BalanceWidgetText(mask, 'Amounts hidden');
    return BalanceWidgetText(formatted(), 'Available balance');
  }
}

abstract class WidgetBridge {
  Future<void> showBalance(BalanceWidgetText text);

  /// Widget button taps while the app is running.
  Stream<NotificationRoute> get routes;

  /// The widget button that launched the app from a killed state, if any.
  Future<NotificationRoute?> launchRoute();
}

class HomeWidgetBridge implements WidgetBridge {
  @override
  Future<void> showBalance(BalanceWidgetText text) async {
    if (!Platform.isAndroid) return;
    try {
      await HomeWidget.saveWidgetData<String>('balance_text', text.value);
      await HomeWidget.saveWidgetData<String>('balance_caption', text.caption);
      await HomeWidget.updateWidget(androidName: kBalanceWidgetProvider);
    } catch (e) {
      debugPrint('[widget] update failed: $e');
    }
  }

  @override
  Stream<NotificationRoute> get routes {
    // Android is the only platform with widgets; elsewhere (tests, desktop)
    // the plugin has no native side to talk to.
    if (!Platform.isAndroid) return const Stream.empty();
    try {
      return HomeWidget.widgetClicked
          .map(routeFromWidgetUri)
          .where((r) => r != null)
          .cast<NotificationRoute>()
          .handleError((Object _) {});
    } catch (_) {
      return const Stream.empty();
    }
  }

  @override
  Future<NotificationRoute?> launchRoute() async {
    if (!Platform.isAndroid) return null;
    try {
      return routeFromWidgetUri(
        await HomeWidget.initiallyLaunchedFromHomeWidget(),
      );
    } catch (_) {
      return null;
    }
  }
}
