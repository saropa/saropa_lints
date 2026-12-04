/// Shared helpers for the config-audit tests: parse an in-memory document,
/// apply a fix's edits (so tests can assert the edited text is still valid
/// JSONC with exactly the intended content), and write synthetic projects.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/cli/config_audit/audit_finding.dart';
import 'package:saropa_lints/src/cli/config_audit/jsonc_document.dart';

/// A project with one finding from each `.vscode` check and an ARB pair
/// whose translation uses `nom` where the template uses `name`.
const Map<String, String> kSampleProject = <String, String>{
  '.vscode/settings.json': '{\n  "a": 1,\n  "a": 2\n}\n',
  '.vscode/launch.json':
      '{"configurations": [{"type": "dart", "sendLogsToClient": true}]}',
  'l10n.yaml': 'arb-dir: lib/l10n\ntemplate-arb-file: app_en.arb\n',
  'lib/l10n/app_en.arb': '{"hi": "Hi {name}"}',
  'lib/l10n/app_fr.arb': '{"hi": "Salut {nom}"}',
};

/// Writes [files] (root-relative `/` path -> content) under [root],
/// creating folders as needed.
void writeProjectFiles(Directory root, Map<String, String> files) {
  files.forEach((String rel, String content) {
    File(p.join(root.path, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
  });
}

/// Parses [text] as a lenient JSONC document named [path].
JsoncDocument jsoncDoc(String text, {String path = '.vscode/settings.json'}) =>
    JsoncDocument.parse(path, text, false);

/// Applies [fix]'s edits to [text], last edit first so offsets stay valid.
String applyFix(String text, AuditFix fix) {
  final List<AuditEdit> edits = <AuditEdit>[...fix.edits]
    ..sort((AuditEdit a, AuditEdit b) => b.start.compareTo(a.start));
  String out = text;
  for (final AuditEdit e in edits) {
    out = out.replaceRange(e.start, e.end, e.newText);
  }
  return out;
}
