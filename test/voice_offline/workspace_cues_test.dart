import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wing/core/controllers/voice_input_controller.dart';
import 'package:wing/core/controllers/voice_output_controller.dart';
import 'package:wing/core/models/composer_action.dart';
import 'package:wing/core/models/profile_session_key.dart';
import 'package:wing/core/services/profile_workspace_controller.dart';
import 'package:wing/voice_offline/chat_voice_view.dart';
import 'package:wing/core/models/hermes_profile.dart';
import 'package:wing/core/models/voice_processing_settings.dart';
import 'package:wing/voice_offline/loop_end_log.dart';
import 'package:wing/voice_offline/turn_listener.dart';
import 'package:wing/voice_offline/voice_offline_prefs.dart';
import 'package:wing/voice_offline/workspace_voice_driver.dart';

import '../support/headphone_route_fixture.dart';
import '../support/voice_workspace_fixture.dart';

/// The workspace members the read-aloud path reads; everything else is unused.
class _Host implements WorkspaceVoiceHost {
  _Host(this.controller, this.voiceInput, this.voiceOutput);

  @override
  final ProfileWorkspaceController controller;
  @override
  final VoiceInputController voiceInput;
  @override
  final VoiceOutputController voiceOutput;
  @override
  bool get mounted => true;
  @override
  ProfileChat? get currentChat => controller.current?.chat;
  @override
  bool get liveVoiceActive => false;
  @override
  bool get routeIsCurrent => true;
  @override
  bool get onChatsDestination => true;
  @override
  bool get appIsActive => true;
  @override
  bool get hasChatFocus => true;
  @override
  set voiceOwner(ProfileSessionKey? key) {}
  @override
  Future<void> run(Future<void> Function() action) => action();

