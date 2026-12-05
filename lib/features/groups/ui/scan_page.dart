import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/glass.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../shared/grouped_section.dart';
import 'group_widgets.dart';

/// Side of the viewfinder square.
const double _kFinder = 240;

/// Full-screen QR scanner. Pops with the raw scanned text.
///
/// `mobile_scanner` asks for the CAMERA permission itself on first use. If the
/// user says no (or the device has no camera) [MobileScanner.errorBuilder]
/// shows [_Fallback], which sends them back to typing the code.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final v = b.rawValue;
      if (v != null && v.isNotEmpty) {
        _done = true;
        AppHaptics.success();
        Navigator.of(context).pop(v);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: p.canvas,
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        disabled: glassDisabled(context),
        appBar: AppBar(title: const Text('Scan QR')),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (context, error) => _Fallback(error: error),
            ),
          ),
          // The viewfinder: where to hold the code. A light frame reads on
          // any camera image; it is not content, so it doesn't theme.
          Center(
            child: IgnorePointer(
              child: Container(
                width: _kFinder,
                height: _kFinder,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadii.hero),
                  border: Border.all(
                    color: AppColors.surface,
                    width: kHairlineWidth * 4,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: AppSpacing.lg,
            right: AppSpacing.lg,
            bottom: bottom + AppSpacing.xl,
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: groupCard(context),
              child: Text(
                'Point the camera at the QR on your friend’s invite.',
                textAlign: TextAlign.center,
                style: AppTextStyles.rowDetail.copyWith(color: p.label),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback({required this.error});
  final MobileScannerException error;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    return Container(
      color: p.canvas,
      padding: const EdgeInsets.all(AppSpacing.xxl),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            AppIcons.cameraAlt,
            size: AppIconSize.xl,
            color: p.labelSecondary,
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            denied ? 'Camera access is off' : 'The camera isn’t available',
            textAlign: TextAlign.center,
            style: AppTextStyles.title.copyWith(color: p.label),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'You can still join by typing the code.',
            textAlign: TextAlign.center,
            style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
          ),
          const SizedBox(height: AppSpacing.xl),
          InkButton(
            label: 'Type the code',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
