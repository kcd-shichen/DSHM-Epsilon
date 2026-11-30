// 地址 for the CodeBuddy engine (本机引擎 › 引擎 › CodeBuddy): the address
// `codebuddy --serve` prints — on this phone, or on another machine on the
// same network.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/local_engine_state.dart';
import '../common/app_dialog.dart';

/// Asks for an address and stores it. Cancel changes nothing.
Future<void> openCodeBuddyAddressSheet(BuildContext context, WidgetRef ref) async {
  final saved = await showAppDialog<String>(
    context: context,
    builder: (dialog) => _AddressDialog(initial: ref.read(localEngineProvider).codeBuddyUrl),
  );
  if (saved != null) await ref.read(localEngineProvider.notifier).setCodeBuddyUrl(saved);
}

class _AddressDialog extends StatefulWidget {
  const _AddressDialog({required this.initial});

  final String initial;

  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_text.text);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.engineFieldAddress),
      content: TextField(
        controller: _text,
        autofocus: true,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.done,
        autocorrect: false,
        onSubmitted: (_) => _save(),
        decoration: const InputDecoration(hintText: 'http://192.168.1.9:4599/'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.commonCancel)),
        FilledButton(onPressed: _save, child: Text(l10n.commonSave)),
      ],
    );
  }
}