  /// The send the turn-start tests drive: returns without the chat turning
  /// busy, like the send RPC resolving before the gateway's turn start.
  Future<void> Function()? onSend;
  @override
  Future<void> dictate(ProfileChat chat, {bool resume = false}) async {}
  @override
  Map<ComposerAction, String?> composerActions(ProfileChat chat) => const {};
  @override
  Future<void> performComposerAction(
    ProfileChat chat,
    ComposerAction action, {
    bool conversation = false,
  }) async => onSend?.call();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Card t_2148d2e5: a "ready" cue once read-aloud ends and the mic is live
/// (items 4), and a distinct "ended" tone when the loop ends on its own (3).
/// Card t_32fb73c7: the idle keep-alive and the ready-cue guard are pinned
/// through WorkspaceVoiceDriver, not only through BackgroundVoice.
void main() {
  late VoiceWorkspaceHarness h;
  setUp(() async {
    h = VoiceWorkspaceHarness();
    await h.setUp();
  });
  tearDown(() => h.tearDown());

  Future<void> readAloudWithOpenRound(
    WidgetTester tester, {
    bool finish = true,
  }) async {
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
    if (!finish) return;
    h.device.playbackDelay!.complete();
    await h.settle(tester);
  }

  testWidgets('exactly one ready cue when read-aloud ends over an open round', (
    tester,
  ) async {
    await readAloudWithOpenRound(tester);
    expect(h.device.cueCalls, ['ready']);
  });

  testWidgets('no ready cue when the user barged in over read-aloud', (
    tester,
  ) async {
    // A barge-in stops the read-aloud, so its settle callback takes the
    // unfinished branch and never plays the ready cue. The phase guard
    // itself (m7) is pinned in the 'ready-cue guard' group below.
    await readAloudWithOpenRound(tester, finish: false);
    h.device.vadTranscript = 'Interrupting you';
    await h.windows(tester, 0.95, 40);
    h.device.playbackDelay!.complete();
    await h.settle(tester);
    await h.windows(tester, 0.1, 60);
    expect(h.device.cueCalls, isNot(contains('ready')));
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

  group('keep-alive heartbeat', () {
    testWidgets('a running agent turn keeps the native backstop alive', (
      tester,
    ) async {
      // Kills m4 (driver `_conversationAlive`: the `_conversationKey == null`
      // guard replaced by an unconditional `return false`): no listen round,
      // no dictation, no read-aloud; only the in-flight agent turn is alive.
      await h.listenTurn(false);
      await h.vadConversationTurn(tester);
      await h.settle(tester);
      expect(h.background.holds, contains(true), reason: 'the hold is held');
      final before = h.background.touches;
      await tester.pump(const Duration(minutes: 3));
      await h.settle(tester);
      expect(h.background.touches, greaterThan(before));
    });

    testWidgets('a reply still awaited on an idle chat keeps the backstop '
        'alive', (tester) async {
      // Kills m6 (`return awaitingReply ||` -> `return false ||`). The turn
      // completes without text, so no reply is offered: `awaitingReply` stays
      // set while the chat is idle and nothing else counts as activity.
      await h.listenTurn(false);
      await h.vadConversationTurn(tester);
      await h.completeReply(tester, '');
      expect(
        h.controller.current!.chat!.voiceBusy,
        isFalse,
        reason: 'only awaitingReply may keep the loop alive',
      );
      expect(h.background.holds.last, isTrue, reason: 'the loop still runs');
      final before = h.background.touches;
      await tester.pump(const Duration(minutes: 3));
      await h.settle(tester);
      expect(h.background.touches, greaterThan(before));
    });

    testWidgets('an ended conversation sends no keep-alive', (tester) async {
      // The other side of m4's guard: once the loop ended nothing may push
      // the idle deadline out again.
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

  group('keep-alive activity edges', () {
    testWidgets('a silent listen-round restart touches', (tester) async {
      // Kills m5 (`background.touch()` removed from `_bargeInChanged`). A
      // round that restarts on pure silence never changes
      // `bargeIn.listening`, so only the unconditional touch reports it.
      await h.vadConversationTurn(tester);
      await h.settle(tester);
      final starts = h.vadStarts();
      final before = h.background.touches;
      // More windows than the listen round's no-speech timeout (maxDuration,
      // 600 s at 32 ms per window), with nothing above the speech threshold.
      await h.windows(tester, 0.05, 20000);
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
      await readAloudWithOpenRound(tester, finish: false);
      await h.settle(tester);
      final before = h.background.touches;
      h.device.playbackDelay!.complete();
      await h.settle(tester);
      expect(h.background.touches, greaterThan(before));
    });
  });

  group('ready-cue guard through the driver', () {
    // A barge-in always stops read-aloud first (`_voiceOutput.stop()` drops
    // the playback id synchronously), so no workspace flow ends read-aloud
    // *finished* while the open round is transcribing. These tests drive
    // WorkspaceVoiceDriver directly and set the round's phase to reach the
    // guard.
    late WorkspaceVoiceDriver driver;

    Future<void> flush() async {
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }

    setUp(() async {
      await h.vadRoute();
      await h.conversationMode(true);
      await h.controller.preferences.setString(
        VoiceOfflinePrefs.bargeInPlaybackKey,
        'on',
      );
      driver = WorkspaceVoiceDriver(
        host: _Host(
          h.controller,
          VoiceInputController(device: h.device),
          VoiceOutputController(h.device),
        ),
        device: h.device,
        backgroundHost: h.background,
        headphoneHost: h.route,
      );
      driver.attach();
      h.route.route = HeadphoneRouteFixture.headphones;
      await driver.headphones.refresh();
    });

    tearDown(() {
      driver.endLoop();
      driver.detach();
      driver.releaseDevice();
    });

    Future<void> readAloudOverOpenRound() async {
      final chat = h.controller.current!.chat!;
      driver.conversation = chat.key;
      driver.awaitingReply = true;
      h.device.playbackDelay = Completer<void>();
      h.gatewayEvent('message.start');
      h.gatewayEvent('message.complete', {'text': 'Long reply read aloud.'});
      await flush();
      expect(h.device.spoken, 'Long reply read aloud.');
      expect(driver.bargeIn.listening, isTrue, reason: 'playback round open');
      expect(driver.bargeIn.listener.phase, ListenPhase.listening);
      expect(h.device.cueCalls, isEmpty);
    }

    test('read-aloud that ends over a listening round plays the ready cue', () async {
      // Control for the test below: the same setup reaches the guard.
      await readAloudOverOpenRound();
      h.device.playbackDelay!.complete();
      await flush();
      expect(h.device.cueCalls, ['ready']);
    });

    test('no ready cue when read-aloud ends while the round is not '
        'listening', () async {
      // Kills m7 (`if (bargeIn.listener.phase == ListenPhase.listening)` ->
      // `if (true)` in the read-aloud settle callback).
      await readAloudOverOpenRound();
      driver.bargeIn.listener.phase = ListenPhase.transcribing;
      h.device.playbackDelay!.complete();
      await flush();
      expect(driver.bargeIn.listening, isTrue, reason: 'the guard was reached');
      expect(h.device.cueCalls, isEmpty);
    });
  });

  group('turn start after a conversation send (t_0d1735b5)', () {
    // The send RPC resolves before the gateway's turn-start event flips the
    // chat busy; the loop must survive that gap.
    late WorkspaceVoiceDriver driver;
    late _Host host;
    var detached = false;

    Future<void> wait(int ms) =>
        Future<void>.delayed(Duration(milliseconds: ms));

    setUp(() async {
      detached = false;
      await h.vadRoute();
      await h.conversationMode(true);
      host = _Host(
        h.controller,
        VoiceInputController(device: h.device),
        VoiceOutputController(h.device),
      );
      driver = WorkspaceVoiceDriver(
        host: host,
        device: h.device,
        backgroundHost: h.background,
        headphoneHost: h.route,
        turnStartGrace: const Duration(seconds: 2),
      );
      driver.attach();
      final chat = h.controller.current!.chat!;
      await h.controller.updateDraft(chat, 'What is the weather?');
      driver.conversation = chat.key;
    });

    tearDown(() {
      driver.endLoop();
      if (!detached) driver.detach();
      driver.releaseDevice();
    });

    test('the grace window is 15 seconds', () {
      expect(WorkspaceVoiceDriver.defaultTurnStartGrace, const Duration(seconds: 15));
    });

    test('a turn that turns busy 500 ms after the send keeps the loop and '
        'opens the listen round', () async {
      final chat = h.controller.current!.chat!;
      host.onSend = () async {
        unawaited(wait(500).then((_) => h.gatewayEvent('message.start')));
      };
      await driver.sendConversationTurn(chat);
      expect(chat.voiceBusy, isFalse, reason: 'the race: not busy yet');
      expect(driver.conversation, chat.key, reason: 'loop survives the send');
      expect(driver.awaitingReply, isTrue);
      await wait(900);
      expect(chat.voiceBusy, isTrue);
      expect(driver.conversation, chat.key);
      expect(driver.bargeIn.listening, isTrue, reason: 'listen round opened');
      expect(driver.loopEnds.entries, isEmpty);
      expect(h.device.cueCalls, isNot(contains('ended')));
      await wait(2000);
      expect(driver.conversation, chat.key, reason: 'no late timeout');
    });

    test('a turn that never starts ends the loop with turnNotRunning after '
        'the grace window', () async {
      final chat = h.controller.current!.chat!;
      await driver.sendConversationTurn(chat);
      await wait(1000);
      expect(driver.conversation, chat.key, reason: 'still inside the window');
      await wait(1500);
      expect(driver.conversation, isNull);
      expect(driver.loopEnds.entries.map((e) => e.reason), ['turnNotRunning']);
      expect(h.device.cueCalls, contains('ended'));
    });

    test('a reply inside the window takes the normal path, no timeout', () async {
      final chat = h.controller.current!.chat!;
      await driver.sendConversationTurn(chat);
      h.gatewayEvent('message.start');
      h.gatewayEvent('message.complete', {'text': 'Sunny.'});
      await wait(300);
      expect(driver.awaitingReply, isFalse, reason: 'the reply was taken');
      await wait(2500);
      expect(
        driver.loopEnds.entries.map((e) => e.reason),
        isNot(contains('turnNotRunning')),
      );
    });

    test('the driver reports the open turn-start wait', () async {
      final chat = h.controller.current!.chat!;
      await driver.sendConversationTurn(chat);
      expect(driver.awaitingTurnStart, isTrue);
      h.gatewayEvent('message.start');
      await wait(50);
      expect(driver.awaitingTurnStart, isFalse);
    });

    test('a finished wait leaves no listener behind (m3)', () async {
      final chat = h.controller.current!.chat!;
      await driver.sendConversationTurn(chat);
      h.gatewayEvent('message.start');
      await wait(100);
      expect(driver.awaitingTurnStart, isFalse);
      expect(driver.bargeIn.listening, isTrue, reason: 'first listen round');
      await driver.bargeIn.close('test');
      expect(driver.bargeIn.listening, isFalse);
      driver.awaitingReply = true;
      h.gatewayEvent('message.delta', {'text': 'more'});
      await wait(100);
      expect(
        driver.bargeIn.listening,
        isFalse,
        reason: 'a leaked wait listener would open a second listen round',
      );
    });

    test('ending the loop drops the wait; a restarted loop is not cut by the '
        'old timer (m4)', () async {
      final chat = h.controller.current!.chat!;
      await driver.sendConversationTurn(chat);
      expect(driver.awaitingTurnStart, isTrue);
      await wait(500);
      driver.endLoop('cancelRecording');
      expect(driver.awaitingTurnStart, isFalse);
      driver.conversation = chat.key;
      driver.awaitingReply = true;
      await wait(2200);
      expect(driver.conversation, chat.key, reason: 'old timer must not fire');
      expect(driver.loopEnds.entries.map((e) => e.reason), [
        'cancelRecording',
      ]);
    });

    test('an open microphone at the end of the window keeps the loop (m7)',
        () async {
      final chat = h.controller.current!.chat!;
      await driver.sendConversationTurn(chat);
      expect(driver.awaitingTurnStart, isTrue);
      await host.voiceInput.start(
        const LocalVoiceInputSettings(language: ''),
        const VoiceDraft(text: '', selectionStart: 0, selectionEnd: 0),
        (_) {},
        createRemote: () => throw StateError('local only'),
      );
      expect(host.voiceInput.active, isTrue);
      await wait(2500);
      expect(driver.conversation, chat.key);
      expect(driver.awaitingTurnStart, isFalse, reason: 'window closed (o3)');
      expect(
        driver.loopEnds.entries.map((e) => e.reason),
        isNot(contains('turnNotRunning')),
      );
    });

    test('read-aloud playing at the end of the window keeps the loop (m7)',
        () async {
      final chat = h.controller.current!.chat!;
      await driver.sendConversationTurn(chat);
      expect(driver.awaitingTurnStart, isTrue);
      h.device.playbackDelay = Completer<void>();
      unawaited(host.voiceOutput.playAudio(Object(), () async => Uint8List(4)));
      await wait(50);
      expect(host.voiceOutput.owner, isNotNull);
      await wait(2500);
      expect(driver.conversation, chat.key);
      expect(driver.awaitingTurnStart, isFalse, reason: 'window closed (o3)');
      expect(
        driver.loopEnds.entries.map((e) => e.reason),
        isNot(contains('turnNotRunning')),
      );
      h.device.playbackDelay!.complete();
      await wait(50);
    });

    test('a turn that starts after a kept loop opens no listen round from '
        'the closed wait (o3)', () async {
      final chat = h.controller.current!.chat!;
      await driver.sendConversationTurn(chat);
      h.device.playbackDelay = Completer<void>();
      unawaited(host.voiceOutput.playAudio(Object(), () async => Uint8List(4)));
      await wait(2600);
      expect(driver.conversation, chat.key);
      expect(driver.awaitingTurnStart, isFalse);
      h.gatewayEvent('message.start');
      await wait(100);
      expect(chat.voiceBusy, isTrue);
      expect(driver.bargeIn.listening, isFalse, reason: 'old wait is closed');
      h.device.playbackDelay!.complete();
      await wait(50);
    });

    test('a second wait replaces the first: one listen round, no listener '
        'left behind (n1)', () async {
      final chat = h.controller.current!.chat!;
      driver.awaitingReply = true;
      driver.openTurnStartWaitForTest(chat);
      driver.openTurnStartWaitForTest(chat);
      expect(driver.awaitingTurnStart, isTrue);
      h.gatewayEvent('message.start');
      await wait(100);
      expect(chat.voiceBusy, isTrue);
      expect(driver.awaitingTurnStart, isFalse);
      expect(driver.bargeIn.listening, isTrue, reason: 'the one listen round');
      await driver.bargeIn.close('test');
      expect(driver.bargeIn.listening, isFalse);
      driver.awaitingReply = true;
      h.gatewayEvent('message.delta', {'text': 'more'});
      await wait(100);
      expect(
        driver.bargeIn.listening,
        isFalse,
        reason: 'the replaced first wait must not listen on',
      );
    });

    test('a loop that ended during the send opens no turn-start wait (n2)',
        () async {
      final chat = h.controller.current!.chat!;
      host.onSend = () async {
        driver.conversation = null;
      };
      await driver.sendConversationTurn(chat);
      expect(chat.voiceBusy, isFalse);
      expect(driver.awaitingReply, isTrue, reason: 'only the key differs');
      expect(driver.awaitingTurnStart, isFalse);
    });

    test('detach drops an open turn-start wait (o4)', () async {
      // Own driver: detach() disposes its controllers, so it runs once here
      // and the group tearDown only handles the shared driver.
      final chat = h.controller.current!.chat!;
      final own = WorkspaceVoiceDriver(
        host: _Host(
          h.controller,
          VoiceInputController(device: h.device),
          VoiceOutputController(h.device),
        ),
        device: h.device,
        backgroundHost: h.background,
        headphoneHost: h.route,
        turnStartGrace: const Duration(seconds: 2),
      );
      own.attach();
      own.conversation = chat.key;
      own.awaitingReply = true;
      own.openTurnStartWaitForTest(chat);
      expect(own.awaitingTurnStart, isTrue);
      own.detach();
      expect(own.awaitingTurnStart, isFalse);
      own.releaseDevice();
    });

    test('a reply taken during the wait ends it; a later busy chat opens no '
        'listen round from it (m8)', () async {
      final chat = h.controller.current!.chat!;
      await driver.sendConversationTurn(chat);
      expect(driver.awaitingTurnStart, isTrue);
      driver.awaitingReply = false;
      h.gatewayEvent('message.start');
      await wait(100);
      expect(chat.voiceBusy, isTrue);
      expect(driver.awaitingTurnStart, isFalse);
      expect(driver.bargeIn.listening, isFalse);
    });

    test('no wait opens when the microphone is already open as the send '
        'returns (t_b46de5ba)', () async {
      final chat = h.controller.current!.chat!;
      host.onSend = () async {
        await host.voiceInput.start(
          const LocalVoiceInputSettings(language: ''),
          const VoiceDraft(text: '', selectionStart: 0, selectionEnd: 0),
          (_) {},
          createRemote: () => throw StateError('local only'),
        );
      };
      await driver.sendConversationTurn(chat);
      expect(host.voiceInput.active, isTrue);
      expect(driver.awaitingTurnStart, isFalse);
    });

    test('no wait opens when read-aloud owns the output as the send returns '
        '(t_b46de5ba)', () async {
      final chat = h.controller.current!.chat!;
      h.device.playbackDelay = Completer<void>();
      host.onSend = () async {
        unawaited(
          host.voiceOutput.playAudio(Object(), () async => Uint8List(4)),
        );
        await wait(50);
      };
      await driver.sendConversationTurn(chat);
      expect(host.voiceOutput.owner, isNotNull);
      expect(driver.awaitingTurnStart, isFalse);
      h.device.playbackDelay!.complete();
      await wait(50);
    });

    test('no wait opens when the reply was already taken as the send '
        'returns (t_b46de5ba)', () async {
      final chat = h.controller.current!.chat!;
      host.onSend = () async => driver.awaitingReply = false;
      await driver.sendConversationTurn(chat);
      expect(driver.awaitingTurnStart, isFalse);
    });

    test('no wait opens when the loop moved to another chat as the send '
        'returns (t_b46de5ba)', () async {
      final chat = h.controller.current!.chat!;
      host.onSend = () async => driver.conversation = null;
      await driver.sendConversationTurn(chat);
      expect(driver.awaitingTurnStart, isFalse);
    });

    test('detaching the driver drops an open wait (t_b46de5ba)', () async {
      final chat = h.controller.current!.chat!;
      await driver.sendConversationTurn(chat);
      expect(driver.awaitingTurnStart, isTrue);
      detached = true;
      driver.detach();
      expect(driver.awaitingTurnStart, isFalse);
    });

    test('the window end does not end a loop whose reply was taken without '
        'a workspace notification (t_b46de5ba)', () async {
      final chat = h.controller.current!.chat!;
      await driver.sendConversationTurn(chat);
      driver.awaitingReply = false;
      await wait(2500);
      expect(driver.conversation, chat.key);
      expect(
        driver.loopEnds.entries.map((e) => e.reason),
        isNot(contains('turnNotRunning')),
      );
    });
  });

  group('loop end reason on a workspace change (t_44a1461f)', () {
    final loop = ProfileSessionKey(
      WorkspaceScope(connectionId: 'c', profileName: 'p'),
      'a',
    );
    final other = ProfileSessionKey(loop.workspace, 'b');
    String? reason({
      ProfileSessionKey? current,
      bool needsUserInput = false,
      bool awaitingReply = true,
      bool awaitingTurnStart = false,
      bool turnEnded = false,
    }) => workspaceLoopEndReason(
      loop: loop,
      current: current,
      needsUserInput: needsUserInput,
      awaitingReply: awaitingReply,
      awaitingTurnStart: awaitingTurnStart,
      turnEnded: turnEnded,
    );

    test('a failed or cancelled chat ends the loop only without an open '
        'turn-start wait (m5)', () {
      expect(reason(current: loop, turnEnded: true), 'workspace:turnEnded');
      expect(
        reason(current: loop, turnEnded: true, awaitingTurnStart: true),
        isNull,
        reason: "the previous turn's state is not this turn's",
      );
      expect(
        reason(current: loop, turnEnded: true, awaitingReply: false),
        isNull,
      );
      expect(reason(current: loop), isNull);
    });

    test('a chat change is silent, needs-input is audible (m6)', () {
      final changed = reason(current: other);
      expect(changed, 'workspace:chatChanged');
      expect(LoopEndLog.explicit(changed!), isTrue, reason: 'no ended cue');
      expect(reason(), 'workspace:chatChanged');
      final input = reason(current: loop, needsUserInput: true);
      expect(input, 'workspace:needsUserInput');
      expect(LoopEndLog.explicit(input!), isFalse, reason: 'ended cue');
      expect(LoopEndLog.explicit('workspace:turnEnded'), isFalse);
    });
  });
}
