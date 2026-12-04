/// Direct tests of the whole-workspace freshness pass behind the Fix All
/// summary: mtimes read in bounded batches, stale and failed files
/// re-analyzed, deleted files forgotten, and a cancel honored between
/// steps, including a cancel still waiting in the server's message queue.
///
/// Why a unit test as well as the end-to-end ones: batching, ordering and
/// cancel timing cannot be observed through the spawned server.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/bulk_fix/analysis_stamp.dart';
import 'package:saropa_lints/src/lsp/lsp_analysis_ledger.dart';
import 'package:saropa_lints/src/lsp/lsp_file_freshness.dart';
import 'package:saropa_lints/src/lsp/lsp_request_cancellation.dart';
import 'package:test/test.dart';

import '../support/safe_delete.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('saropa_fresh_'));
  tearDown(() => safeDeleteDir(dir));

  /// Creates [count] files with a fixed past mtime; returns their URIs.
  List<String> files(int count) => [
    for (var i = 0; i < count; i++)
      Uri.file(
        (File(p.join(dir.path, 'f$i.dart'))
              ..writeAsStringSync('void f$i() {}\n')
              ..setLastModifiedSync(DateTime(2020)))
            .path,
      ).toString(),
  ];

  group('readFileStamps', () {
    test(
      'returns one stamp per path in order, null for a missing file',
      () async {
        final uris = files(fileStampBatchWidth * 2 + 3);
        final paths = [...uris.map((u) => Uri.parse(u).toFilePath()), 'nope'];
        final stamps = (await readFileStamps(paths))!;
        expect(stamps, hasLength(paths.length));
        expect(stamps.take(uris.length), everyElement(DateTime(2020)));
        expect(stamps.last, isNull);
      },
    );

    test('a cancel stops the reads and returns no partial list', () async {
      final paths = [for (final u in files(5)) Uri.parse(u).toFilePath()];
      expect(await readFileStamps(paths, isCanceled: () => true), isNull);
    });
  });

  group('refreshAll', () {
    test('re-analyzes only stale, missing and failed files', () async {
      final uris = files(4);
      final ledger = LspAnalysisLedger<int>()
        ..recordSuccess(uris[0], const [], DateTime(2020)) // current
        ..recordSuccess(uris[1], const [], DateTime(2019)) // stale
        ..recordFailure(uris[2]); // failed: retried
      final analyzed = <String>[];
      final fresh = _freshness(ledger, analyzed);
      expect(await fresh.refreshAll(uris), isTrue);
      // uris[3] has no entry: missing files are analyzed in the summary.
      expect(analyzed, [uris[1], uris[2], uris[3]]);
    });

    test('a deleted file is forgotten, not analyzed', () async {
      final uris = files(1);
      final ledger = LspAnalysisLedger<int>()
        ..recordSuccess(uris[0], const [1], DateTime(2020));
      File(Uri.parse(uris[0]).toFilePath()).deleteSync();
      final analyzed = <String>[];
      final forgotten = <String>[];
      final fresh = _freshness(ledger, analyzed, forgotten: forgotten);
      expect(await fresh.refreshAll(uris), isTrue);
      expect(analyzed, isEmpty);
      expect(forgotten, uris);
    });

    test('a cancel stops between re-analyses', () async {
      final uris = files(3);
      final analyzed = <String>[];
      final fresh = _freshness(LspAnalysisLedger<int>(), analyzed);
      // Canceled once the first analysis has run.
      final finished = await fresh.refreshAll(
        uris,
        isCanceled: () => analyzed.isNotEmpty,
      );
      expect(finished, isFalse);
      expect(analyzed, [uris[0]]);
    });

    test('nothing happens while the analyzer is not ready', () async {
      final analyzed = <String>[];
      final fresh = _freshness(
        LspAnalysisLedger<int>(),
        analyzed,
        ready: false,
      );
      expect(await fresh.refreshAll(files(2)), isTrue);
      expect(analyzed, isEmpty);
    });
  });

  group('LspRequestCancellation', () {
    test('sees a cancel still waiting in the queue', () {
      // Regression: the server handled one message at a time, so a cancel
      // queued behind a running request was only read after it finished.
      final queue = <Map<String, dynamic>>[];
      final cancel = LspRequestCancellation(queue);
      expect(cancel.isCanceled(7), isFalse);
      queue.add({
        'method': r'$/cancelRequest',
        'params': {'id': 7},
      });
      expect(cancel.isCanceled(7), isTrue);
      expect(cancel.isCanceled(8), isFalse);
    });

    test('remembers a handled cancel until the request finishes', () {
      final cancel = LspRequestCancellation(<Map<String, dynamic>>[])
        ..noteCanceled('a');
      expect(cancel.isCanceled('a'), isTrue);
      cancel.finish('a');
      expect(cancel.isCanceled('a'), isFalse);
      expect(cancel.isCanceled(null), isFalse);
    });

    test('forgets the oldest ids past its bound', () {
      final cancel = LspRequestCancellation(<Map<String, dynamic>>[]);
      for (var i = 0; i < 300; i++) {
        cancel.noteCanceled(i);
      }
      expect(cancel.isCanceled(0), isFalse);
      expect(cancel.isCanceled(299), isTrue);
    });
  });
}

/// Freshness over [ledger] that records analyzed URIs in [analyzed] and
/// forgotten ones in [forgotten]; a "successful" analysis stamps the file
/// with its current mtime, like the server.
LspFileFreshness<int> _freshness(
  LspAnalysisLedger<int> ledger,
  List<String> analyzed, {
  List<String>? forgotten,
  bool ready = true,
}) => LspFileFreshness<int>(
  ledger,
  LspFreshnessHooks(
    isReady: () => ready,
    uriToPath: (uri) => Uri.parse(uri).toFilePath(),
    analyze: (uri) async {
      analyzed.add(uri);
      final path = Uri.parse(uri).toFilePath();
      ledger.recordSuccess(uri, const [], await readFileStamp(path));
    },
    forgetIfDeleted: (uri) async {
      forgotten?.add(uri);
      ledger.forget(uri);
    },
  ),
);
