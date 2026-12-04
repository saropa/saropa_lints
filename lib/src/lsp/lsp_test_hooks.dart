/// Test-only fault injection for the standalone language server.
///
/// Why: a failed re-analysis (the analyzer throwing for one file) drops the
/// file's stale diagnostics, keeps a retry marker, clears its squiggles and
/// is reported by the Fix All summary as `failedFiles`. No real input makes
/// the analyzer throw on demand, so that path was only unit-tested through
/// the ledger, never through the server. With the hook enabled, analyzing a
/// file whose text contains [lspTestFailAnalysisMarker] throws, so an
/// end-to-end test can break a file, watch the failure path, and repair it.
///
/// Off unless the server process has [lspTestHooksEnvVar] set to `1`; the
/// extension never sets it, so users cannot trigger it by accident.
library;

import 'dart:io';

/// Environment variable that enables the hooks (value `1`).
const String lspTestHooksEnvVar = 'SAROPA_LSP_TEST_HOOKS';

/// Text that makes the analysis of a file fail while the hooks are on.
const String lspTestFailAnalysisMarker = 'saropa-lsp-test:fail-analysis';

/// Thrown in place of an analyzer failure; a distinct type so it can never
/// be confused with the StateError the server reads as "outside the roots".
class LspInjectedAnalysisFailure implements Exception {
  /// Failure injected for [path].
  const LspInjectedAnalysisFailure(this.path);

  /// File whose analysis was made to fail.
  final String path;

  @override
  String toString() => 'injected analysis failure (test hook): $path';
}

/// Fault-injection switches, read once at server start.
class LspTestHooks {
  /// Hooks enabled when [enabled] is true.
  const LspTestHooks({required this.enabled});

  /// Hooks as configured by the server's environment.
  factory LspTestHooks.fromEnvironment() =>
      LspTestHooks(enabled: Platform.environment[lspTestHooksEnvVar] == '1');

  /// Whether any hook is active.
  final bool enabled;

  /// Throws [LspInjectedAnalysisFailure] when the hooks are on and the file
  /// at [absPath] contains [lspTestFailAnalysisMarker]. A no-op (no file
  /// read) when the hooks are off, so production analysis pays nothing.
  Future<void> beforeAnalysis(String absPath) async {
    if (!enabled) return;
    final String text;
    try {
      text = await File(absPath).readAsString();
    } on FileSystemException {
      // Unreadable: let the real analysis decide what that means.
      return;
    }
    if (text.contains(lspTestFailAnalysisMarker)) {
      throw LspInjectedAnalysisFailure(absPath);
    }
  }
}
