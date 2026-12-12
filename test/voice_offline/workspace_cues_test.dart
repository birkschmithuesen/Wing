import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:wing/voice_offline/voice_offline_prefs.dart';

import '../support/headphone_route_fixture.dart';
import '../support/voice_workspace_fixture.dart';

/// Card t_2148d2e5: a "ready" cue once read-aloud ends and the mic is live
/// (items 4), and a distinct "ended" tone when the loop ends on its own (3).
void main() {
  late VoiceWorkspaceHarness h;
  setUp(() async {
    h = VoiceWorkspaceHarness();
    await h.setUp();
  });
  tearDown(() => h.tearDown());

  Future<void> readAloudWithOpenRound(WidgetTester tester) async {
    h.route.route = HeadphoneRouteFixture.headphones;
    await h.controller.preferences.setString(
      VoiceOfflinePrefs.bargeInPlaybackKey,
      'on',
    );
    h.device.playbackDelay = Completer<void>();
    await h.vadConversationTurn(tester);
    await h.completeReply(tester, 'Long reply read aloud.');
    expect(find.text('Listening'), findsOneWidget);
    expect(h.device.cueCalls, isEmpty, reason: 'nothing before the reply ends');
    h.device.playbackDelay!.complete();
    await h.settle(tester);
  }

  testWidgets('exactly one ready cue when read-aloud ends over an open round', (
    tester,
  ) async {
    await readAloudWithOpenRound(tester);
    expect(h.device.cueCalls, ['ready']);
  });

  testWidgets('no ready cue with cues off or the conversation cue off', (
    tester,
  ) async {
    await h.controller.preferences.setString(
      VoiceOfflinePrefs.conversationStartCueKey,
      'off',
    );
    await readAloudWithOpenRound(tester);
    expect(h.device.cueCalls, isEmpty);
  });

  testWidgets('the reopened dictation beeps by itself: no second cue', (
    tester,
  ) async {
    // No headphones: no playback round, the microphone reopens as a dictation
    // whose own start cue already beeps.
    h.device.playbackDelay = Completer<void>();
    await h.vadConversationTurn(tester);
    final before = h.vadStarts();
    await h.completeReply(tester, 'Short reply.');
    h.device.playbackDelay!.complete();
    await h.settle(tester);
    expect(h.vadStarts(), greaterThan(before));
    final options = h.device.vadOptions!;
    expect(options.startCue ?? options.cues, isTrue);
    expect(h.device.cueCalls, isNot(contains('ready')));
  });

  testWidgets('a loop that ends on its own plays the ended tone', (
    tester,
  ) async {
    await h.vadConversationTurn(tester);
    h.background.stop('idleTimeout');
    await h.settle(tester);
    expect(h.device.cueCalls, ['ended']);
  });

  testWidgets('a user-ended loop stays silent', (tester) async {
    await h.vadConversationTurn(tester);
    h.background.stop('notification');
    await h.settle(tester);
    expect(h.device.cueCalls, isEmpty);
  });

  testWidgets('the ended tone respects the cues setting', (tester) async {
    await h.controller.preferences.setString(
      VoiceOfflinePrefs.vadCuesKey,
      'off',
    );
    await h.vadConversationTurn(tester);
    h.background.stop('idleTimeout');
    await h.settle(tester);
    expect(h.device.cueCalls, isEmpty);
  });
}
