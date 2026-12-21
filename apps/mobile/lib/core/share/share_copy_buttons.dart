import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme.dart';
import '../widgets/widgets.dart';

/// Sends [text] to the platform share sheet. Injectable for tests.
typedef ShareTextFn = Future<void> Function(String text, String subject);

/// Copies [text] to the clipboard. Injectable for tests.
typedef CopyTextFn = Future<void> Function(String text);

Future<void> shareViaSystemSheet(String text, String subject) async {
  await SharePlus.instance.share(ShareParams(text: text, subject: subject));
}

Future<void> copyToClipboard(String text) =>
    Clipboard.setData(ClipboardData(text: text));

/// The one Share + Copy pair used by the receipt screen and the
/// prescription preview. It shares a plain-text summary only —
/// there is no print or PDF action behind either button. Copy is
/// the always-available fallback when no share sheet answers.
class ShareCopyButtons extends StatefulWidget {
  const ShareCopyButtons({
    super.key,
    required this.subject,
    required this.textProvider,
    this.shareFn = shareViaSystemSheet,
    this.copyFn = copyToClipboard,
  });

  final String subject;

  /// Builds the summary at tap time so live receipt / print-data
  /// can be fetched first and the latest totals are shared.
  final Future<String> Function() textProvider;
  final ShareTextFn shareFn;
  final CopyTextFn copyFn;

  @override
  State<ShareCopyButtons> createState() => _ShareCopyButtonsState();
}

class _ShareCopyButtonsState extends State<ShareCopyButtons> {
  bool _busy = false;

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final text = await widget.textProvider();
      await widget.shareFn(text, widget.subject);
    } catch (_) {
      // No share sheet (or it failed): point at the Copy fallback
      // instead of pretending anything was shared.
      showClinicSnack('share_unavailable'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final text = await widget.textProvider();
      await widget.copyFn(text);
      showClinicSnack('copied'.tr);
    } catch (_) {
      showClinicSnack('share_unavailable'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final share = OutlinedButton.icon(
      onPressed: _busy ? null : _share,
      icon: const Icon(Icons.share_rounded),
      label: Text(
        'share'.tr,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final copy = OutlinedButton.icon(
      onPressed: _busy ? null : _copy,
      icon: const Icon(Icons.content_copy_rounded),
      label: Text(
        'copy'.tr,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (largeText) ...[
          share,
          const SizedBox(height: Space.md),
          copy,
        ] else
          Row(
            children: [
              Expanded(child: share),
              const SizedBox(width: Space.md),
              Expanded(child: copy),
            ],
          ),
        const SizedBox(height: Space.sm),
        Text(
          'share_text_note'.tr,
          textAlign: TextAlign.center,
          style: const TextStyle(color: ClinicColors.slate, fontSize: 12),
        ),
      ],
    );
  }
}
