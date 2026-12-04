/// Editor buffer texts the language server has seen but the disk may not.
///
/// Every quick-fix and Fix All edit is positioned against the file on disk.
/// When the editor buffer holds unsaved edits, those positions can land on
/// the wrong lines, so the server records the latest buffer text per file
/// and refuses to position edits while it differs from disk.
///
/// Extracted from `bin/lsp_server.dart` (behavior unchanged) so codeAction
/// and Fix All share one check and it can be unit-tested.
library;

import 'dart:io';

import 'lsp_document_key.dart';

/// Latest buffer text per [lspDocumentKey], from `didOpen` and `didChange`.
class LspUnsavedBuffers {
  final _texts = <String, String>{};

  /// Records the full text of a `didChange` (full sync: the last content
  /// change carries the whole document). Malformed changes are ignored.
  void recordChange(String uri, Object? contentChanges) {
    if (contentChanges is! List || contentChanges.isEmpty) return;
    final last = contentChanges.last;
    final text = last is Map ? last['text'] : null;
    if (text is String) _texts[lspDocumentKey(uri)] = text;
  }

  /// Records the text a `didOpen` carries. Normally equal to disk (no effect
  /// on the check); differs when VS Code restores an unsaved buffer at
  /// window reload, which arrives only here.
  void recordOpen(String uri, Object? textDocument) {
    final text = textDocument is Map ? textDocument['text'] : null;
    if (text is String) _texts[lspDocumentKey(uri)] = text;
  }

  /// Drops the record of [uri]: after a save the buffer matches disk, and a
  /// close discards any unsaved edits.
  void forget(String uri) => _texts.remove(lspDocumentKey(uri));

  /// The disk content of [filePath], or null when it cannot be read or when
  /// the buffer of [uri] holds unsaved edits that differ from it.
  ///
  /// Comparing text (not just "a didChange arrived") keeps actions available
  /// after an edit is undone back to the saved state. [trace] receives the
  /// reason for a null result.
  Future<String?> readIfSaved(
    String uri,
    String filePath,
    void Function(String message) trace,
  ) async {
    final String disk;
    try {
      disk = await File(filePath).readAsString();
    } on Object catch (e) {
      trace('codeAction: cannot read $filePath: $e');
      return null;
    }
    final buffer = _texts[lspDocumentKey(uri)];
    // Compared with line breaks normalized: VS Code's text model holds one
    // break style per document, so a saved file with mixed CRLF/LF breaks
    // arrives in didOpen/didChange with its breaks unified. The byte-for-byte
    // comparison read every such file as unsaved, and Fix All and codeAction
    // offered nothing for it. CRLF vs LF does not move any (line, character)
    // position, so the disk-based edits still land correctly.
    if (buffer != null && buffer != disk && !sameIgnoringCrlf(buffer, disk)) {
      trace('codeAction: unsaved edits in $filePath, offering nothing');
      return null;
    }
    return disk;
  }
}

/// True when [a] and [b] differ at most in `\r\n` vs `\n` line breaks. A
/// lone `\r` is not normalized: the server's offset-to-position conversion
/// breaks lines on `\n` only while the editor also breaks on a lone `\r`,
/// so such a file must stay "unsaved" rather than get misplaced edits.
bool sameIgnoringCrlf(String a, String b) =>
    a.replaceAll('\r\n', '\n') == b.replaceAll('\r\n', '\n');
