import '../core/models/answer_versions.dart';
import '../core/models/chat_notification_content.dart';
import '../core/services/profile_workspace_controller.dart';

/// Fork (Wing Voice), cards t_9b8a39ab and t_30b4d148.
///
/// A heartbeat turn that ends silent (empty final text or a silence marker
/// such as `NO_REPLY`) has nothing to announce. Upstream's live completion
/// only checks for silence markers, so an empty reply still reaches
/// `onAttention` as `ChatNotificationContent.reply("")` and pushes
/// "Reply ready · Open the chat to read the reply.". This filter wraps the
/// attention boundary in `lib/main.dart` and drops those notices before
/// delivery. Failed, stopped, input-needed and "Chat updated" notices pass.
///
/// `ChatNotificationContent.reply` also yields the fallback preview for
/// NON-empty replies whose visible text is empty (code-block-only, URL-only,
/// image-only, `<think>`-only). Those are real answers and must push, so the
/// preview alone cannot identify a silent turn. The live completion
/// (`_settleTurn`, profile_workspace_controller.dart) sets `focus.kind` to
/// `status` exactly when the final text is empty, else `answer`; only
/// `status` drops. Without that proof (focus null, `side`, `background`) the
/// notice is delivered.
///
/// Alert paths that can show "Reply ready" (line numbers at t_30b4d148):
/// - live `_settleTurn` `reply(finalText)` (profile_workspace_controller.dart
///   :10246): empty finalText is the reported case; filtered here via `status`.
/// - recovered path (:10439): only reached for a non-empty, non-marker
///   `answerMessageText` (:10422-10423); nothing to filter.
/// - side question `_completeTaskDelivery` (:8582): `response` may be empty
///   when `skipBlankResult` is false; the chat shows "No response text was
///   returned.", so it is a real event and is delivered.
/// - group answers `receiveGroupAnswer` (chat_notification_coordinator.dart
///   :241-247, wired at `onGroupAnswer` in lib/main.dart) bypass this filter.
///   group_notification_session.dart:583-585 only guards against empty text,
///   so a `NO_REPLY` group member message still reaches it. Known gap,
///   follow-up card (see test/fork/silent_turn_group_answer_test.dart).
ProfileAttention silentTurnNoticeFilter(ProfileAttention next) =>
    (notification) => isSilentTurnNotice(notification)
        ? Future<void>.value()
        : next(notification);

final _emptyReply = ChatNotificationContent.reply('');

// notificationPlainText strips `_`, so NO_REPLY arrives as NOREPLY.
final _strippedNoReply = RegExp('NOREPLY', caseSensitive: false);

/// True for a successful "Reply ready" notice that carries no text to announce.
bool isSilentTurnNotice(ProfileNotification notification) {
  final content = notification.content;
  if (content.category != _emptyReply.category ||
      content.status != _emptyReply.status ||
      content.needsAttention) {
    return false;
  }
  final preview = content.preview;
  if (preview == _emptyReply.preview) {
    return notification.focus?.kind == 'status';
  }
  return isSilenceMarkerReply(preview) ||
      isSilenceMarkerReply(preview.replaceFirst(_strippedNoReply, 'NO_REPLY'));
}
