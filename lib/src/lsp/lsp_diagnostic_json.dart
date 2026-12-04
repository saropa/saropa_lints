/// LSP wire form of a saropa_lints finding.
///
/// Moved out of `bin/lsp_server.dart` unchanged when the code-action
/// handling was extracted: published diagnostics and the `diagnostics` of
/// every code action must be built by the same function, or VS Code cannot
/// match an action to its squiggle.
library;

import '../scan/scan_diagnostic.dart';

/// Converts [d] to an LSP Diagnostic map. LSP line/column are 0-based;
/// ScanDiagnostic uses 1-based.
Map<String, dynamic> scanDiagnosticToLsp(ScanDiagnostic d) {
  final range = {
    'start': {'line': d.line - 1, 'character': d.column - 1},
    'end': {'line': d.endLine - 1, 'character': d.endColumn - 1},
  };
  return {
    'range': range,
    'severity': lspSeverity(d.severity),
    'code': d.ruleName,
    'source': 'saropa_lints',
    'message': d.problemMessage ?? d.ruleName,
    // Correction message shown as a related hint when available.
    if (d.correctionMessage != null)
      'relatedInformation': [
        {
          'location': {'uri': Uri.file(d.filePath).toString(), 'range': range},
          'message': d.correctionMessage,
        },
      ],
  };
}

/// Maps ScanDiagnostic severity strings to LSP DiagnosticSeverity ints.
/// LSP: 1=Error, 2=Warning, 3=Information, 4=Hint.
int lspSeverity(String severity) {
  return switch (severity.toUpperCase()) {
    'ERROR' => 1,
    'WARNING' => 2,
    'INFO' => 3,
    _ => 4, // HINT or unknown -> Hint
  };
}
