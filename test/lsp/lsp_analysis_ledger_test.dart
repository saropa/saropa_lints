/// Unit tests for the language server's analysis ledger: cached
/// diagnostics, freshness stamps and failed-analysis markers.
///
/// Why: a failed re-analysis used to drop the file's cache entry with no
/// trace, so a workspace Fix All omitted it silently; deleted files stayed
/// cached and kept appearing in Fix All summaries. The failure path cannot
/// be triggered on demand through the real server, so its bookkeeping is
/// pinned here.
library;

import 'package:saropa_lints/src/lsp/lsp_analysis_ledger.dart';
import 'package:test/test.dart';

void main() {
  // Two spellings of one Windows file, as the scan and VS Code send them.
  const scanUri = 'file:///D:/p/lib/a.dart';
  const clientUri = 'file:///d%3A/p/lib/a.dart';
  final t0 = DateTime.utc(2026, 12, 3, 10);
  final t1 = t0.add(const Duration(seconds: 5));

  test('a success is cached and current only for its own mtime', () {
    final ledger = LspAnalysisLedger<String>()
      ..recordSuccess(scanUri, ['d1'], t0);
    expect(ledger.diagnosticsFor(clientUri), ['d1']);
    expect(ledger.isCurrent(clientUri, t0), isTrue);
    // A changed mtime (checkout, another tool) makes the entry stale.
    expect(ledger.isCurrent(clientUri, t1), isFalse);
  });

  test('a success without a stamp is never current', () {
    final ledger = LspAnalysisLedger<String>()
      ..recordSuccess(scanUri, ['d1'], null);
    expect(ledger.isCurrent(scanUri, t0), isFalse);
  });

  test('a failure drops the diagnostics but keeps a retry marker', () {
    final ledger = LspAnalysisLedger<String>()
      ..recordSuccess(scanUri, ['d1'], t0)
      ..recordFailure(clientUri);
    expect(ledger.diagnosticsFor(scanUri), isNull);
    expect(ledger.isCurrent(scanUri, t0), isFalse);
    expect(ledger.isFailed(scanUri), isTrue);
    expect(ledger.failedCount, 1);
    // The workspace scope still includes the file, so Fix All retries it.
    expect(ledger.workspaceUris(), [clientUri]);
  });

  test('a later success clears the failure marker', () {
    final ledger = LspAnalysisLedger<String>()
      ..recordFailure(scanUri)
      ..recordSuccess(clientUri, const [], t1);
    expect(ledger.isFailed(scanUri), isFalse);
    expect(ledger.workspaceUris(), hasLength(1));
  });

  test('forget removes cache, stamp and failure marker', () {
    final ledger = LspAnalysisLedger<String>()
      ..recordSuccess(scanUri, ['d1'], t0)
      ..recordFailure('file:///D:/p/lib/b.dart')
      ..forget(clientUri)
      ..forget('file:///D:/p/lib/b.dart');
    expect(ledger.has(scanUri), isFalse);
    expect(ledger.workspaceUris(), isEmpty);
    expect(ledger.failedCount, 0);
  });
}
