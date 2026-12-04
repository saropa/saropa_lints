/// End-to-end tests for the config-audit runner, JSON output and options
/// file, all on synthetic temp projects. The executable's exit codes are in
/// `config_audit_cli_test.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/cli/config_audit/arb_files.dart';
import 'package:saropa_lints/src/cli/config_audit/audit_check_ids.dart';
import 'package:saropa_lints/src/cli/config_audit/audit_finding.dart';
import 'package:saropa_lints/src/cli/config_audit/audit_options.dart';
import 'package:saropa_lints/src/cli/config_audit/audit_runner.dart';
import 'package:saropa_lints/src/cli/config_audit/config_audit_result.dart';
import 'package:saropa_lints/src/cli/config_audit/source_text.dart';
import 'package:test/test.dart';

import '../../support/safe_delete.dart';
import 'audit_test_support.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('saropa_cfg_'));
  tearDown(() => safeDeleteDir(root));

  test('runs every check and emits the documented JSON shape', () {
    writeProjectFiles(root, kSampleProject);
    final Map<String, Object?> json = runConfigAudit(
      root.path,
      <String>{},
    ).toJson();
    expect(json['schemaVersion'], kConfigAuditSchemaVersion);
    final Map<String, Object?> byCheck =
        (json['summary']! as Map<String, Object?>)['byCheck']!
            as Map<String, Object?>;
    expect(byCheck[kDuplicateJsonKeys], 1);
    expect(byCheck[kMisplacedDartLaunchSetting], 1);
    // Unknown `nom` and missing `name` against the template.
    expect(byCheck[kArbIcuAndEncodingHealth], 2);
    final List<Object?> findings = json['findings']! as List<Object?>;
    final Map<String, Object?> dup = findings
        .cast<Map<String, Object?>>()
        .firstWhere(
          (Map<String, Object?> f) => f['checkId'] == kDuplicateJsonKeys,
        );
    expect(dup['file'], '.vscode/settings.json');
    expect(
      <Object?>[dup['line'], dup['column'], dup['offset']],
      <Object?>[2, 3, 4],
    );
    expect(dup['fix'], isA<Map<String, Object?>>());
    expect(jsonDecode(jsonEncode(json)), isA<Map<String, Object?>>());
  });

  // The extension verifies a fix's dependsOn files against these values, so
  // they must hash exactly the text read, for parsed editor config only.
  test('fileFingerprints cover parsed editor config files only', () {
    writeProjectFiles(root, kSampleProject);
    final Map<String, Object?> prints =
        runConfigAudit(root.path, <String>{}).toJson()['fileFingerprints']!
            as Map<String, Object?>;
    expect(prints.keys, <String>[
      '.vscode/settings.json',
      '.vscode/launch.json',
    ]);
    expect(
      prints['.vscode/settings.json'],
      textFingerprint(kSampleProject['.vscode/settings.json']!),
    );
    writeProjectFiles(root, <String, String>{
      '.vscode/settings.json': '{"a": ',
    });
    final ConfigAuditResult broken = runConfigAudit(root.path, <String>{});
    // Unparsable: no checks ran on it, so nothing may depend on its text.
    expect(broken.fileFingerprints.keys, <String>['.vscode/launch.json']);
  });

  // Fixed vectors shared with the extension's cliTextFingerprint test
  // (configAuditText.test.ts); both sides must produce identical strings.
  test('textFingerprint matches the cross-language reference vectors', () {
    expect(textFingerprint(''), 'utf16-fnv1a32:0:811c9dc5');
    expect(textFingerprint('{"a": 1}'), 'utf16-fnv1a32:8:d492a4df');
    expect(textFingerprint('café \u{1F600}\r\n'), 'utf16-fnv1a32:9:01597cba');
  });

  test('disabled checks do not run; unparsable settings are skipped', () {
    writeProjectFiles(root, <String, String>{
      ...kSampleProject,
      '.vscode/settings.json': '{"a": ',
    });
    final ConfigAuditResult r = runConfigAudit(root.path, <String>{
      kArbIcuAndEncodingHealth,
      kMisplacedDartLaunchSetting,
    });
    expect(r.findings, isEmpty);
    expect(r.skippedFiles.single.file, '.vscode/settings.json');
    expect(
      (r.toJson()['checks']! as Map<String, bool>)[kArbIcuAndEncodingHealth],
      isFalse,
    );
    // Regression: zero findings with a skipped file exited 0 ("clean").
    expect(r.exitCode, kConfigAuditExitSkipped);
    expect(r.toText(), contains('1 file(s) skipped'));
  });

  // Regression: an unreadable file threw out of the runner and aborted the
  // whole audit; it is now recorded as skipped and the run continues.
  test('unreadable file is skipped, not fatal', () {
    final ConfigAuditResult r = ConfigAuditResult(
      root: root.path,
      enabled: <String>{},
    );
    final String missing = p.join(root.path, 'gone.arb');
    expect(
      readOrSkip(r, 'gone.arb', () => readArbFile(missing, 'gone.arb')),
      isNull,
    );
    expect(r.skippedFiles.single.file, 'gone.arb');
    expect(r.skippedFiles.single.reason, startsWith('cannot read'));
    expect(r.exitCode, kConfigAuditExitSkipped);
  });

  // Regression: the documented `--path ../my_app` threw ArgumentError.
  test('relative path with .. resolves to an absolute folder', () {
    final String resolved = resolveAuditPath(
      p.join(root.path, 'sub', '..', 'proj'),
    );
    expect(resolved, p.join(root.path, 'proj'));
    expect(p.isAbsolute(resolveAuditPath('../x')), isTrue);
  });

  // Regression: the first template-named file anywhere under the ARB folder
  // was used for every directory. gen-l10n pairs a template only with the
  // ARB files in its own directory, so each directory is compared with its
  // own template, and one without a template is not compared at all.
  test('ARB files are compared only with the template in their directory', () {
    writeProjectFiles(root, <String, String>{
      'l10n.yaml': 'arb-dir: lib/l10n\n',
      'lib/l10n/a/app_en.arb': '{"hi": "Hi {name}"}',
      'lib/l10n/a/app_fr.arb': '{"hi": "Salut {name}"}',
      'lib/l10n/b/app_en.arb': '{"hi": "Hi {who}"}',
      'lib/l10n/b/app_fr.arb': '{"hi": "Salut {who}"}',
      'lib/l10n/c/app_fr.arb': '{"hi": "Salut {nom}"}',
    });
    final ConfigAuditResult r = runConfigAudit(root.path, <String>{});
    expect(r.findings, isEmpty);
    // The same layout with a real mismatch in `b` is still reported there.
    writeProjectFiles(root, <String, String>{
      'lib/l10n/b/app_fr.arb': '{"hi": "Salut {name}"}',
    });
    final ConfigAuditResult bad = runConfigAudit(root.path, <String>{});
    expect(bad.findings.map((AuditFinding f) => f.file).toSet(), <String>{
      'lib/l10n/b/app_fr.arb',
    });
  });

  test('empty project has no findings', () {
    expect(runConfigAudit(root.path, <String>{}).findings, isEmpty);
  });

  group('analysis_options_custom.yaml', () {
    test('reads block and flow lists bounded to the section', () {
      expect(
        parseDisabledChecks(
          'config_audit:\r\n  disabled_checks:\r\n    - a  # why\r\n'
          '    - "b"\r\nother:\r\n  - c\r\n',
        ),
        <String>{'a', 'b'},
      );
      expect(
        parseDisabledChecks('config_audit:\n  disabled_checks: [x, y]\n'),
        <String>{'x', 'y'},
      );
      expect(parseDisabledChecks('other:\n  disabled_checks: [x]\n'), isEmpty);
    });
  });
}
