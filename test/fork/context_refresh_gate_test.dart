import 'package:flutter_test/flutter_test.dart';
import 'package:wing/fork/context_refresh_gate.dart';

// Card t_3a4bf822 item 2. The request-sequence tests live in
// test/profile_context_usage_test.dart. Named mutants:
//  - M1 "ignore resume": drop the `resumeInFlight` return -> a refresh during
//    a reconnect resume queues two extra requests behind it.
//  - M2 "no interval": drop the minInterval check -> repeated automatic
//    refreshes send the pair again every time.
//  - M3 "turn does not bypass": drop `last.state == state &&` -> the gauge stays
//    stale after a finished turn.
//  - M4 "shared interval": key the map by a constant -> one chat's refresh
//    throttles every other chat.
//  - M5 "hook dropped": `_refreshContextAuto` in the workspace controller
//    calls refreshContext directly -> duplicates on open are sent again.
void main() {
  var clock = DateTime(2026, 12, 5, 12);
  late ContextRefreshGate gate;
  setUp(() {
    clock = DateTime(2026, 12, 5, 12);
    gate = ContextRefreshGate(now: () => clock);
  });

  test('a refresh during a resume of the chat sends nothing', () {
    expect(gate.allow('a', resumeInFlight: true), isFalse);
    // Nothing was recorded, so the first refresh after the resume passes.
    expect(gate.allow('a'), isTrue);
  });

  test('automatic refreshes are spaced by 30 s per chat', () {
    expect(gate.allow('a'), isTrue);
    clock = clock.add(const Duration(seconds: 29));
    expect(gate.allow('a'), isFalse);
    expect(gate.allow('b'), isTrue);
    clock = clock.add(const Duration(seconds: 1));
    expect(gate.allow('a'), isTrue);
  });

  test('a changed state (turn, model, mode) passes inside the interval', () {
    expect(gate.allow('a', state: 1), isTrue);
    expect(gate.allow('a', state: 1), isFalse);
    expect(gate.allow('a', state: 2), isTrue);
  });

  test('a completed turn still waits out a resume in flight', () {
    expect(gate.allow('a', state: 1), isTrue);
    expect(gate.allow('a', state: 2, resumeInFlight: true), isFalse);
  });
}
