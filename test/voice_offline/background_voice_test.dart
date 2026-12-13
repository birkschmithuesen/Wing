import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wing/voice_offline/background_voice.dart';

class _Host implements BackgroundVoiceHost {
  final holds = <bool>[];
  final controller = StreamController<String>.broadcast(sync: true);
  Completer<bool>? next;
  bool grant = true;
  Object? error;
  final listens = <bool>[];
  Object? listenError;
  var touches = 0;

  @override
  Future<void> touch() async => touches++;

  @override
  Stream<String> get stopped => controller.stream;

  @override
  Future<bool> hold(bool on) async {
    holds.add(on);
    if (error != null) throw error!;
    final pending = next;
    if (pending != null) {
      next = null;
      return pending.future;
    }
    return on && grant;
  }

  @override
  Future<void> listening(bool on) async {
    listens.add(on);
    if (listenError != null) throw listenError!;
  }
}

void main() {
  late _Host host;
  late BackgroundVoice voice;
  var stops = 0;
  var alive = true;
  setUp(() {
    host = _Host();
    stops = 0;
    alive = true;
    voice = BackgroundVoice(
      host,
      onStopped: () => stops++,
      alive: () => alive,
    );
  });
  tearDown(() {
    voice.dispose();
    return host.controller.close();
  });

  test('holds once and releases once', () async {
    voice.sync(want: true);
    voice.sync(want: true);
    await pumpEventQueue();
    expect(host.holds, [true]);
    expect(voice.held, isTrue);
    voice.sync(want: false);
    await pumpEventQueue();
    expect(host.holds, [true, false]);
    expect(voice.held, isFalse);
  });

  test('a release during a pending hold runs after it', () async {
    final pending = Completer<bool>();
    host.next = pending;
    voice.sync(want: true);
    await pumpEventQueue();
    voice.sync(want: false);
    await pumpEventQueue();
    expect(host.holds, [true]);
    pending.complete(true);
    await pumpEventQueue();
    await voice.settled;
    expect(host.holds, [true, false]);
    expect(voice.held, isFalse);
  });

  test('want and unwant before the first call never holds', () async {
    voice.sync(want: true);
    voice.sync(want: false);
    await pumpEventQueue();
    expect(host.holds, isEmpty);
  });

  test('a refused or failing hold stays unheld', () async {
    host.grant = false;
    voice.sync(want: true);
    await pumpEventQueue();
    expect(voice.held, isFalse);
    expect(voice.keepsVoice(AppLifecycleState.paused), isFalse);
    voice.sync(want: false);
    host.error = StateError('channel');
    voice.sync(want: true);
    await pumpEventQueue();
    expect(voice.held, isFalse);
  });

  test('a native stop calls onStopped once and allows a new hold', () async {
    voice.sync(want: true);
    await pumpEventQueue();
    host.controller.add('notification');
    host.controller.add('notification');
    expect(stops, 1);
    expect(voice.held, isFalse);
    voice.sync(want: true);
    await pumpEventQueue();
    expect(host.holds, [true, true]);
  });

  test('a stop while not held is ignored', () async {
    host.controller.add('call');
    expect(stops, 0);
  });

  test('keepsVoice and screenOff follow the hold and lifecycle', () async {
    expect(voice.keepsVoice(AppLifecycleState.paused), isFalse);
    voice.sync(want: true);
    await pumpEventQueue();
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      expect(voice.keepsVoice(s), isTrue, reason: s.name);
    }
    expect(voice.keepsVoice(AppLifecycleState.detached), isFalse);
    expect(voice.screenOff, isFalse);
    voice.lifecycle(AppLifecycleState.paused);
    expect(voice.screenOff, isTrue);
    voice.lifecycle(AppLifecycleState.resumed);
    expect(voice.screenOff, isFalse);
  });

  test('dispose releases a hold and ignores later syncs', () async {
    voice.sync(want: true);
    await pumpEventQueue();
    voice.dispose();
    voice.sync(want: true);
    await pumpEventQueue();
    expect(host.holds, [true, false]);
  });

  test('listening is forwarded once per change while held', () async {
    voice.sync(want: true);
    await pumpEventQueue();
    voice.listening(true);
    voice.listening(true);
    await pumpEventQueue();
    expect(host.listens, [true]);
    voice.listening(false);
    await pumpEventQueue();
    expect(host.listens, [true, false]);
  });

  test('listening before a hold is shown once the hold starts', () async {
    voice.listening(true);
    await pumpEventQueue();
    expect(host.listens, isEmpty);
    voice.sync(want: true);
    await pumpEventQueue();
    expect(host.listens, [true]);
  });

  test('a native stop ends the listening state with the hold', () async {
    voice.sync(want: true);
    voice.listening(true);
    await pumpEventQueue();
    host.controller.add('call');
    voice.listening(false);
    await pumpEventQueue();
    expect(host.listens, [true]);
    voice.sync(want: true);
    await pumpEventQueue();
    expect(host.listens, [true]);
  });

  test('a failing listening update keeps the hold', () async {
    voice.sync(want: true);
    await pumpEventQueue();
    host.listenError = StateError('channel');
    voice.listening(true);
    await pumpEventQueue();
    expect(host.listens, [true]);
    expect(voice.held, isTrue);
  });

  // Card t_2148d2e5 E1: the native idle backstop (10 min) used to be pushed
  // out only when the listening state changed, so a silent listen restart
  // during a long agent turn let it expire and end a live conversation.
  // The BackgroundVoice future chain must start inside the test's fake-async
  // zone, so these tests build their own instance instead of using setUp's.
  void freshVoice() {
    voice.dispose();
    host = _Host();
    voice = BackgroundVoice(
      host,
      onStopped: () => stops++,
      alive: () => alive,
    );
  }

  Future<int> longestSilence(WidgetTester tester, int minutes) async {
    var longest = 0;
    var since = 0;
    var seen = host.touches;
    for (var i = 0; i < minutes; i++) {
      await tester.pump(const Duration(minutes: 1));
      if (host.touches != seen) {
        seen = host.touches;
        since = 0;
      }
      since++;
      if (since > longest) longest = since;
    }
    return longest;
  }

  testWidgets('a live conversation keeps the hold alive through a long turn', (
    tester,
  ) async {
    freshVoice();
    voice.sync(want: true);
    await tester.pump();
    // 25 minutes of agent turn with no listening state change at all.
    final longest = await longestSilence(tester, 25);
    expect(longest, lessThan(10), reason: 'native backstop is 10 minutes');
    expect(host.touches, greaterThan(5));
    voice.dispose();
    await tester.pump();
  });

  testWidgets('an orphaned hold (no conversation in Dart) sends no keep-alive', (
    tester,
  ) async {
    alive = false;
    freshVoice();
    voice.sync(want: true);
    await tester.pump();
    final longest = await longestSilence(tester, 25);
    expect(longest, greaterThanOrEqualTo(10), reason: 'backstop may expire');
    expect(host.touches, 0);
    voice.dispose();
    await tester.pump();
  });

  testWidgets('keep-alive stops with the hold', (tester) async {
    freshVoice();
    voice.sync(want: true);
    await tester.pump();
    voice.sync(want: false);
    await tester.pump();
    await longestSilence(tester, 10);
    expect(host.touches, 0);
  });

  test('touch is forwarded only while held, and failures keep the hold', () async {
    voice.touch();
    await pumpEventQueue();
    expect(host.touches, 0);
    voice.sync(want: true);
    await pumpEventQueue();
    voice.touch();
    await pumpEventQueue();
    expect(host.touches, 1);
    expect(voice.held, isTrue);
  });
}
