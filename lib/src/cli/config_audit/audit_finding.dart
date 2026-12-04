/// Finding model of the config audit and its JSON wire shape.
///
/// ## JSON schema (`schemaVersion` 1.1.0)
///
/// `dart run saropa_lints:config_audit --output json` prints one object:
/// ```json
/// {
///   "schemaVersion": "1.1.0",
///   "tool": "config_audit",
///   "root": "<absolute project path>",
///   "checks": {"duplicate_json_keys": true, "...": false},
///   "filesScanned": [".vscode/settings.json", "lib/l10n/app_en.arb"],
///   "fileFingerprints": {".vscode/settings.json": "utf16-fnv1a32:812:0a1b2c3d"},
///   "skippedFiles": [{"file": ".vscode/launch.json", "reason": "..."}],
///   "summary": {"total": 3, "error": 0, "warning": 2, "info": 1, "byCheck": {}},
///   "findings": [ <finding>, ... ]
/// }
/// ```
/// `checks`: every check id -> whether it ran. `skippedFiles`: what was not
/// audited (invalid JSONC, unreadable); with no findings that exits 3, not 0.
/// `fileFingerprints` (1.1.0+): parsed editor config file -> `textFingerprint`
/// of the text read; `dependsOn` files are verified against it. `<finding>`:
///
/// | field | type | meaning |
/// |---|---|---|
/// | `checkId` | string | one of the ids in `audit_check_ids.dart` |
/// | `severity` | string | `error`, `warning` or `info` |
/// | `file` | string | path relative to `root`, `/`-separated |
/// | `line`, `column` | int | 1-based start position |
/// | `endLine`, `endColumn` | int | 1-based end position (exclusive) |
/// | `offset`, `length` | int | UTF-16 code units into the file text |
/// | `messageKey` | string | stable key for localizing the message |
/// | `message` | string | English message (fallback text) |
/// | `args` | object | string values to substitute into the localized message |
/// | `fix` | object? | present only when the edit is safe to apply blindly |
///
/// `fix` is `{"descriptionKey", "description", "dependsOn": [<path>], "edits":
/// [`<edit>`]}`; each ``<edit>`` is `{"offset", "length", "newText", "line",
/// "column", "endLine", "endColumn"}` in the finding's own file. Edits of one
/// fix never overlap; edits of different findings may, so apply one fix, then
/// re-run. `dependsOn`: other files the fix needs unchanged (see [AuditFix]).
///
/// Offsets and columns count UTF-16 code units of the decoded text, leading
/// BOM removed, matching VS Code `TextDocument` offsets. An invalid-UTF-8
/// finding sits at the first bad byte in the text decoded up to it.
library;

import 'source_text.dart';

/// How serious a finding is.
enum AuditSeverity {
  /// The file is broken or a tool will reject it.
  error,

  /// Behavior differs from what the file appears to say.
  warning,

  /// Redundancy or cleanup with no behavior change.
  info,
}

/// One replacement in a file: replace `[start, end)` with [newText].
class AuditEdit {
  /// Creates an edit.
  const AuditEdit(this.start, this.end, this.newText);

  /// Offset of the first replaced code unit.
  final int start;

  /// Offset just past the last replaced code unit.
  final int end;

  /// Replacement text (empty for a deletion).
  final String newText;
}

/// A machine-applicable fix; only attached when applying it cannot change
/// the effective configuration in a way the user did not see coming.
class AuditFix {
  /// Creates a fix.
  const AuditFix({
    required this.descriptionKey,
    required this.description,
    required this.edits,
    this.dependsOn = const <String>[],
  });

  /// Stable localization key of [description].
  final String descriptionKey;

  /// English description of what the fix does.
  final String description;

  /// Non-overlapping edits in the finding's file.
  final List<AuditEdit> edits;

  /// Other files (root-relative) this fix is safe only while unchanged, e.g.
  /// settings.json for a launch.json removal; consumers must re-check them.
  final List<String> dependsOn;
}

/// A finding before it is tied to a file: offsets and message only.
class AuditIssue {
  /// Creates an issue spanning `[start, end)`.
  const AuditIssue({
    required this.checkId,
    required this.severity,
    required this.start,
    required this.end,
    required this.messageKey,
    required this.message,
    this.args = const <String, String>{},
    this.fix,
  });

  /// Check that produced the issue.
  final String checkId;

  /// Severity of the issue.
  final AuditSeverity severity;

  /// Start offset of the highlighted range.
  final int start;

  /// End offset (exclusive) of the highlighted range.
  final int end;

  /// Localization key of [message].
  final String messageKey;

  /// English message.
  final String message;

  /// Values substituted into the localized message.
  final Map<String, String> args;

  /// Optional safe fix.
  final AuditFix? fix;
}

/// An [issue] located in a file; serializes to the schema above.
class AuditFinding {
  /// Ties [issue] to the file at [file] whose positions [lines] indexes.
  const AuditFinding(this.file, this.lines, this.issue);

  /// Root-relative, `/`-separated path.
  final String file;

  /// Line index of the file text the offsets refer to.
  final LineIndex lines;

  /// The located issue.
  final AuditIssue issue;

  /// The schema's `<finding>` object.
  Map<String, Object?> toJson() {
    final AuditFix? fix = issue.fix;
    return <String, Object?>{
      'checkId': issue.checkId,
      'severity': issue.severity.name,
      'file': file,
      ..._range(issue.start, issue.end),
      'offset': issue.start,
      'length': issue.end - issue.start,
      'messageKey': issue.messageKey,
      'message': issue.message,
      'args': issue.args,
      if (fix != null) 'fix': _fixJson(fix),
    };
  }

  /// Start and end positions of `[start, end)` as schema fields.
  Map<String, int> _range(int start, int end) {
    final LineColumn from = lines.at(start);
    final LineColumn to = lines.at(end);
    return <String, int>{
      'line': from.line,
      'column': from.column,
      'endLine': to.line,
      'endColumn': to.column,
    };
  }

  /// The schema's `fix` object.
  Map<String, Object?> _fixJson(AuditFix fix) => <String, Object?>{
    'descriptionKey': fix.descriptionKey,
    'description': fix.description,
    // Always present (often empty) so consumers need no absent-key branch.
    'dependsOn': fix.dependsOn,
    'edits': <Map<String, Object?>>[
      for (final AuditEdit e in fix.edits)
        <String, Object?>{
          'offset': e.start,
          'length': e.end - e.start,
          'newText': e.newText,
          ..._range(e.start, e.end),
        },
    ],
  };
}
