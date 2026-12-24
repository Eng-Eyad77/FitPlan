import 'dart:async';

import 'package:fitplan_shared/fitplan_shared.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';

/// The primary FilledButton, with a spinner while [loading] (and disabled meanwhile).
class LoadingButton extends StatelessWidget {
  const LoadingButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: loading ? null : onPressed,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 160),
        child: loading
            ? const SizedBox(
                key: ValueKey('spinner'),
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.onButton),
              )
            : Text(label, key: const ValueKey('label')),
      ),
    );
  }
}

/// Shown under a loading button: says why it takes long, once the server is slow to answer.
class SlowServerNote extends StatefulWidget {
  const SlowServerNote({super.key});

  static const delay = Duration(seconds: 4);

  @override
  State<SlowServerNote> createState() => _SlowServerNoteState();
}

class _SlowServerNoteState extends State<SlowServerNote> {
  var _slow = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(SlowServerNote.delay, () => setState(() => _slow = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_slow) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md),
        child: Text(l10n.connectingToServer, style: AppText.secondary, textAlign: TextAlign.center),
      ),
    );
  }
}
