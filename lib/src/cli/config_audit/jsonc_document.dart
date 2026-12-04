/// One parsed JSONC/JSON file plus everything checks need to report on it.
library;

import 'dart:convert';
import 'dart:io';

import 'jsonc_nodes.dart';
import 'jsonc_parser.dart';
import 'source_text.dart';

/// A config file read from disk: text, tree (when it parsed) and lines.
class JsoncDocument {
  /// Creates a document; [root] is null when [error] is set.
  JsoncDocument({
    required this.relativePath,
    required this.text,
    required this.root,
    this.error,
  }) : lines = LineIndex(text);

  /// Parses [text] (already BOM-stripped) leniently or, if [strict], as JSON.
  factory JsoncDocument.parse(String relativePath, String text, bool strict) {
    try {
      return JsoncDocument(
        relativePath: relativePath,
        text: text,
        root: parseJsonc(text, strict: strict),
      );
    } on JsoncParseException catch (e) {
      // Keep the text and line index so the error itself can be reported
      // at the right line; checks skip documents without a root.
      return JsoncDocument(
        relativePath: relativePath,
        text: text,
        root: null,
        error: e,
      );
    }
  }

  /// Root-relative, `/`-separated path used in findings.
  final String relativePath;

  /// Decoded text the offsets refer to.
  final String text;

  /// Parsed tree, or null when the file is not valid (J)SON.
  final JsonNode? root;

  /// The parse failure, when there was one.
  final JsoncParseException? error;

  /// Offset-to-position index of [text].
  final LineIndex lines;

  /// The root as an object, or null when it is missing or not an object.
  JsonObject? get rootObject {
    final JsonNode? r = root;
    return r is JsonObject ? r : null;
  }
}

/// Reads a VS Code JSONC file (lenient), or returns null when absent.
///
/// Malformed UTF-8 is decoded leniently here: editor config files are not
/// the subject of the encoding check, and a stray byte must not hide the
/// structural findings in the rest of the file. Throws
/// [FileSystemException] when the file exists but cannot be read; the
/// runner records it as skipped.
JsoncDocument? readVsCodeJsonc(String projectPath, String relativePath) {
  final File file = File('$projectPath/$relativePath');
  if (!file.existsSync()) return null;
  final String raw = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
  return JsoncDocument.parse(relativePath, stripBom(raw), false);
}
