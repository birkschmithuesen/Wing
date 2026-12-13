import 'package:flutter_test/flutter_test.dart';

import '../support/voice_workspace_fixture.dart';

/// Card t_32fb73c7: the idle keep-alive is wired through WorkspaceVoiceDriver.
/// BackgroundVoice has its own unit tests; these go through the driver so the
/// `alive` callback and the `background.touch()` call sites cannot rot.
void main() {
  late VoiceWorkspaceHarness h;
  setUp(() async {
    h = VoiceWorkspaceHarness();
    await h.setUp();
  });
  tearDown(() => h.tearDown());

  group('heartbeat', () {
    testWidgets('a running conversation waiting on the agent keeps the native '
        'backstop alive', (tester) async {
      // Kills m4 (driver `_conversationAlive`: the `_conversationKey == null`
      // guard replaced by an unconditional `return false`) and m6
      // (`return awaitingReply ||` -> `return false ||`). No listen round, no
      // dictation, no read-aloud: only the in-flight agent turn is alive.
      // m6 only differs from the original while `awaitingReply` holds and the
      // chat is not busy; a running turn also sets `voiceBusy`, so this test
      // pins the original behaviour but cannot tell the two apart on its own.
      await h.listenTurn(false);
      await h.vadConversationTurn(tester);
      await h.settle(tester);
      expect(h.background.holds, contains(true), reason: 'the hold is the precondition');
      final before = h.background.touches;
      await tester.pump(const Duration(minutes: 3));
      await h.settle(tester);
      expect(h.background.touches, greaterThan(before));
    });

    testWidgets('an ended conversation sends no keep-alive', (tester) async {
      // Guards the `_conversationKey == null` branch of `_conversationAlive`
      // from the other side: once the loop ended nothing may push the idle
      // deadline out again.
      await h.listenTurn(false);
      await h.vadConversationTurn(tester);
      await h.conversationMode(false);
      await h.completeReply(tester, 'Done.');
      await h.settle(tester);
      final before = h.background.touches;
      await tester.pump(const Duration(minutes: 3));
      await h.settle(tester);
      expect(h.background.touches, before);
    });
  });
}
