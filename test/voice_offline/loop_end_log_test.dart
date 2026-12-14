import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:wing/core/services/connection_diagnostics.dart';
import 'package:wing/voice_offline/loop_end_log.dart';

import '../support/voice_workspace_fixture.dart';

/// Card t_2148d2e5 item 2: every end of the conversation loop names its reason.
void main() {
  late List<String> journal;
  setUp(() {
    journal = [];
    connectionDiagnosticSink = journal.add;
  });
  tearDown(() => connectionDiagnosticSink = null);

  test('keeps the last 50 reasons with timestamps and journals each one', () {
    var tick = 0;
    final log = LoopEndLog(clock: () => DateTime.utc(2026, 12, 12, 0, 0, tick++));
    for (var i = 0; i < 60; i++) {
      log.record('r$i');
    }
    expect(log.entries, hasLength(LoopEndLog.capacity));
    expect(log.entries.first.reason, 'r10');
    expect(log.entries.last.reason, 'r59');
    expect(log.entries.last.at, DateTime.utc(2026, 12, 12, 0, 0, 59));
    expect(journal, hasLength(60));
    expect(journal.last, contains('"event":"voice.loop_end"'));
    expect(journal.last, contains('"reason":"r59"'));
  });

  test('only the user\'s own actions are explicit', () {
    for (final r in ['cancelRecording', 'stopSpeech', 'modeOff', 'background:notification', 'workspace:chatChanged']) {
      expect(LoopEndLog.explicit(r), isTrue, reason: r);
    }
    for (final r in ['background:idleTimeout', 'error', 'notice', 'canContinue:voiceBusy', 'background:call', 'workspace:needsUserInput', 'workspace:turnEnded', 'turnNotRunning']) {
      expect(LoopEndLog.explicit(r), isFalse, reason: r);
    }
  });

  group('workspace', () {
    late VoiceWorkspaceHarness h;
    setUp(() async {
      h = VoiceWorkspaceHarness();
      await h.setUp();
    });
    tearDown(() => h.tearDown());

    testWidgets('a native idle timeout stop is recorded as its reason', (tester) async {
      await h.vadConversationTurn(tester);
      journal.clear();
      h.background.stop('idleTimeout');
      await h.settle(tester);
      expect(
        journal.where((l) => l.contains('"reason":"background:idleTimeout"')),
        hasLength(1),
      );
    });

    testWidgets('Cancel recording keeps the loop and records no end', (tester) async {
      // A dictation round is open (no listen round), so the control exists.
      await h.listenTurn(false);
      await h.vadRoute();
      await h.conversationMode(true);
      await h.show(tester);
      await tester.tap(find.byTooltip('Dictate message'));
      await h.settle(tester);
      journal.clear();
      await tester.tap(find.byTooltip('Cancel recording'));
      await h.settle(tester);
      expect(h.vadStarts(), 2, reason: 'Cancel reopened a round: loop alive');
      expect(journal.where((l) => l.contains('voice.loop_end')), isEmpty);
    });

    testWidgets('a failed read-aloud is journaled as speechNotFinished and plays '
        'the ended tone', (tester) async {
      // Kills m8: endLoop('speechNotFinished') -> endLoop('cancel'). 'cancel'
      // is an explicit reason, so the mutant would both journal the wrong
      // reason and silence the ended tone.
      await h.listenTurn(false);
      h.device.playbackDelay = Completer<void>();
      await h.vadConversationTurn(tester);
      await h.completeReply(tester, 'Short reply.');
      expect(h.device.spoken, 'Short reply.', reason: 'read-aloud is running');
      journal.clear();
      h.device.playbackDelay!.completeError(StateError('playback failed'));
      await h.settle(tester);
      final ends = journal.where((l) => l.contains('voice.loop_end')).toList();
      expect(ends, hasLength(1));
      expect(ends.single, contains('"reason":"speechNotFinished"'));
      expect(h.device.cueCalls, ['ended']);
    });

    testWidgets('a reply that cannot continue names the failed condition', (tester) async {
      await h.vadConversationTurn(tester);
      await h.conversationMode(false);
      journal.clear();
      await h.completeReply(tester, 'Done.');
      final ends = journal.where((l) => l.contains('voice.loop_end')).toList();
      expect(ends, hasLength(1));
      expect(ends.single, contains('"reason":"modeOff"'));
    });
  });
}
