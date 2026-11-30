// 地址 for 本机 DSH (本机引擎 › 运行环境 › 地址): the port `dsh web` binds.
//
// The host is not a choice — the launch manifest pins 127.0.0.1 and DirectLaunch
// rejects anything else — so the half a person can pick here is the port.
// `DshProcess.pickPort` tries it first and walks up if it is taken, so a value
// saved here can cost the preference but never the start.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../runtime/runtime_bridge.dart';
import '../../runtime/runtime_state.dart';
import '../../state/local_engine_state.dart';
import '../common/app_dialog.dart';

/// What the dialog came back with: a port, or null for「自动」(cleared).
class _PortChoice {
  const _PortChoice(this.port);
  final int? port;
}

/// Asks for the port and stores it. Cancel changes nothing.
Future<void> openDshPortSheet(BuildContext context, WidgetRef ref) async {
  final choice = await showAppDialog<_PortChoice>(
    context: context,
    builder: (dialog) => _PortDialog(initial: ref.read(localEngineProvider).dshPort),
  );
  if (choice == null) return;
  final saved = await ref.read(localEngineProvider.notifier).setDshPort(choice.port);
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (!saved) {
    messenger?.showSnackBar(SnackBar(content: Text(context.l10n.commonSaveFailed)));
    return;
  }
  // A running engine keeps the port it started with: say when the new one applies.
  if (ref.read(localRuntimeProvider).status.phase == RuntimePhase.running) {
    messenger?.showSnackBar(SnackBar(content: Text(context.l10n.enginePortNote)));
  }
}

class _PortDialog extends StatefulWidget {
  const _PortDialog({required this.initial});

  final int? initial;

  @override
  State<_PortDialog> createState() => _PortDialogState();
}

class _PortDialogState extends State<_PortDialog> {
  late final _text = TextEditingController(text: widget.initial?.toString() ?? '');
  bool _invalid = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final raw = _text.text.trim();
    if (raw.isEmpty) {
      Navigator.of(context).pop(const _PortChoice(null));
      return;
    }
    final port = int.tryParse(raw);
    if (port == null || port < 1024 || port > 65535) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop(_PortChoice(port));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.engineFieldPort),
      content: TextField(
        controller: _text,
        autofocus: true,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (_) {
          if (_invalid) setState(() => _invalid = false);
        },
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          hintText: '$defaultDshPort',
          errorText: _invalid ? l10n.enginePortInvalid : null,
          helperText: l10n.enginePortNote,
          helperMaxLines: 3,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.commonCancel)),
        FilledButton(onPressed: _save, child: Text(l10n.commonSave)),
      ],
    );
  }
}
