import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:wing/fork/search_gate.dart';

// Card t_3a4bf822 item 1: server-side chat search sends fewer requests.
// Named mutants:
//  - M1 "no minimum": SearchGate.allows returns true for any non-empty query
//    -> "a" and "ab" hit the gateway (4-10 s each on a loaded server).
//  - M2 "no trim": the length check uses the untrimmed query -> "a  " passes.
//  - M3 "no supersede": SearchGate.run never drops a superseded result ->
//    the slow answer for "abc" overwrites the newer "abcd".
void main() {
  test('queries under three characters never reach the gateway', () {
    expect(SearchGate.allows(''), isFalse);
    expect(SearchGate.allows('a'), isFalse);
    expect(SearchGate.allows('ab'), isFalse);
    expect(SearchGate.allows(' ab '), isFalse);
    expect(SearchGate.allows('abc'), isTrue);
  });

  test('typing "abc" quickly sends one search, not three', () async {
    final sent = <String>[];
    final gate = SearchGate<String>((q) async {
      sent.add(q);
      return q;
    });
    // The browser debounce (350 ms) collapses a/ab/abc to the final call; the
    // gate additionally refuses the short prefixes if they do get through.
    final results = await Future.wait([
      gate.run('a'),
      gate.run('ab'),
      gate.run('abc'),
    ]);
    expect(sent, ['abc']);
    expect(results, [null, null, 'abc']);
  });

  test('a superseded in-flight result is dropped', () async {
    final slow = <String, Completer>{};
    final gate = SearchGate<String>((q) {
      final c = slow[q] = Completer<String>();
      return c.future.then((v) => v as String);
    });
    final first = gate.run('abc');
    final second = gate.run('abcd');
    slow['abcd']!.complete('new');
    slow['abc']!.complete('old');
    expect(await second, 'new');
    expect(await first, isNull);
  });
}
