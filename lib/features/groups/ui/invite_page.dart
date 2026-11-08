import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../data/group_providers.dart';
import '../data/join_code.dart';

/// What a QR for [code] encodes. The scanner also accepts the bare code and a
/// future `https://…/j/<code>` link (see `normalizeJoinCode`).
String inviteQrData(String code) => 'XPENSE:$code';

class InvitePage extends ConsumerWidget {
  const InvitePage({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final group = ref.watch(groupByIdProvider(groupId)).valueOrNull;
    final code = group?.joinCode;

    return Scaffold(
      appBar: AppBar(title: const Text('Invite people')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          children: [
            if (group != null)
              Text(group.name,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.headline.copyWith(color: p.label)),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Anyone with this code can join. Placeholders you added can be claimed by the right person.',
              textAlign: TextAlign.center,
              style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
            ),
            const SizedBox(height: AppSpacing.xxl),
            if (code == null)
              const _WaitingForCode()
            else ...[
              _CodeDisplay(code: code),
              const SizedBox(height: AppSpacing.xl),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  decoration: BoxDecoration(
                    // A QR needs dark-on-light in both themes to scan.
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadii.card),
                  ),
                  child: Semantics(
                    label: 'QR code for the join code',
                    child: QrImageView(
                      data: inviteQrData(code),
                      size: 200,
                      backgroundColor: AppColors.surface,
                      eyeStyle: const QrEyeStyle(
                          eyeShape: QrEyeShape.square, color: AppColors.ink),
                      dataModuleStyle: const QrDataModuleStyle(
                          dataModuleShape: QrDataModuleShape.square,
                          color: AppColors.ink),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, AppSpacing.tapTarget)),
                      onPressed: () async {
                        AppHaptics.light();
                        await Clipboard.setData(ClipboardData(text: code));
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                              const SnackBar(content: Text('Code copied')));
                      },
                      icon: const Icon(AppIcons.copy),
                      label: const Text('Copy'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        minimumSize: const Size(0, AppSpacing.tapTarget),
                      ),
                      onPressed: () {
                        AppHaptics.light();
                        SharePlus.instance.share(ShareParams(
                            text: 'Join my group on Xpense: $code'));
                      },
                      icon: const Icon(AppIcons.share),
                      label: const Text('Share'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The code in three groups of three, selectable, read out letter by letter.
class _CodeDisplay extends StatelessWidget {
  const _CodeDisplay({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      label: 'Join code ${code.split('').join(' ')}',
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final g in joinCodeGroups(code))
            Container(
              margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md, vertical: AppSpacing.md),
              decoration: BoxDecoration(
                color: p.bgCard,
                borderRadius: BorderRadius.circular(AppRadii.inner),
                border: Border.all(color: p.separator),
              ),
              child: SelectableText(
                g,
                style: AppTextStyles.headlineLg.copyWith(
                    color: p.label, letterSpacing: 2, fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}

class _WaitingForCode extends StatelessWidget {
  const _WaitingForCode();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      children: [
        CircularProgressIndicator(color: p.accent),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'The code is made by the server. It appears here as soon as the group syncs.',
          textAlign: TextAlign.center,
          style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
        ),
      ],
    );
  }
}
