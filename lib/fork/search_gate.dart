/// Server-side chat search (`sessions/search`) costs 4-10 s for a short
/// prefix on a loaded gateway, and the gateway answers the requests of one
/// socket one at a time, so every extra search queues the chat open behind it.
///
/// Upstream already debounces the field (350 ms) and drops the result of a
/// superseded search through its search generation; what it lacks is a
/// minimum length. Titles of loaded chats still match locally below it.
abstract final class SearchGate {
  /// Shortest query that is worth a server search.
  static const minChars = 3;

  static bool allows(String query) => query.trim().length >= minChars;
}
