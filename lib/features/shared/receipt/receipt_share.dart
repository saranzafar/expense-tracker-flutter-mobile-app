import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/settings_repo.dart';
import '../../money/ui/money_common.dart' show MoneyButton;
import '../family_drawer.dart';
import '../island/island.dart';
import 'receipt_card.dart';
import 'receipt_data.dart';
import 'receipt_text.dart';

/// The capture is 3x the logical width: 1080 px, sharp but under WhatsApp's
/// re-encode cap.
const double kReceiptPixelRatio = 3;

/// Where the offscreen card sits while it is captured: far left of the screen.
const double _kOffscreenX = -4000;

/// Encodes [boundary] as a PNG.
Future<Uint8List> receiptPngFromBoundary(
  RenderRepaintBoundary boundary, {
  double pixelRatio = kReceiptPixelRatio,
}) async {
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('PNG encoding returned no data');
    return bytes.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// Renders [data] offscreen at its natural height and returns the PNG.
///
/// The card is put in the root overlay far to the left, captured, and
/// removed, so what is shared never depends on the preview's size or on the
/// glass drawer behind it. Returns null when there is no overlay.
Future<Uint8List?> captureReceiptPng(
  BuildContext context,
  ReceiptData data, {
  double pixelRatio = kReceiptPixelRatio,
}) async {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return null;
  final key = GlobalKey();
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      left: _kOffscreenX,
      top: 0,
      width: kReceiptWidth,
      height: 1,
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: kReceiptWidth,
            maxWidth: kReceiptWidth,
            maxHeight: double.infinity,
            child: Material(
              type: MaterialType.transparency,
              child: RepaintBoundary(
                key: key,
                child: ReceiptCard(data: data),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  try {
    await WidgetsBinding.instance.endOfFrame;
    var boundary = key.currentContext?.findRenderObject();
    // Debug builds can still be waiting to paint on the first frame.
    // debugNeedsPaint is debug-only: in a release build it throws
    // (LateInitializationError), which made every share fail. Release waits
    // one extra frame instead.
    for (var i = 0; i < 3; i++) {
      if (boundary is RenderRepaintBoundary &&
          !(kDebugMode && boundary.debugNeedsPaint)) {
        break;
      }
      await WidgetsBinding.instance.endOfFrame;
      boundary = key.currentContext?.findRenderObject();
    }
    if (!kDebugMode) await WidgetsBinding.instance.endOfFrame;
    if (boundary is! RenderRepaintBoundary) return null;
    return await receiptPngFromBoundary(boundary, pixelRatio: pixelRatio);
  } finally {
    entry.remove();
    entry.dispose();
  }
}

/// Shares [data] as text through the system share sheet.
Future<void> shareReceiptText(ReceiptData data) async {
  await SharePlus.instance.share(
    ShareParams(
      text: receiptText(data),
      subject: 'Statement from Xpense Tracker',
    ),
  );
}

/// Shares [data] as a PNG with the text as its caption. Returns false (after
/// telling the island) when the image could not be made.
Future<bool> shareReceiptImage(
  BuildContext context,
  ReceiptData data,
  IslandController island,
) async {
  try {
    final png = await captureReceiptPng(context, data);
    if (png == null || png.isEmpty) throw StateError('empty capture');
    final dir = await getTemporaryDirectory();
    // One statement at a time: clear the previous ones so the cache does not
    // grow with every share.
    for (final f in dir.listSync()) {
      if (f is File && f.uri.pathSegments.last.startsWith('statement-')) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
    final file = File('${dir.path}/statement-${data.reference}.png');
    await file.writeAsBytes(png, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: receiptText(data),
        subject: 'Statement from Xpense Tracker',
      ),
    );
    return true;
  } catch (e) {
    debugPrint('[receipt] image share failed: ${e.runtimeType}');
    island.showInfo(AppIcons.errorOutline, "Couldn't make the image");
    return false;
  }
}

/// The preview drawer: the statement card, what it reveals, and the two ways
/// to send it.
Future<void> showReceiptPreview(
  BuildContext context,
  WidgetRef ref,
  ReceiptData data,
) {
  final island = ref.read(islandProvider.notifier);
  final hidden = ref.read(balanceHiddenProvider);
  AppHaptics.light();
  return showFamilyDrawer<void>(
    context,
    semanticsLabel: 'Share statement',
    steps: [
      FamilyDrawerStep<void>(
        title: 'Share statement',
        builder: (context, c) => ReceiptPreviewBody(data: data, hidden: hidden),
        actions: (context, c) => ReceiptShareActions(data: data, island: island),
      ),
    ],
  );
}

/// The drawer's body. Public for tests.
class ReceiptPreviewBody extends StatelessWidget {
  const ReceiptPreviewBody({
    super.key,
    required this.data,
    required this.hidden,
  });

  final ReceiptData data;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              AppIcons.infoOutline,
              size: AppIconSize.sm,
              color: p.labelSecondary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                hidden
                    ? 'Amounts are shown in full, even though Hide amounts '
                          'is on.'
                    : 'This statement shows the real amounts.',
                style: AppTextStyles.rowDetail.copyWith(
                  color: p.labelSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Semantics(
          label: 'Statement preview',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.inner),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ReceiptCard(data: data),
            ),
          ),
        ),
      ],
    );
  }
}

/// Share image / Share text, pinned under the preview.
class ReceiptShareActions extends StatefulWidget {
  const ReceiptShareActions({
    super.key,
    required this.data,
    required this.island,
  });

  final ReceiptData data;
  final IslandController island;

  @override
  State<ReceiptShareActions> createState() => _ReceiptShareActionsState();
}

class _ReceiptShareActionsState extends State<ReceiptShareActions> {
  bool _busy = false;

  Future<void> _image() async {
    if (_busy) return;
    setState(() => _busy = true);
    AppHaptics.light();
    await shareReceiptImage(context, widget.data, widget.island);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _text() async {
    AppHaptics.light();
    await shareReceiptText(widget.data);
  }

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: MoneyButton(
              primary: false,
              label: 'Share text',
              onPressed: _text,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: MoneyButton(
              label: 'Share image',
              onPressed: _busy ? null : _image,
            ),
          ),
        ],
      ),
    );
  }
}
