import 'package:flutter_test/flutter_test.dart';
import 'package:wing/core/models/chat_notification_content.dart';
import 'package:wing/core/models/hermes_profile.dart';
import 'package:wing/core/models/notification_focus.dart';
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

  ProfileNotification notice(
    ChatNotificationContent content, {
    NotificationFocus? focus,
  }) => ProfileNotification(
    key: key,
    title: 'Chat',
    connectionLabel: 'Host',
    content: content,
    focus: focus,
  );

  const status = NotificationFocus('status', 'e1');
  const answer = NotificationFocus('answer', 'e1');

  Future<List<ProfileNotification>> deliver(
    ChatNotificationContent content, {
    NotificationFocus? focus,
  }) async {
    final seen = <ProfileNotification>[];
    final attention = silentTurnNoticeFilter((value) async {
      seen.add(value);
    });
    await attention(notice(content, focus: focus));
    return seen;
  }

  group('drops silent successful replies', () {
    // _settleTurn marks an empty final text with focus kind 'status'.
    for (final text in ['', '   ']) {
      test('reply(${text.isEmpty ? '""' : '"   "'}) with status focus', () async {
        expect(
          await deliver(ChatNotificationContent.reply(text), focus: status),
          isEmpty,
        );
      });
    }
    for (final text in [
      'NO_REPLY',
      '.NO_REPLY',
      'no reply',
      '[SILENT]',
    ]) {
      test('marker $text with answer focus', () async {
        expect(
          await deliver(ChatNotificationContent.reply(text), focus: answer),
          isEmpty,
        );
      });
    }
  });

  group('real replies whose visible text is empty still push', () {
    // notificationPlainText strips these, so reply() falls back to the same
    // 'Open the chat to read the reply.' preview as an empty reply. Only the
    // focus kind ('answer' for non-empty final text) tells them apart.
    for (final text in [
      '```\nflutter build apk\n```',
      'https://example.com/report.pdf',
      '![chart](https://example.com/c.png)',
      '<think>x</think>',
    ]) {
      test(text.replaceAll('\n', ' '), () async {
        final seen = await deliver(
          ChatNotificationContent.reply(text),
          focus: answer,
        );
        expect(seen, hasLength(1));
      });
    }
  });

  group('empty fallback preview without status focus', () {
    // Decision: deliver. The side-question path (_completeTaskDelivery) can
    // call reply('') with focus null (no task id) or 'side'/'background' when
    // the response text is blank; the chat then shows 'No response text was
    // returned.', a real event. Without focus 'status' we cannot prove the
    // notice is a silent heartbeat turn, so it must not be dropped.
    test('reply("") without focus', () async {
      expect(await deliver(ChatNotificationContent.reply('')), hasLength(1));
    });
    test('reply("") with side focus', () async {
      expect(
        await deliver(
          ChatNotificationContent.reply(''),
          focus: const NotificationFocus('side', 't1'),
        ),
        hasLength(1),
      );
    });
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
