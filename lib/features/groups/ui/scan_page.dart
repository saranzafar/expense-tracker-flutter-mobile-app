import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';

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
    return Scaffold(
      appBar: AppBar(title: const Text('Scan QR')),
      body: Stack(
        children: [
          Positioned.fill(
            child: MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (context, error) => _Fallback(error: error),
            ),
          ),
          Positioned(
            left: AppSpacing.xl,
            right: AppSpacing.xl,
            bottom: AppSpacing.xxxl,
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: p.bgCard,
                borderRadius: BorderRadius.circular(AppRadii.inner),
              ),
              child: Text(
                'Point the camera at the QR on your friend’s invite screen.',
                textAlign: TextAlign.center,
                style: AppTextStyles.caption.copyWith(color: p.label),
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
      color: p.bgBase,
      padding: const EdgeInsets.all(AppSpacing.xxl),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.cameraAlt, size: AppIconSize.xl, color: p.labelSecondary),
          const SizedBox(height: AppSpacing.lg),
          Text(
            denied ? 'Camera access is off' : 'The camera isn’t available',
            style: AppTextStyles.title.copyWith(color: p.label),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'You can still join by typing the code.',
            textAlign: TextAlign.center,
            style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
          ),
          const SizedBox(height: AppSpacing.xl),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
              minimumSize: const Size(0, AppSpacing.tapTarget),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Type the code'),
          ),
        ],
      ),
    );
  }
}
