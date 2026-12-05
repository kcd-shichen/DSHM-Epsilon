import 'dart:async';

// The one thing the chat page still reports to the status engine: what its
// conversation is doing, so the live activity can show running / waiting and
// the turn's end. Extracted from the removed pet layer; no pet is drawn.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../pets/pet_mood.dart';
import '../../pets/pet_signals.dart';
import '../../state/chat_state.dart';
import '../../state/hosts_state.dart';
import '../chat/run_info.dart';

/// What the page's conversation is doing, for [LiveFocusReporter] (null: a new chat).
final _pageFocusProvider = Provider.autoDispose.family<PetFocus?, String?>((ref, id) {
  if (id == null) return null;
  final host = ref.watch(activeHostProvider);
  final compacting = ref.watch(petCompactingProvider(id));
  final activity = ref.watch(runActivityProvider(id));
  return ref.watch(chatProvider(id).select((s) => petFocusOf(host, id, s, activity, compacting: compacting)));
});

/// Tells the pet what the conversation on screen is doing (its activity,
/// compaction, an open card), from the page's own chat state.
///
/// Through a subscription, not this widget's builds: with the app in the
/// background there are no frames, and the pet out there still has to see the
/// turn end. A frozen 「running」 would keep it working and swallow the turn's
/// 做完了 (a new round, as far as it could tell), while the notification stays
/// silent for the pet to say it (`ResultSilence`).
class LiveFocusReporter extends ConsumerStatefulWidget {
  const LiveFocusReporter({required this.sessionId, required this.child});

  final String? sessionId;
  final Widget child;

  @override
  ConsumerState<LiveFocusReporter> createState() => LiveFocusReporterState();
}

class LiveFocusReporterState extends ConsumerState<LiveFocusReporter> {
  late final PetFocusController _focus;
  ProviderSubscription<PetFocus?>? _sub;

  @override
  void initState() {
    super.initState();
    _focus = ref.read(petFocusProvider.notifier);
    _follow();
  }

  @override
  void didUpdateWidget(LiveFocusReporter old) {
    super.didUpdateWidget(old);
    if (old.sessionId != widget.sessionId) _follow();
  }

  void _follow() {
    _sub?.close();
    _sub = ref.listenManual(_pageFocusProvider(widget.sessionId), (_, next) => _report(next), fireImmediately: true);
  }

  void _report(PetFocus? focus) {
    // Not while building (the first report comes from initState): right after.
    scheduleMicrotask(() {
      if (mounted) _focus.report(focus);
    });
  }

  @override
  void dispose() {
    _sub?.close();
    final focus = _focus;
    // The page is gone: nothing on screen.
    scheduleMicrotask(() => focus.report(null));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

