import 'package:flutter_test/flutter_test.dart';
import 'package:wing/core/models/chat_notification_content.dart';
import 'package:wing/core/models/hermes_profile.dart';
import 'package:wing/core/models/profile_session_key.dart';
import 'package:wing/core/models/turn_failure.dart';
import 'package:wing/core/services/profile_workspace_controller.dart';
import 'package:wing/fork/silent_turn_notice_filter.dart';

// Fork (Wing Voice), card t_9b8a39ab: a heartbeat turn that ends silent must
// never raise a "Reply ready" push. The filter sits at the onAttention
// boundary in lib/main.dart.
void main() {
  final key = ProfileSessionKey(
    WorkspaceScope(
      connectionId: 'c',
      connectionIdentity: 'i',
      profileName: 'p',
    ),
    's',
  );

  ProfileNotification notice(ChatNotificationContent content) =>
      ProfileNotification(
        key: key,
        title: 'Chat',
        connectionLabel: 'Host',
        content: content,
      );

  Future<List<ProfileNotification>> deliver(
    ChatNotificationContent content,
  ) async {
    final seen = <ProfileNotification>[];
    final attention = silentTurnNoticeFilter((value) async {
      seen.add(value);
    });
    await attention(notice(content));
    return seen;
  }

  group('drops silent successful replies', () {
    for (final text in [
      '',
      '   ',
      'NO_REPLY',
      '.NO_REPLY',
      'no reply',
      '[SILENT]',
    ]) {
      test('reply(${text.isEmpty ? '""' : text})', () async {
        expect(await deliver(ChatNotificationContent.reply(text)), isEmpty);
      });
    }
  });

  group('passes everything else', () {
    test('normal reply', () async {
      final seen = await deliver(ChatNotificationContent.reply('Done.'));
      expect(seen.single.content.preview, 'Done.');
    });
    test('reply that mentions a marker in prose', () async {
      expect(
        await deliver(ChatNotificationContent.reply('I will answer NO_REPLY')),
        hasLength(1),
      );
    });
    test('failed', () async {
      expect(await deliver(ChatNotificationContent.failed), hasLength(1));
    });
    test('failure with detail', () async {
      final failure = TurnFailure.fromCompletion({
        'status': 'error',
        'error': 'boom',
      })!;
      expect(
        await deliver(ChatNotificationContent.failure(failure)),
        hasLength(1),
      );
    });
    test('stopped', () async {
      expect(await deliver(ChatNotificationContent.stopped), hasLength(1));
    });
    test('input needed (empty question)', () async {
      expect(await deliver(ChatNotificationContent.input('')), hasLength(1));
    });
    test('secure input', () async {
      expect(await deliver(ChatNotificationContent.secureInput), hasLength(1));
    });
    test('chat updated', () async {
      expect(await deliver(ChatNotificationContent.updated), hasLength(1));
    });
  });
}
