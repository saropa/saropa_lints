/// Runs the enabled config-audit checks over one project folder.
///
/// Reads `.vscode/settings.json`, `.vscode/launch.json` and the project's
/// ARB files; never writes anything. Each file is parsed once and shared by
/// the checks that need it. ARB files are processed one at a time so a large
/// localization set (tens of megabytes) is never held in memory at once.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'arb_files.dart';
import 'audit_check_ids.dart';
import 'audit_finding.dart';
import 'check_arb_health.dart';
import 'check_duplicate_keys.dart';
import 'check_misplaced_launch.dart';
import 'check_namespaces.dart';
import 'check_redundant_globs.dart';
import 'config_audit_result.dart';
import 'jsonc_document.dart';
import 'source_text.dart';

/// Audits [projectPath] with every check not in [disabled].
ConfigAuditResult runConfigAudit(String projectPath, Set<String> disabled) {
  final ConfigAuditResult result = ConfigAuditResult(
    root: p.normalize(p.absolute(projectPath)),
    enabled: kConfigAuditChecks.keys
        .where((String c) => !disabled.contains(c))
        .toSet(),
  );
  _auditVsCode(result);
  if (result.enabled.contains(kArbIcuAndEncodingHealth)) _auditArb(result);
  result.findings.sort(_byFileThenOffset);
  return result;
}

/// Stable output order: file path, then position.
int _byFileThenOffset(AuditFinding a, AuditFinding b) {
  final int byFile = a.file.compareTo(b.file);
  return byFile != 0 ? byFile : a.issue.start.compareTo(b.issue.start);
}

/// Runs [read] for the file at [relativePath]; when it throws
/// [FileSystemException] (locked, permission denied, deleted after
/// listing), records the file in `skippedFiles` and returns null.
///
/// Bug fix: an unreadable ARB or settings file threw out of the runner and
/// aborted the whole audit. One bad file now costs only that file's checks;
/// other I/O failures still propagate and become exit 2 in the CLI.
T? readOrSkip<T>(
  ConfigAuditResult result,
  String relativePath,
  T Function() read,
) {
  try {
    return read();
  } on FileSystemException catch (e) {
    result.skip(
      relativePath,
      'cannot read: ${e.osError?.message ?? e.message}',
    );
    return null;
  }
}

/// Reads a `.vscode` file, recording it as scanned or skipped.
JsoncDocument? _readVsCode(ConfigAuditResult result, String relativePath) {
  // Explicit type argument: the read itself returns null for an absent file.
  final JsoncDocument? doc = readOrSkip<JsoncDocument?>(
    result,
    relativePath,
    () => readVsCodeJsonc(result.root, relativePath),
  );
  if (doc == null) return null;
  result.filesScanned.add(relativePath);
  final int? at = doc.error?.offset;
  if (at == null) {
    // Fingerprint of exactly the text the checks read, so the extension can
    // tell later whether a file a fix edits or depends on still holds it.
    result.fileFingerprints[relativePath] = textFingerprint(doc.text);
    return doc;
  }
  // Unparsable editor config: report why it was skipped, run nothing on it.
  final ({int line, int column}) pos = doc.lines.at(at);
  result.skip(
    relativePath,
    '${doc.error!.message} at ${pos.line}:${pos.column}',
  );
  return null;
}

/// Runs the four checks that read `settings.json` / `launch.json`.
void _auditVsCode(ConfigAuditResult result) {
  final Set<String> on = result.enabled;
  final bool any = <String>[
    kDuplicateJsonKeys,
    kMisplacedDartLaunchSetting,
    kConflictingExtensionSettingNamespaces,
    kRedundantExcludeGlob,
  ].any(on.contains);
  if (!any) return;
  final JsoncDocument? settings = _readVsCode(result, '.vscode/settings.json');
  final JsoncDocument? launch = _readVsCode(result, '.vscode/launch.json');
  if (settings != null) {
    if (on.contains(kDuplicateJsonKeys)) {
      result.add(settings, checkDuplicateJsonKeys(settings));
    }
    if (on.contains(kConflictingExtensionSettingNamespaces)) {
      result.add(settings, checkConflictingNamespaces(settings));
    }
    if (on.contains(kRedundantExcludeGlob)) {
      result.add(settings, checkRedundantExcludeGlobs(settings));
    }
  }
  if (launch == null) return;
  if (on.contains(kDuplicateJsonKeys)) {
    result.add(launch, checkDuplicateJsonKeys(launch));
  }
  if (on.contains(kMisplacedDartLaunchSetting)) {
    result.add(launch, checkMisplacedDartLaunchSettings(launch, settings));
  }
}

/// Runs the ARB check. Each file is compared with the template in its own
/// directory (read once per directory, before that directory's files).
void _auditArb(ConfigAuditResult result) {
  final L10nOptions options = L10nOptions.load(result.root);
  final List<String> paths = findArbFiles(
    result.root,
    (String dir, String reason) =>
        result.skip(_relative(result.root, dir), 'cannot list: $reason'),
  );
  final Map<String, ArbRunContext> byDir = <String, ArbRunContext>{};
  for (final String path in paths) {
    final ArbRunContext run = byDir.putIfAbsent(
      p.dirname(path),
      () => _templateContext(result.root, p.dirname(path), options),
    );
    final String rel = _relative(result.root, path);
    final ArbRead? read = readOrSkip(result, rel, () => readArbFile(path, rel));
    // Unreadable: already listed in skippedFiles, not as scanned.
    if (read == null) continue;
    result.filesScanned.add(rel);
    final AuditIssue? blocking = read.blocking;
    result.add(
      read.document,
      blocking != null
          ? <AuditIssue>[blocking]
          : checkArbMessages(read.document, run),
    );
  }
}

/// Run context for the ARB files directly in [dir]: the placeholder sets of
/// the template file in that same directory, or none when it is missing,
/// unparsable or unreadable (the main loop reports an unreadable template
/// as skipped, so it is not recorded twice here).
///
/// Bug fix: the first template-named file anywhere under the ARB folder was
/// used for every directory, so translations in another directory (a second
/// package's or feature's `l10n/`) were compared with an unrelated template
/// and got false unknown/missing placeholder findings. gen-l10n reads the
/// template from `arb-dir/template-arb-file` and pairs it only with the
/// `.arb` files listed directly in that same directory.
ArbRunContext _templateContext(String root, String dir, L10nOptions options) {
  final String path = p.join(dir, options.templateArbFile);
  final String rel = _relative(root, path);
  // No template here: nothing to compare with (relax-syntax messages of
  // this directory are then skipped by the check, not guessed).
  if (!File(path).existsSync()) {
    return (options: options, templatePath: '', template: null);
  }
  try {
    final ArbRead read = readArbFile(path, rel);
    final Map<String, TemplateMessage>? template = read.blocking == null
        ? templatePlaceholders(read.document, options)
        : null;
    return (options: options, templatePath: rel, template: template);
  } on FileSystemException {
    return (options: options, templatePath: rel, template: null);
  }
}

/// Root-relative path with `/` separators on every platform.
String _relative(String root, String path) =>
    p.split(p.relative(path, from: root)).join('/');
