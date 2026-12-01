/// Progress events for `--progress jsonl` (plan 3.7): one JSON object per
/// line on stderr, so stdout stays reserved for the command's result.
///
/// Every component reports through this one type so the extension parses a
/// single event shape regardless of which command is running.
library;

import 'dart:convert';
import 'dart:io';

/// Receives progress from long-running components.
abstract interface class ProgressReporter {
  /// Reports that [phase] has finished [done] of [total] units of work.
  /// [total] is null when the amount of work is not yet known.
  void progress(String phase, {required int done, int? total, String? detail});

  /// Reports a non-fatal problem (e.g. a file that failed to resolve).
  void warning(String message);
}

/// Discards everything; the default when `--progress` is not given.
class SilentProgress implements ProgressReporter {
  /// Creates a silent reporter.
  const SilentProgress();

  @override
  void progress(
    String phase, {
    required int done,
    int? total,
    String? detail,
  }) {}

  @override
  void warning(String message) {}
}

/// Writes JSON lines to a sink (stderr by default).
///
/// Shape: `{"event":"progress","command":..,"phase":..,"done":n,"total":m,
/// "detail":..}` and `{"event":"warning","command":..,"message":..}`.
class JsonlProgress implements ProgressReporter {
  /// Creates a reporter tagged with [command] writing to [sink].
  JsonlProgress(this.command, {IOSink? sink}) : _sink = sink ?? stderr;

  /// Subcommand name, so a consumer running several commands can tell
  /// their events apart.
  final String command;

  final IOSink _sink;

  @override
  void progress(String phase, {required int done, int? total, String? detail}) {
    _emit({
      'event': 'progress',
      'command': command,
      'phase': phase,
      'done': done,
      'total': total,
      if (detail != null) 'detail': detail,
    });
  }

  @override
  void warning(String message) {
    _emit({'event': 'warning', 'command': command, 'message': message});
  }

  /// Writes one compact line; compact (no indent) because JSONL requires
  /// exactly one object per line.
  void _emit(Map<String, Object?> event) => _sink.writeln(jsonEncode(event));
}
