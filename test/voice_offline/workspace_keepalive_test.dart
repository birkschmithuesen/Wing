import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:wing/voice_offline/voice_offline_prefs.dart';

import '../support/headphone_route_fixture.dart';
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

  group('activity edges', () {
    testWidgets('a silent listen-round restart touches', (tester) async {
      // Kills m5 (`background.touch()` removed from `_bargeInChanged`). A
      // round that restarts on pure silence never changes
      // `bargeIn.listening`, so only the unconditional touch reports it.
      await h.vadConversationTurn(tester);
      await h.settle(tester);
      final starts = h.vadStarts();
      final before = h.background.touches;
      // Longer than the no-speech timeout (maxDuration, 600 s) at any window
      // length, with nothing above the speech threshold.
      await h.windows(tester, 0.05, 60000);
      expect(h.vadStarts(), greaterThan(starts), reason: 'the round restarted');
      expect(h.background.touches, greaterThan(before));
    });

    testWidgets('a dictation edge touches', (tester) async {
      // Kills m9 (`background.touch()` removed from `_voiceInputChanged`).
      // Cancel recording is an active -> idle edge with no listen round
      // involved (listen turn off).
      await h.listenTurn(false);
      await h.vadRoute();
      await h.conversationMode(true);
      await h.show(tester);
      await tester.tap(find.byTooltip('Dictate message'));
      await h.settle(tester);
      final before = h.background.touches;
      await tester.tap(find.byTooltip('Cancel recording'));
      await h.settle(tester);
      expect(h.background.touches, greaterThan(before));
    });

    testWidgets('read-aloud start touches', (tester) async {
      // Kills m10 (start): the `background.touch()` right before the reply is
      // queued for speech. No headphones and no listen turn, so no round or
      // dictation edge can touch instead.
      await h.listenTurn(false);
      h.device.playbackDelay = Completer<void>();
      await h.vadConversationTurn(tester);
      await h.settle(tester);
      final before = h.background.touches;
      await h.completeReply(tester, 'Short reply.');
      expect(h.device.spoken, 'Short reply.', reason: 'read-aloud is running');
      expect(h.background.touches, greaterThan(before));
      h.device.playbackDelay!.complete();
      await h.settle(tester);
    });

    testWidgets('read-aloud end touches', (tester) async {
      // Kills m10 (end): the `background.touch()` at the top of the speech
      // settle callback. With an open barge-in round the callback returns
      // without reopening a dictation, so nothing else touches in this window.
      h.route.route = HeadphoneRouteFixture.headphones;
      await h.controller.preferences.setString(
        VoiceOfflinePrefs.bargeInPlaybackKey,
        'on',
      );
      h.device.playbackDelay = Completer<void>();
      await h.vadConversationTurn(tester);
      await h.completeReply(tester, 'Long reply read aloud.');
      await h.settle(tester);
      final before = h.background.touches;
      h.device.playbackDelay!.complete();
      await h.settle(tester);
      expect(h.background.touches, greaterThan(before));
    });
  });
}
