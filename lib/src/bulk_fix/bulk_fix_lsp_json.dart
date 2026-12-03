/// JSON shapes of the language server's bulk-fix requests.
///
/// The wire contract is mirrored by `extension/src/bulkFix/bulkFixTypes.ts`;
/// change both together. Kept out of `bin/lsp_server.dart` so the shapes
/// can be unit-tested without spawning the server.
library;

import 'bulk_fix_models.dart';

/// Version of the bulk-fix wire contract, advertised in the server's
/// `initialize` capabilities as `experimental.saropaBulkFix`. The client
/// checks it to tell "server too old" apart from "no fixes".
const int bulkFixProtocolVersion = 1;

/// Converts a UTF-16 [offset] in [content] to an LSP position (0-based
/// line and character). Counts `\n` only, so a `\r\n` file keeps the `\r`
/// at the end of the previous line, which is what LSP expects.
Map<String, int> offsetToLspPosition(String content, int offset) {
  var line = 0;
  var lastNewline = -1;
  final clamped = offset.clamp(0, content.length);
  for (var i = 0; i < clamped; i++) {
    if (content.codeUnitAt(i) == 10) {
      line++;
      lastNewline = i;
    }
  }
  return {'line': line, 'character': clamped - lastNewline - 1};
}

/// Wire form of [c]. [contentOf] returns the disk text of an edited file
/// (positions are computed against it) or null when it cannot be read; a
/// candidate touching an unreadable file is not representable and returns
/// null so the caller can report it as unresolved.
Map<String, Object?>? candidateToJson(
  BulkFixCandidate c,
  String? Function(String filePath) contentOf,
) {
  final edits = <Map<String, Object?>>[];
  for (final edit in c.edits) {
    final content = contentOf(edit.filePath);
    if (content == null) return null;
    edits.add({
      'uri': Uri.file(edit.filePath).toString(),
      'range': {
        'start': offsetToLspPosition(content, edit.offset),
        'end': offsetToLspPosition(content, edit.end),
      },
      'newText': edit.replacement,
    });
  }
  return {
    'source': c.source,
    'rule': c.ruleName,
    'uri': Uri.file(c.filePath).toString(),
    'line': c.line,
    'column': c.column,
    'title': c.title,
    'alternatives': c.alternativeCount,
    'edits': edits,
  };
}

/// Wire form of [s]; `reason` is the enum name (`overlap`, `fixFailed`,
/// `unsavedBuffer`, `unresolved`).
Map<String, Object?> skipToJson(BulkFixSkip s) => {
  'rule': s.ruleName,
  'uri': Uri.file(s.filePath).toString(),
  'line': s.line,
  'reason': s.reason.name,
};
