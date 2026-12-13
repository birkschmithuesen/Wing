import '../core/services/connection_diagnostics.dart';
import 'barge_in_policy.dart';

/// One recorded end of the hands-free conversation loop.
class LoopEnd {
  const LoopEnd(this.reason, this.at);
  final String reason;
  final DateTime at;
}

/// Why the conversation loop ended (card t_2148d2e5): the last [capacity]
/// reasons stay in memory, and every one goes to the persistent diagnostic
/// journal (`voice.loop_end`, exported with the app's diagnostic logs) and to
/// logcat as `WingBargeIn loop end reason=...`.
class LoopEndLog {
  LoopEndLog({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static const capacity = 50;

  final DateTime Function() _clock;
  final _entries = <LoopEnd>[];

  List<LoopEnd> get entries => List.unmodifiable(_entries);

  void record(String reason) {
    _entries.add(LoopEnd(reason, _clock()));
    if (_entries.length > capacity) _entries.removeAt(0);
    bargeLog('loop end reason=$reason');
    logConnectionDiagnostic('voice.loop_end', details: {'reason': reason});
  }

  /// Reasons that are the user's own explicit action (Stop, Cancel recording,
  /// Stop speech, mode switched off, notification Stop/dismiss). Every other
  /// end of the loop is audible (item 3). The screen's own bare `cancel()` /
  /// `endLoop()` calls (navigation, chat switch, lifecycle) carry the
  /// default reasons below and count as the user's.
  static bool explicit(String reason) => const {
    'cancel',
    'endLoop',
    'workspace:chatChanged',
    'cancelRecording',
    'stopSpeech',
    'modeOff',
    'unspecified',
    'canContinue:modeOff',
    'background:notification',
    'background:dismissed',
    'background:released',
    'background:activityClosed',
  }.contains(reason);
}
