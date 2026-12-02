import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wing/core/models/group_notification.dart';
import 'package:wing/core/models/hermes_profile.dart';
import 'package:wing/core/services/app_preferences.dart';
import 'package:wing/core/services/chat_notification_coordinator.dart';

import '../support/recording_turn_notification_sink.dart';

// Fork (Wing Voice), card t_30b4d148. KNOWN GAP, deliberately not fixed here
// (out of the card's scope; follow-up card): group answers reach the
// coordinator through `onGroupAnswer: _chatNotices.receiveGroupAnswer` in
// lib/main.dart, which is NOT behind silentTurnNoticeFilter. The room session
// (group_notification_session.dart:583-585) only skips empty member text, so a
// silence-marker member message is announced as "Reply ready".
//
// This test documents the CURRENT behaviour. When a follow-up filters silence
// markers on the group path, flip the expectation to isEmpty.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('group NO_REPLY answer is currently announced (known gap)', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final appPreferences = AppPreferences(prefs);
    addTearDown(appPreferences.dispose);
    final sink = RecordingTurnNotificationSink();
    final notices = ChatNotificationCoordinator(
      prefs,
      sink,
      appPreferences: appPreferences,
    );
    await notices.receiveGroupAnswer(
      GroupAnswerNotification(
        target: GroupNotificationTarget(
          WorkspaceScope(
            connectionId: 'home',
            connectionIdentity: 'owner',
            profileName: 'default',
          ),
          'room',
        ),
        title: 'Discussion',
        instance: 'Home',
        sequence: 7,
        text: 'NO_REPLY',
      ),
    );
    expect(sink.shown, hasLength(1));
  });
}
