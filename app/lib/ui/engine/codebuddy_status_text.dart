// One place for CodeBuddy's two sentences: the line under the engine's name and
// the failure line. The engine page and its web page must say the same thing.

import '../../l10n/l10n.dart';
import '../../state/codebuddy_engine.dart';

/// The same sentences DSH's engine page uses, so the two rows read alike:
/// "运行在 host:port" while up, "正在启动…" / "正在停止…" in between, "已停止"
/// when down, and the failure line when it is one.
String codeBuddyLine(L10n l10n, CodeBuddyStatus status, {String? authority}) => switch (status.phase) {
  CodeBuddyPhase.running => l10n.phoneEngineRunningAt(authority ?? l10n.commonThisPhone),
  CodeBuddyPhase.starting => l10n.phoneEngineStartingEllipsis,
  CodeBuddyPhase.stopping => l10n.phoneEngineStoppingEllipsis,
  CodeBuddyPhase.error => codeBuddyErrorText(l10n, status.error),
  CodeBuddyPhase.stopped => l10n.commonStopped,
};

/// The phase in one word, for 运行环境 (`_CodeBuddyRuntime`): the sentence above the
/// page already says where it is running.
String codeBuddyPhaseWord(L10n l10n, CodeBuddyStatus status) => switch (status.phase) {
  CodeBuddyPhase.running => l10n.commonRunning,
  CodeBuddyPhase.starting => l10n.phoneEngineStartingEllipsis,
  CodeBuddyPhase.stopping => l10n.commonStopping,
  CodeBuddyPhase.error => codeBuddyErrorText(l10n, status.error),
  CodeBuddyPhase.stopped => l10n.commonStopped,
};

/// Native codes to a sentence; anything unknown keeps the generic one.
String codeBuddyErrorText(L10n l10n, String? code) => switch (code) {
  'runtime_missing' => l10n.codeBuddyNotInstalled,
  'no_answer' => l10n.codeBuddyNoAnswer,
  'exited' => l10n.codeBuddyExited,
  'not_stopped' => l10n.codeBuddyNotStopped,
  _ => l10n.phoneEngineErrorSeeLogs,
};
