import 'package:flutter_test/flutter_test.dart';
import 'package:wing/fork/search_gate.dart';

// Card t_3a4bf822 item 1. The request-sequence tests live in
// test/chat_browser_data_test.dart ("a short query sends no server search",
// "typing abc quickly sends one search"). Named mutants:
//  - M1 "no minimum": SearchGate.allows returns true for any non-empty query
//    (or the `|| !SearchGate.allows(query)` hook in ChatBrowserData._search is
//    dropped) -> "a" and "ab" hit the gateway (4-10 s each on a loaded server).
//  - M2 "no trim": the length check uses the untrimmed query -> "a  " passes.
//  - M3 "no debounce": the browser's 350 ms timer (`_setQuery` in
//    profile_workspace_browser.dart) is dropped. NOT covered: the data-layer
//    test only drives data.search() directly, where the minimum length (M1)
//    keeps "a" and "ab" off the gateway; it does not exercise the view timer.
void main() {
  test('queries under three characters are not worth a server search', () {
    expect(SearchGate.allows(''), isFalse);
    expect(SearchGate.allows('a'), isFalse);
    expect(SearchGate.allows('ab'), isFalse);
    expect(SearchGate.allows(' ab '), isFalse);
    expect(SearchGate.allows('a  '), isFalse);
    expect(SearchGate.allows('abc'), isTrue);
  });
}
