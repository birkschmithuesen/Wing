import '../core/models/answer_versions.dart';
import '../core/models/chat_notification_content.dart';
import '../core/services/profile_workspace_controller.dart';

/// Fork (Wing Voice), card t_9b8a39ab.
///
/// A heartbeat turn that ends silent (empty final text or a silence marker
/// such as `NO_REPLY`) has nothing to announce. Upstream's live completion
/// only checks for silence markers, so an empty reply still reaches
/// `onAttention` as `ChatNotificationContent.reply("")` and pushes
/// "Reply ready · Open the chat to read the reply.". This filter wraps the
/// attention boundary in `lib/main.dart` and drops those notices before
/// delivery. Failed, stopped, input-needed and "Chat updated" notices pass.
ProfileAttention silentTurnNoticeFilter(ProfileAttention next) =>
    (notification) => isSilentTurnNotice(notification.content)
        ? Future<void>.value()
        : next(notification);

final _emptyReply = ChatNotificationContent.reply('');

// notificationPlainText strips `_`, so NO_REPLY arrives as NOREPLY.
final _strippedNoReply = RegExp('NOREPLY', caseSensitive: false);

/// True for a successful "Reply ready" notice whose excerpt carries no text.
bool isSilentTurnNotice(ChatNotificationContent content) {
  if (content.category != _emptyReply.category ||
      content.status != _emptyReply.status ||
      content.needsAttention) {
    return false;
  }
  final preview = content.preview;
  if (preview == _emptyReply.preview) return true;
  return isSilenceMarkerReply(preview) ||
      isSilenceMarkerReply(preview.replaceFirst(_strippedNoReply, 'NO_REPLY'));
}
