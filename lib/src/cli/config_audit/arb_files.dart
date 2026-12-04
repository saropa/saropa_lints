/// ARB discovery and decoding for `arb_icu_and_encoding_health`.
///
/// Discovery is shared with `cross_file unused-l10n` (`l10n.yaml` `arb-dir`,
/// then `lib/l10n`, then `l10n/`). Decoding is strict UTF-8 on purpose: the
/// check exists to catch invalid bytes, and parsing is strict JSON because
/// gen-l10n reads ARB files with `json.decode`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../cross_file_unused_l10n.dart';
import 'audit_check_ids.dart';
import 'audit_finding.dart';
import 'jsonc_document.dart';
import 'source_text.dart';

/// The `l10n.yaml` options the ARB check depends on.
class L10nOptions {
  /// Creates options; defaults match gen-l10n's.
  const L10nOptions({
    this.templateArbFile = 'app_en.arb',
    this.useEscaping = false,
    this.relaxSyntax = false,
  });

  /// Reads `l10n.yaml` at [projectPath]; defaults when absent or malformed.
  factory L10nOptions.load(String projectPath) {
    final File file = File(p.join(projectPath, 'l10n.yaml'));
    if (!file.existsSync()) return const L10nOptions();
    try {
      final Object? doc = loadYaml(file.readAsStringSync());
      if (doc is! YamlMap) return const L10nOptions();
      final Object? template = doc['template-arb-file'];
      return L10nOptions(
        templateArbFile: template is String ? template : 'app_en.arb',
        useEscaping: doc['use-escaping'] == true,
        // Bug fix: relax-syntax was ignored, so a project relying on it got
        // false findings for braces gen-l10n reads as plain text.
        relaxSyntax: doc['relax-syntax'] == true,
      );
    } on Object {
      // A broken l10n.yaml is gen-l10n's to report; fall back to defaults.
      return const L10nOptions();
    }
  }

  /// File name of the template ARB (the placeholder reference).
  final String templateArbFile;

  /// Whether `'` quoting is active in messages.
  final bool useEscaping;

  /// Whether gen-l10n's relaxed syntax is on: a `{` not followed by one of
  /// the template's declared placeholders, and a `}` closing nothing, are
  /// literal text (flutter_tools `Parser.lexIntoTokens`).
  final bool relaxSyntax;
}

/// Result of reading one ARB file: a parsed document, or the issue that
/// stopped it (invalid UTF-8 or invalid JSON) located in [document].
typedef ArbRead = ({JsoncDocument document, AuditIssue? blocking});

/// Absolute ARB paths for [projectPath], sorted for stable output. Folders
/// that cannot be listed go to [onSkipped] instead of aborting the run.
List<String> findArbFiles(String projectPath, ArbSkipHandler onSkipped) =>
    discoverArbPaths(projectPath, null, onSkipped)..sort();

/// Reads one ARB file; [relativePath] is what findings will show.
///
/// Throws [FileSystemException] when the file cannot be read; the runner
/// records that file as skipped and carries on with the rest.
ArbRead readArbFile(String absolutePath, String relativePath) {
  final List<int> bytes = File(absolutePath).readAsBytesSync();
  final String text;
  try {
    text = stripBom(utf8.decode(bytes));
  } on FormatException catch (e) {
    return _invalidUtf8(bytes, relativePath, e.offset ?? 0);
  }
  final JsoncDocument doc = JsoncDocument.parse(relativePath, text, true);
  final int? at = doc.error?.offset;
  if (at == null) return (document: doc, blocking: null);
  final int end = at < text.length ? at + 1 : at;
  return (
    document: doc,
    blocking: AuditIssue(
      checkId: kArbIcuAndEncodingHealth,
      severity: AuditSeverity.error,
      start: at,
      end: end,
      messageKey: 'configAudit.arbHealth.invalidJson',
      message: 'Invalid JSON: ${doc.error!.message}.',
      args: <String, String>{'detail': doc.error!.message},
    ),
  );
}

/// Locates the bad sequence by decoding only the bytes before the point
/// where strict decoding failed, so line and column agree with what an
/// editor shows (it displays the bad sequence as one U+FFFD).
ArbRead _invalidUtf8(List<int> bytes, String relativePath, int byteOffset) {
  final int cut = byteOffset.clamp(0, bytes.length);
  final List<int> head = bytes.sublist(0, cut);
  final String prefix = stripBom(utf8.decode(head, allowMalformed: true));
  final String full = stripBom(utf8.decode(bytes, allowMalformed: true));
  int at = prefix.length;
  // The decoder reports the byte where it noticed the problem; for a
  // truncated multi-byte sequence that is past the sequence's lead byte,
  // which the lenient prefix already shows as a trailing U+FFFD. Point at
  // that U+FFFD rather than at the character after it.
  if (!_isValidUtf8(head) && at > 0) at--;
  at = at.clamp(0, full.length);
  return (
    document: JsoncDocument(relativePath: relativePath, text: full, root: null),
    blocking: AuditIssue(
      checkId: kArbIcuAndEncodingHealth,
      severity: AuditSeverity.error,
      start: at,
      end: at < full.length ? at + 1 : at,
      messageKey: 'configAudit.arbHealth.invalidUtf8',
      message:
          'File is not valid UTF-8 (decoding fails at byte offset '
          '$byteOffset); ARB files must be UTF-8.',
      args: <String, String>{'byteOffset': '$byteOffset'},
    ),
  );
}

/// True when [bytes] decode as strict UTF-8.
bool _isValidUtf8(List<int> bytes) {
  try {
    utf8.decode(bytes);
    return true;
  } on FormatException {
    return false;
  }
}
