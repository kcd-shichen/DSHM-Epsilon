// One place for CodeBuddy's two sentences: the line under the engine's name and
// the failure line. The engine page and its web page must say the same thing.

import '../../l10n/l10n.dart';
import '../../state/codebuddy_engine.dart';

String codeBuddyLine(L10n l10n, CodeBuddyStatus status) => switch (status.phase) {
  CodeBuddyPhase.running => l10n.commonRunning,
  CodeBuddyPhase.starting => l10n.codeBuddyStatusStarting,
  CodeBuddyPhase.stopping => l10n.commonStopping,
  CodeBuddyPhase.error => codeBuddyErrorText(l10n, status.error),
  CodeBuddyPhase.stopped => l10n.codeBuddyStatusStopped,
};

/// Native codes to a sentence; anything unknown keeps the generic one.
String codeBuddyErrorText(L10n l10n, String? code) => switch (code) {
  'runtime_missing' => l10n.codeBuddyNotInstalled,
  'no_answer' => l10n.codeBuddyNoAnswer,
  'exited' => l10n.codeBuddyExited,
  'still_running' => l10n.codeBuddyStillRunning,
  _ => l10n.phoneEngineErrorSeeLogs,
};
