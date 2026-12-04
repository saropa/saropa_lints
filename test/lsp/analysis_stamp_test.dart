/// Direct tests of the language server's analysis stamps: a file written
/// while it is being analyzed must be seen as stale afterwards.
///
/// Why a unit test: the race (a write landing between the start and the end
/// of one file's analysis) cannot be timed reliably through the spawned
/// server, so the ordering lives in `analyzeWithStamp` and is driven here by
/// an "analysis" callback that performs the write itself.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/bulk_fix/analysis_stamp.dart';
import 'package:test/test.dart';

import '../support/safe_delete.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('saropa_stamp_');
    file = File(p.join(dir.path, 'a.dart'))..writeAsStringSync('void f() {}\n');
    // A fixed past mtime, so the mid-analysis write is distinct even on
    // file systems with coarse (1-2 s) timestamp resolution.
    file.setLastModifiedSync(DateTime(2020));
  });
  tearDown(() => safeDeleteDir(dir));

  test('a write during analysis leaves the result stale', () async {
    // Regression: the stamp was read AFTER analysis, so this write gave the
    // old diagnostics the new mtime and the stale cache was never refreshed.
    final analysis = await analyzeWithStamp(file.path, () async {
      file.writeAsStringSync('// moved\nvoid f() {}\n');
      file.setLastModifiedSync(DateTime(2021));
      return 'diagnostics of the old text';
    });
    expect(analysis.result, 'diagnostics of the old text');
    final current = file.lastModifiedSync();
    expect(
      isAnalysisCurrent(stamp: analysis.stamp, current: current),
      isFalse,
      reason: 'the result describes text that no longer exists',
    );
  });

  test('an undisturbed analysis stays current', () async {
    final analysis = await analyzeWithStamp(file.path, () async => 1);
    expect(
      isAnalysisCurrent(
        stamp: analysis.stamp,
        current: file.lastModifiedSync(),
      ),
      isTrue,
    );
  });

  test('an unreadable file yields no stamp, which is never current', () async {
    final missing = p.join(dir.path, 'missing.dart');
    final analysis = await analyzeWithStamp(missing, () async => 1);
    expect(analysis.stamp, isNull);
    expect(await readFileStamp(missing), isNull);
    expect(
      isAnalysisCurrent(stamp: analysis.stamp, current: DateTime(2020)),
      isFalse,
    );
  });
}
