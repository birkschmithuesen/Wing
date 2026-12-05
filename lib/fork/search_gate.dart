import 'dart:async';

/// Server-side chat search (`sessions/search`) costs 4-10 s for a short
/// prefix on a loaded gateway, and the gateway answers the requests of one
/// socket one at a time. The gate keeps short prefixes off the wire and
/// drops the result of any search a newer one has superseded.
///
/// Upstream already debounces the field (350 ms); this adds the minimum
/// length and the supersede rule at the request boundary.
class SearchGate<T> {
  SearchGate(this._search);

  /// Shortest query that is worth a server search.
  static const minChars = 3;

  final Future<T> Function(String query) _search;
  int _latest = 0;

  static bool allows(String query) => query.trim().length >= minChars;

  /// Runs the search for [query]. Resolves to null when the query is too
  /// short or a newer [run] superseded it before it finished.
  Future<T?> run(String query) async {
    final ticket = ++_latest;
    if (!allows(query)) return null;
    final result = await _search(query.trim());
    return ticket == _latest ? result : null;
  }
}
