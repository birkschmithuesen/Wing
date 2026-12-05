/// Decides whether a context-gauge refresh may send its RPCs now.
///
/// The gateway serialises one socket's requests, so a refresh sent while a
/// `session.resume` for the same chat is in flight only queues behind a
/// 7-14 s call, and automatic refreshes (route change, compression, ...)
/// repeat the same two reads (`session.context_breakdown`, `session.stats`)
/// within seconds. Explicit user refreshes and refreshes after a completed
/// turn always pass.
class ContextRefreshGate {
  ContextRefreshGate({
    this.minInterval = const Duration(seconds: 30),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Minimum spacing of automatic refreshes per chat. 30 s: the gauge only
  /// moves when a turn completes (which bypasses the gate) or on compression
  /// (also reported through the stream), so a stale-by-30-s value is
  /// indistinguishable to the user while a loaded gateway is spared repeats.
  final Duration minInterval;
  final DateTime Function() _now;
  final _last = <Object, DateTime>{};

  /// True when the refresh for [chat] may send its requests; records it.
  bool allow(
    Object chat, {
    bool userInitiated = false,
    bool turnCompleted = false,
    bool resumeInFlight = false,
  }) {
    final now = _now();
    if (userInitiated) {
      _last[chat] = now;
      return true;
    }
    if (resumeInFlight) return false;
    final last = _last[chat];
    if (!turnCompleted && last != null && now.difference(last) < minInterval) {
      return false;
    }
    _last[chat] = now;
    return true;
  }

  void forget(Object chat) => _last.remove(chat);
}
