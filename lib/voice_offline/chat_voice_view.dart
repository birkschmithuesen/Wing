import '../core/models/chat_runtime.dart';
import '../core/services/profile_workspace_controller.dart';
import '../core/models/profile_session_key.dart';
import 'barge_in_policy.dart';

/// Why the screen ends the conversation loop on a workspace change, or null
/// to keep it. A send still waiting for its turn to start must not read the
/// previous turn's failed/cancelled state as its own (t_0d1735b5).
String? workspaceLoopEndReason({
  required ProfileSessionKey loop,
  required ProfileSessionKey? current,
  required bool needsUserInput,
  required bool awaitingReply,
  required bool awaitingTurnStart,
  required bool turnEnded,
}) => current == null || current != loop
    ? 'workspace:chatChanged'
    : needsUserInput
    ? 'workspace:needsUserInput'
    : awaitingReply && !awaitingTurnStart && turnEnded
    ? 'workspace:turnEnded'
    : null;

/// The ProfileChat state the fork voice driver and car mode read. The only
/// place that follows upstream's chat.runtime / chat.composer split.
extension ChatVoiceView on ProfileChat {
  bool get voiceBusy => runtime.blocksTurnAdmission;

  String get voiceDraft => composer.observation.text;

  /// Approvals, clarify questions and secure prompts need the user's hands or
  /// eyes, so they end a hands-free conversation.
  bool get needsUserInput => runtime.needsInput;

  bool get voiceOpening => runtime.opening;

  bool get voiceOffline => runtime.offline;

  bool get voiceCommandRunning => runtime.commandRunning;

  bool get voiceChangingAnswer => runtime.changingAnswer;

  bool get voiceEditingQueue => composer.observation.editing != null;

  bool get voiceTurnEnded =>
      runtime.execution == ChatExecution.failed ||
      runtime.execution == ChatExecution.cancelled;

  ListenChatState get listenState => runtime.canSteer || runtime.needsInput
      ? ListenChatState.steerable
      : runtime.execution == ChatExecution.submitting ||
            runtime.reconnecting ||
            runtime.executionActive
      ? ListenChatState.busy
      : ListenChatState.idle;
}
