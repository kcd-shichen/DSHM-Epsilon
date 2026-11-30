// CodeBuddy's own web UI, reached from 首页 › 网页 while it is the chosen engine.
//
// The page is the server's, not ours: nothing is injected and no target lands on
// it (its UI has no bridge). What this screen owns is the same thing
// [LocalWebScreen] owns for DSH — never opening a dead page: stopped, starting
// and failed each get a face and a way forward instead of a blank WebView.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/codebuddy_engine.dart';
import '../../state/local_engine_state.dart';
import '../common/empty_view.dart';
import '../common/progress_halo.dart';
import '../engine/codebuddy_status_text.dart';
import '../engine/engine_screen.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'web_view_page.dart';

class CodeBuddyWebScreen extends ConsumerWidget {
  const CodeBuddyWebScreen({super.key, this.handle});

  /// 网页模式: the page is the app's home; [handle] takes the back button's seat.
  /// Same contract as [LocalWebScreen.handle].
  final Widget Function(double size)? handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(codeBuddyEngineProvider);
    final local = ref.watch(localEngineProvider);
    if (status.running) {
      final uri = local.codeBuddyUri;
      if (uri != null) {
        return WebViewPage(
          key: ValueKey(uri),
          url: uri,
          title: 'CodeBuddy', // A product name: the same in every language.
          subtitle: uri.authority,
          allowOpenExternal: true,
          // Android suspends the page in the background and its socket drops.
          reloadAfterBackground: const Duration(seconds: 60),
          dshWeb: false,
          phoneLayout: false,
          leading: handle,
          root: handle != null,
        );
      }
    }
    return _NotRunning(status: status, handle: handle);
  }
}

class _NotRunning extends ConsumerWidget {
  const _NotRunning({required this.status, this.handle});

  final CodeBuddyStatus status;
  final Widget Function(double size)? handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final busy = status.phase == CodeBuddyPhase.starting;
    final failed = status.phase == CodeBuddyPhase.error;
    return AppPage(
      title: l10n.commonWeb,
      showLargeTitle: false,
      actions: [
        ?handle?.call(44),
        GlassIconButton(
          icon: AppIcons.engine,
          tooltip: l10n.webEngineStatus,
          // As the home (网页模式) it stays underneath; as a page it gives way.
          // As the home it stays underneath; as a page it gives way.
          onPressed: () {
            final route = MaterialPageRoute<void>(builder: (_) => const EngineScreen());
            final navigator = Navigator.of(context);
            unawaited(handle != null ? navigator.push(route) : navigator.pushReplacement(route));
          },
        ),
      ],
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 80),
            child: Center(
              child: AnimatedSwitcher(
                duration: AppMotion.of(context, AppMotion.standard),
                switchInCurve: AppMotion.std,
                switchOutCurve: AppMotion.std,
                child: EmptyView(
                  key: ValueKey(status.phase),
                  art: busy ? const ProgressHalo(size: 96, strokeWidth: 3) : null,
                  icon: failed ? AppIcons.error : AppIcons.webApp,
                  title: busy ? l10n.webEngineStarting : failed ? l10n.webEngineStartFailed : l10n.webEngineNotRunning,
                  message: failed ? codeBuddyErrorText(l10n, status.error) : busy ? l10n.webStartingSoon : l10n.webStartToOpen,
                  action: busy || !status.installed
                      ? null
                      : FilledButton(
                          style: FilledButton.styleFrom(minimumSize: const Size(160, 44)),
                          onPressed: () => unawaited(_start(ref)),
                          child: Text(failed ? l10n.phoneEngineStartAgain : l10n.phoneEngineStart),
                        ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Start from here, then let the rebuild swap in the WebView; the port the
  /// server actually took goes back into the address.
  static Future<void> _start(WidgetRef ref) async {
    final local = ref.read(localEngineProvider);
    final asked = local.codeBuddyUri?.port ?? CodeBuddyEngine.defaultPort;
    final actual = await ref.read(codeBuddyEngineProvider.notifier).start(port: asked);
    if (actual == null || actual == asked) return;
    final host = local.codeBuddyUri?.host ?? '127.0.0.1';
    await ref.read(localEngineProvider.notifier).setCodeBuddyUrl('http://$host:$actual/');
  }
}
