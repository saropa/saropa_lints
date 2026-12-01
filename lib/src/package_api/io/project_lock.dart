/// Per-project lock for writing `package-api` commands (plan 3.7: exit 75
/// when another run holds it).
///
/// Scope is one project's `.saropa/package_api/.lock` only. The machine-wide
/// slot shared with `saropa_scan` (plan 4.6, decision 11) is NOT approved
/// and deliberately not built here.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// How often a holder refreshes the lock's modification time, so a live
/// holder stays distinguishable from one that crashed.
const Duration lockHeartbeat = Duration(seconds: 10);

/// A lock not refreshed for this long is treated as abandoned by a crashed
/// process and may be taken over. Several heartbeats long so a briefly busy
/// event loop (timers are starved during long synchronous work) or a
/// machine sleep does not make a live holder look dead.
const Duration lockStaleAfter = Duration(minutes: 2);

/// Details of the process holding the lock, for the "waiting on" message.
class LockHolder {
  /// Creates a holder record.
  const LockHolder({this.pid, this.command, this.startedAt});

  /// Reads the lock file content; any field may be missing in a lock
  /// written mid-crash, so all are optional.
  factory LockHolder.fromJson(Object? json) {
    if (json is! Map) return const LockHolder();
    return LockHolder(
      pid: json['pid'] is int ? json['pid'] as int : null,
      command: json['command'] is String ? json['command'] as String : null,
      startedAt: json['startedAt'] is String
          ? DateTime.tryParse(json['startedAt'] as String)
          : null,
    );
  }

  /// Holder process id.
  final int? pid;

  /// Holder subcommand.
  final String? command;

  /// When the holder took the lock.
  final DateTime? startedAt;

  /// One-line description naming pid, command and start time, matching the
  /// wait message `saropa_scan` prints for its own lease.
  String describe() =>
      'another package-api run holds the project lock '
      '(pid ${pid ?? '?'}, command ${command ?? '?'}, '
      'started ${startedAt?.toUtc().toIso8601String() ?? '?'})';
}

/// A held lock; call [release] in a `finally`.
class ProjectLock {
  ProjectLock._(this._file, this._token, this._timer);

  final File _file;
  final String _token;
  final Timer _timer;

  /// Tries once to take the lock at [lockPath] for [command].
  ///
  /// Returns the lock, or the [LockHolder] when another live run holds it
  /// (exactly one of the two is non-null). A stale lock (see
  /// [lockStaleAfter]) is removed and taken over once.
  static Future<({ProjectLock? lock, LockHolder? holder})> tryAcquire(
    String lockPath,
    String command,
  ) async {
    final file = File(lockPath);
    await file.parent.create(recursive: true);
    for (var attempt = 0; attempt < 2; attempt++) {
      final token = _newToken();
      try {
        // Exclusive create is the atomic test-and-set: exactly one process
        // succeeds when several race.
        await file.create(exclusive: true);
      } on FileSystemException {
        // Takeover of an abandoned lock. Bug fixed: two runs that both saw
        // the lock as stale used to both delete it, so the second deleted
        // the first one's FRESH lock and both ran as "exclusive" writers.
        // Now the delete happens only under a takeover guard and only when
        // the file is still the same stale one (see [_takeOver]).
        if (attempt == 0 && await _isStale(file)) {
          final staleToken = await _readToken(file);
          if (await _takeOver(file, staleToken)) continue;
        }
        return (lock: null, holder: await _readHolder(file));
      }
      await file.writeAsString(
        jsonEncode({
          'pid': pid,
          'command': command,
          'startedAt': DateTime.now().toUtc().toIso8601String(),
          'token': token,
        }),
        flush: true,
      );
      final timer = Timer.periodic(lockHeartbeat, (_) => _beat(file, token));
      return (lock: ProjectLock._(file, token, timer), holder: null);
    }
    // Lost the race twice (someone else took over the stale lock first).
    return (lock: null, holder: await _readHolder(file));
  }

  /// Stops the heartbeat and deletes the lock if it is still ours.
  ///
  /// The token check matters: if this run was declared stale and another
  /// run took over, deleting the file would release the other run's lock.
  Future<void> release() async {
    _timer.cancel();
    if (await _tokenMatches(_file, _token)) await _deleteQuietly(_file);
  }

  /// Refreshes the modification time only while the token is still ours,
  /// for the same reason as [release] (the bug `saropa_scan` fixed in its
  /// own heartbeat writer, plan 4.6).
  static Future<void> _beat(File file, String token) async {
    try {
      if (await _tokenMatches(file, token)) {
        await file.setLastModified(DateTime.now());
      }
    } on FileSystemException {
      // A failed heartbeat only risks a takeover after lockStaleAfter; it
      // must never crash the command doing the real work.
    }
  }

  static Future<bool> _tokenMatches(File file, String token) async {
    try {
      final json = jsonDecode(await file.readAsString());
      return json is Map && json['token'] == token;
    } on Object {
      // Unreadable or missing means not provably ours: do not touch it.
      return false;
    }
  }

  static Future<bool> _isStale(File file) async {
    try {
      final age = DateTime.now().difference(await file.lastModified());
      return age > lockStaleAfter;
    } on FileSystemException {
      // Vanished between create and stat: the holder released; retry.
      return true;
    }
  }

  /// Removes the stale lock at [file] when, under an exclusive takeover
  /// guard, it is still stale and still carries [staleToken]. Returns true
  /// when the caller should retry the exclusive create (which stays the
  /// only arbiter of who holds the lock), false when another run is
  /// mid-takeover and this run should report the lock as busy.
  static Future<bool> _takeOver(File file, String? staleToken) async {
    final guard = File('${file.path}.takeover');
    try {
      await guard.create(exclusive: true);
    } on FileSystemException {
      // Another run is taking over right now. A guard left by a run that
      // crashed mid-takeover is cleared for the NEXT attempt only; this
      // run still reports busy, so two runs never proceed on one delete.
      if (await _isStale(guard)) await _deleteQuietly(guard);
      return false;
    }
    try {
      // Re-check under the guard: a run that finished its takeover
      // between our stale check and now has written a fresh lock (new
      // mtime, new token), and that lock must survive.
      final stillStale = await _isStale(file);
      if (stillStale && await _readToken(file) == staleToken) {
        await _deleteQuietly(file);
      }
      return true;
    } finally {
      await _deleteQuietly(guard);
    }
  }

  /// The token in the lock file, or null when it is missing or unreadable.
  static Future<String?> _readToken(File file) async {
    try {
      final json = jsonDecode(await file.readAsString());
      return json is Map && json['token'] is String
          ? json['token'] as String
          : null;
    } on Object {
      // Missing, empty (mid-write) or corrupt: no provable token.
      return null;
    }
  }

  static Future<LockHolder> _readHolder(File file) async {
    try {
      return LockHolder.fromJson(jsonDecode(await file.readAsString()));
    } on Object {
      // A lock being written right now is empty; report an unknown holder.
      return const LockHolder();
    }
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // Already gone; the next exclusive create decides who wins.
    }
  }

  /// Random token so a holder can prove ownership after a takeover.
  static String _newToken() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256),
    ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
