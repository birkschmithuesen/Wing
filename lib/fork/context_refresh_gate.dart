/// Decides whether an automatic context-gauge refresh may send its RPCs now.
///
/// The gateway serialises one socket's requests, so a refresh sent while a
/// reconnect `session.resume` for the same chat is in flight only queues
/// behind a 7-14 s call, and the open/ready paths each fire the same two reads
/// (`session.context_breakdown`, `session.stats`) within seconds of each
/// other. A completed turn (a changed turn revision) always passes; so do
/// callers that do not ask the gate (user refresh, model/route change,
/// compression).
class ContextRefreshGate {
  ContextRefreshGate({
    this.minInterval = const Duration(seconds: 30),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Minimum spacing of automatic refreshes per chat. 30 s: the gauge moves
  /// on a completed turn (which bypasses the gate) and on compression or a
  /// route change (which do not ask the gate), so a stale-by-30-s value is not
  /// distinguishable while a loaded gateway is spared the repeats.
  final Duration minInterval;
  final DateTime Function() _now;
  final _last = <Object, ({DateTime at, int turn})>{};

  /// True when the automatic refresh for [chat] may send its requests; it is
  /// then recorded. [turn] is the chat's turn revision.
  bool allow(Object chat, {int turn = 0, bool resumeInFlight = false}) {
    if (resumeInFlight) return false;
    final now = _now();
    final last = _last[chat];
    if (last != null &&
        last.turn == turn &&
        now.difference(last.at) < minInterval) {
      return false;
    }
    _last[chat] = (at: now, turn: turn);
    return true;
  }
}
