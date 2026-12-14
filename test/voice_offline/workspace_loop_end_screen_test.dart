import 'package:flutter_test/flutter_test.dart';
import 'package:wing/core/models/chat_runtime.dart';
import 'package:wing/core/screens/profile_workspace_screen.dart';
import 'package:wing/voice_offline/workspace_voice_driver.dart';
import '../support/voice_workspace_fixture.dart';

/// The screen half of the turn-start fix (t_c039ab41): the screen reads the
/// driver's open turn-start wait and the chat's failed/cancelled state when it
/// decides whether a workspace change ends the conversation loop. The pure
/// decision is pinned in workspace_cues_test.dart; these tests pin the wiring.
void main() {
  late VoiceWorkspaceHarness h;
  setUp(() async {
    h = VoiceWorkspaceHarness();
    await h.setUp();
  });
  tearDown(() => h.tearDown());

  WorkspaceVoiceDriver driverOf(WidgetTester tester) => tester
      .state<ProfileWorkspaceScreenState>(find.byType(ProfileWorkspaceScreen))
      .voiceDriverForTest;

  // A finished turn that failed or was cancelled, before the loop exists.
  Future<void> endedTurn(WidgetTester tester, ChatExecution how) async {
    h.gatewayEvent('message.start');
    if (how == ChatExecution.failed) {
      h.gatewayEvent('message.complete', {
        'status': 'error',
        'text': 'The provider failed.',
      });
    } else {
      h.gatewayEvent('turn.end', {'status': 'interrupted'});
    }
    await h.settle(tester);
    expect(h.controller.current!.chat!.runtime.execution, how);
  }

  // A workspace change the screen listener sees: a new session title.
  var titles = 0;
  Future<void> change(WidgetTester tester) async {
    var seen = 0;
    void count() => seen++;
    h.controller.addListener(count);
    h.gatewayEvent('session.title', {
      'session_id': h.controller.current!.chat!.key.sessionId,
      'title': 'Changed ${++titles}',
    });
    await h.settle(tester);
    h.controller.removeListener(count);
    expect(seen, greaterThan(0), reason: 'the screen listener must have run');
  }

  for (final how in [ChatExecution.failed, ChatExecution.cancelled]) {
    testWidgets('a ${how.name} chat keeps the loop while the turn start is '
        'awaited (o1)', (tester) async {
      await h.show(tester);
      final driver = driverOf(tester);
      final chat = h.controller.current!.chat!;
      await endedTurn(tester, how);
      driver.conversation = chat.key;
      driver.awaitingReply = true;
      driver.openTurnStartWaitForTest(chat);
      expect(driver.awaitingTurnStart, isTrue);
      await change(tester);
      expect(driver.conversation, chat.key, reason: 'the old turn is not ours');
      expect(
        driver.loopEnds.entries.map((e) => e.reason),
        isNot(contains('workspace:turnEnded')),
      );
      driver.endLoop();
      await h.settle(tester);
    });

    testWidgets('a ${how.name} chat keeps the loop while no reply is awaited '
        '(n3)', (tester) async {
      await h.show(tester);
      final driver = driverOf(tester);
      final chat = h.controller.current!.chat!;
      await endedTurn(tester, how);
      driver.conversation = chat.key;
      driver.awaitingReply = false;
      expect(driver.awaitingTurnStart, isFalse);
      await change(tester);
      expect(driver.conversation, chat.key);
      expect(
        driver.loopEnds.entries.map((e) => e.reason),
        isNot(contains('workspace:turnEnded')),
      );
      driver.endLoop();
      await h.settle(tester);
    });

    testWidgets('a ${how.name} chat ends the loop with workspace:turnEnded '
        'without a turn-start wait (o6)', (tester) async {
      await h.show(tester);
      final driver = driverOf(tester);
      final chat = h.controller.current!.chat!;
      await endedTurn(tester, how);
      driver.conversation = chat.key;
      driver.awaitingReply = true;
      expect(driver.awaitingTurnStart, isFalse);
      await change(tester);
      expect(driver.conversation, isNull);
      expect(driver.loopEnds.entries.map((e) => e.reason), [
        'workspace:turnEnded',
      ]);
    });
  }
}
