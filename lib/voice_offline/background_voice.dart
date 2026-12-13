import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Native side of a conversation that continues with the screen off
/// (spec 2026-10-14 background): a microphone foreground service.
abstract interface class BackgroundVoiceHost {
  /// Starts or stops the hold. Resolves to whether it is held.
  Future<bool> hold(bool on);

  /// Reasons the native side ended the hold on its own:
  /// notification, dismissed, call, activityClosed.
  Stream<String> get stopped;

  /// Shows whether a barge-in listen round has the microphone open.
  Future<void> listening(bool on);

  /// Live-conversation keep-alive: pushes the native idle backstop out
  /// without touching the notification.
  Future<void> touch();
}

class AndroidBackgroundVoiceHost implements BackgroundVoiceHost {
  AndroidBackgroundVoiceHost._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'stopped') return;
      final args = call.arguments;
      _stopped.add(args is Map ? '${args['reason']}' : 'unknown');
    });
  }

  static final instance = AndroidBackgroundVoiceHost._();
  static const _channel = MethodChannel('com.tarkilhk.wing/background_voice');
  final _stopped = StreamController<String>.broadcast();

  @override
  Stream<String> get stopped => _stopped.stream;

  @override
  Future<bool> hold(bool on) async {
    final result = await _channel.invokeMapMethod<String, Object?>('hold', {
      'on': on,
    });
    return result?['held'] == true;
  }

  @override
  Future<void> listening(bool on) =>
      _channel.invokeMethod<void>('listening', {'on': on});

  @override
  Future<void> touch() => _channel.invokeMethod<void>('touch');
}

/// Holds the microphone service while a vad conversation runs, so a lifecycle
/// pause no longer ends it. Calls to the host are serialised; each one
/// applies the latest wish.
class BackgroundVoice {
  BackgroundVoice(
    this._host, {
    required VoidCallback onStopped,
    this.alive,
    this.heartbeat = const Duration(minutes: 2),
  }) {
    _subscription = _host.stopped.listen((reason) {
      if (!_held) return;
      lastStopReason = reason;
      _held = false;
      _want = false;
      _shown = false;
      _syncBeat();
      onStopped();
    });
  }

  final BackgroundVoiceHost _host;

  /// Whether a live conversation (a listen round, a dictation, a read-aloud
  /// or an agent turn in flight) is running on the Dart side. While held and
  /// true, a [heartbeat] keeps the native idle backstop (10 minutes) from
  /// ending the hold; once false the backstop is free to expire an orphan.
  final bool Function()? alive;
  final Duration heartbeat;
  Timer? _beat;
  late final StreamSubscription<String> _subscription;
  Future<void> _queue = Future.value();
  bool _held = false;
  bool _want = false;
  bool _resumed = true;
  bool _disposed = false;
  bool _listening = false;
  bool _shown = false;

  bool get held => _held;

  /// The reason the native side gave for the last stop it ended on its own.
  String? lastStopReason;

  /// Held while Wing is not in the foreground (screen off, other app).
  bool get screenOff => _held && !_resumed;

  /// Completes when every `sync`/`dispose` queued so far has applied.
  Future<void> get settled => _queue;

  void sync({required bool want}) {
    if (_disposed || want == _want) return;
    _want = want;
    _queue = _queue.then((_) => _apply());
  }

  /// A barge-in listen round opened or closed (spec 2026-10-14 background,
  /// D2-b). The notification says so while the hold is active.
  void listening(bool on) {
    if (_disposed || on == _listening) return;
    _listening = on;
    _queue = _queue.then((_) => _show());
  }

  /// Real conversation activity: pushes the native idle deadline out.
  void touch() {
    if (_disposed || !_held) return;
    _queue = _queue.then((_) async {
      if (!_held) return;
      try {
        await _host.touch();
      } on Object {
        // A missed keep-alive is retried by the next event or heartbeat.
      }
    });
  }

  void _syncBeat() {
    if (_held && !_disposed) {
      _beat ??= Timer.periodic(heartbeat, (_) {
        if (alive?.call() ?? false) touch();
      });
    } else {
      _beat?.cancel();
      _beat = null;
    }
  }

  Future<void> _show() async {
    final on = _listening && _held;
    if (on == _shown) return;
    _shown = on;
    try {
      await _host.listening(on);
    } on Object {
      // The text is cosmetic; the hold and the Android indicator stay.
    }
  }

  Future<void> _apply() async {
    final want = _want && !_disposed;
    if (want == _held) return;
    bool held;
    try {
      held = await _host.hold(want);
    } on Object {
      held = false;
    }
    _held = want && held;
    _syncBeat();
    if (!_held) _shown = false;
    await _show();
  }

  /// A detached engine loses its view: voice ends as before.
  bool keepsVoice(AppLifecycleState state) =>
      _held && state != AppLifecycleState.detached;

  void lifecycle(AppLifecycleState state) =>
      _resumed = state == AppLifecycleState.resumed;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _beat?.cancel();
    _beat = null;
    _queue = _queue.then((_) => _apply());
    unawaited(_subscription.cancel());
  }
}
