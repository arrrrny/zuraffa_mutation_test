part of 'test_runner.dart';

/// A POSIX launcher that runs [executable] with [prefix] in a new
/// session/process group, so the spawned child's pid is its pgid.
class _SessionLauncher {
  const _SessionLauncher(this.executable, this.prefix);

  final String executable;
  final List<String> prefix;
}

/// Captures stream output while retaining at most the last 64 KiB of text,
/// so a chatty test command cannot grow memory without bound.
class _BoundedCapture {
  static const maxChars = 64 * 1024;
  final _buffer = StringBuffer();

  void write(String chunk) {
    _buffer.write(chunk);
    if (_buffer.length > 2 * maxChars) {
      _trim();
    }
  }

  void _trim() {
    final text = _buffer.toString();
    _buffer
      ..clear()
      ..write(text.substring(text.length - maxChars));
  }

  @override
  String toString() {
    if (_buffer.length > maxChars) {
      _trim();
    }
    return _buffer.toString();
  }
}

/// Drains a process [stream] into [onChunk], decoding UTF-8.
///
/// A process stream may error (pipe reset, broken decoder) before the
/// process exits. The error is reported through [onError] so it is never
/// left unhandled while the exit code is still awaited.
Future<void> drainProcessStream(
  Stream<List<int>> stream,
  void Function(String chunk) onChunk, {
  void Function(Object error, StackTrace stackTrace)? onError,
}) {
  return stream
      .transform(Utf8Decoder(allowMalformed: true))
      .forEach(onChunk)
      .catchError((Object error, StackTrace stackTrace) {
        onError?.call(error, stackTrace);
      });
}

// A subscription-backed drain handle returned by _startDrain.
//
// done completes when the underlying stream closes or errors, or - once
// startGrace is armed - when the grace period elapses, at which point the
// subscription is cancelled (firing onCancel) so an escaped pipe holder
// cannot leak the decoder listener past the grace period.
class _DrainHandle {
  _DrainHandle(this._controller);

  final Completer<void> _controller;
  StreamSubscription<String>? _subscription;
  Timer? _graceTimer;

  // Completes when the stream is done or the armed grace has elapsed.
  Future<void> get done => _controller.future;

  // Arms grace: when it elapses with the stream still open, the subscription
  // is cancelled so an escaped holder cannot leak the listener.
  void startGrace(Duration grace) {
    if (_controller.isCompleted) {
      return;
    }
    _graceTimer?.cancel();
    _graceTimer = Timer(grace, () {
      final subscription = _subscription;
      if (subscription != null) {
        unawaited(subscription.cancel());
      }
      if (!_controller.isCompleted) {
        _controller.complete();
      }
    });
  }

  void _bind(StreamSubscription<String> subscription) =>
      _subscription = subscription;

  void _finish() {
    _graceTimer?.cancel();
    _graceTimer = null;
    if (!_controller.isCompleted) {
      _controller.complete();
    }
  }
}

// Subscribes to stream, decoding UTF-8 and delivering chunks to onChunk.
//
// Unlike drainProcessStream, which keeps the subscription until the stream
// closes, the returned handle can cancel the subscription after drainGrace
// via startGrace, so an escaped stdout/stderr holder cannot leak the listener
// past the grace period.
_DrainHandle _startDrain(
  Stream<List<int>> stream,
  void Function(String chunk) onChunk, {
  void Function(Object error, StackTrace stackTrace)? onError,
}) {
  final handle = _DrainHandle(Completer<void>());
  final subscription = stream
      .transform(Utf8Decoder(allowMalformed: true))
      .listen(
        (String text) => onChunk(text),
        onError: (Object error, StackTrace stackTrace) {
          onError?.call(error, stackTrace);
          handle._finish();
        },
        onDone: () => handle._finish(),
      );
  handle._bind(subscription);
  return handle;
}
