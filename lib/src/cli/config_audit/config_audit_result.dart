/// Accumulated result of one config-audit run and its two renderings:
/// the JSON document described in `audit_finding.dart` and plain text.
library;

import 'audit_check_ids.dart';
import 'audit_finding.dart';
import 'jsonc_document.dart';

/// Version of the JSON output shape: major on a breaking change, minor on an
/// additive one (1.1.0 added `fileFingerprints`).
const String kConfigAuditSchemaVersion = '1.1.0';

/// Exit code: audit completed, no findings, nothing skipped.
const int kConfigAuditExitClean = 0;

/// Exit code: audit completed with at least one finding.
const int kConfigAuditExitFindings = 1;

/// Exit code: bad command line, bad path, or an I/O error that stopped the
/// run (as opposed to one unreadable file, which is skipped).
const int kConfigAuditExitError = 2;

/// Exit code: no findings, but at least one file or folder could not be
/// read or parsed, so the project was not fully audited.
const int kConfigAuditExitSkipped = 3;

/// Mutable collector filled by the runner, then rendered by the CLI.
class ConfigAuditResult {
  /// Creates an empty result for [root] running the [enabled] checks.
  ConfigAuditResult({required this.root, required this.enabled});

  /// Absolute, normalized project path.
  final String root;

  /// Check ids that ran.
  final Set<String> enabled;

  /// Root-relative paths of every file read.
  final List<String> filesScanned = <String>[];

  /// Files and folders that were not audited, with the reason: editor config
  /// files that are not valid JSONC, and anything that could not be read
  /// (an unreadable ARB file, a folder that could not be listed).
  final List<({String file, String reason})> skippedFiles =
      <({String file, String reason})>[];

  /// Every finding, sorted by the runner.
  final List<AuditFinding> findings = <AuditFinding>[];

  /// Root-relative path -> [textFingerprint] of the text the checks read,
  /// for every editor config file that parsed (the files fixes edit or
  /// depend on). ARB files are left out: they get no fixes, and hashing tens
  /// of megabytes would be wasted work.
  final Map<String, String> fileFingerprints = <String, String>{};

  /// Process exit code for this result: 1 when there are findings, else 3
  /// when something was skipped, else 0.
  ///
  /// Bug fix: a run whose `settings.json` did not parse reported zero
  /// findings and exited 0, so CI and the extension called a project clean
  /// whose config was never checked. Findings win over skips because they
  /// already fail a CI gate; the skipped files are listed in the output
  /// either way.
  int get exitCode {
    if (findings.isNotEmpty) return kConfigAuditExitFindings;
    if (skippedFiles.isNotEmpty) return kConfigAuditExitSkipped;
    return kConfigAuditExitClean;
  }

  /// Records [path] as not audited because of [reason].
  void skip(String path, String reason) =>
      skippedFiles.add((file: path, reason: reason));

  /// Ties [issues] to [doc] and records them.
  void add(JsoncDocument doc, List<AuditIssue> issues) {
    for (final AuditIssue issue in issues) {
      findings.add(AuditFinding(doc.relativePath, doc.lines, issue));
    }
  }

  /// The schema's top-level object (see `audit_finding.dart`).
  ///
  /// `skippedFiles` lists files and folders that were not audited (editor
  /// config that is not valid JSONC, or anything unreadable), as
  /// `{"file", "reason"}`; their checks did not run.
  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': kConfigAuditSchemaVersion,
    'tool': 'config_audit',
    'root': root,
    'checks': <String, bool>{
      for (final String id in kConfigAuditChecks.keys) id: enabled.contains(id),
    },
    'filesScanned': filesScanned,
    'fileFingerprints': fileFingerprints,
    'skippedFiles': <Map<String, String>>[
      for (final ({String file, String reason}) s in skippedFiles)
        <String, String>{'file': s.file, 'reason': s.reason},
    ],
    'summary': _summary(),
    'findings': <Map<String, Object?>>[
      for (final AuditFinding f in findings) f.toJson(),
    ],
  };

  /// Totals by severity and by check, every key present even when zero.
  Map<String, Object?> _summary() {
    final Map<String, int> bySeverity = <String, int>{
      for (final AuditSeverity s in AuditSeverity.values) s.name: 0,
    };
    final Map<String, int> byCheck = <String, int>{
      for (final String id in kConfigAuditChecks.keys) id: 0,
    };
    for (final AuditFinding f in findings) {
      bySeverity[f.issue.severity.name] =
          bySeverity[f.issue.severity.name]! + 1;
      byCheck[f.issue.checkId] = byCheck[f.issue.checkId]! + 1;
    }
    return <String, Object?>{
      'total': findings.length,
      ...bySeverity,
      'byCheck': byCheck,
    };
  }

  /// Human-readable report: one `file:line:col severity [check] message`
  /// line per finding, then a summary line.
  String toText() {
    final StringBuffer out = StringBuffer();
    for (final ({String file, String reason}) s in skippedFiles) {
      out.writeln('Skipped ${s.file}: ${s.reason}');
    }
    for (final AuditFinding f in findings) {
      final ({int line, int column}) at = f.lines.at(f.issue.start);
      final String fixable = f.issue.fix == null ? '' : ' (fix available)';
      out.writeln(
        '${f.file}:${at.line}:${at.column} ${f.issue.severity.name} '
        '[${f.issue.checkId}] ${f.issue.message}$fixable',
      );
    }
    out.write(
      'config_audit: ${findings.length} finding(s) in '
      '${filesScanned.length} file(s) scanned.',
    );
    // Said in the summary too, so a clean-looking last line never hides
    // that part of the project was not audited.
    if (skippedFiles.isNotEmpty) {
      out.write(' ${skippedFiles.length} file(s) skipped (not audited).');
    }
    return out.toString();
  }
}
