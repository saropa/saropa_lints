/// Tests for [analyzeUnusedL10n]: resilient parsing and key usage detection on temp trees.
///
/// Does not use repo fixtures: each case builds a minimal `lib/l10n` + `lib` layout under
/// a system temp directory and deletes it in `finally` to avoid leaking disk state.
@Tags(['slow'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/cli/cross_file_unused_l10n.dart';
import 'package:test/test.dart';

import '../support/safe_delete.dart';

void main() {
  test(
    'malformed ARB JSON does not throw and yields no keys from that file',
    () async {
      // Arrange: invalid JSON must not abort the scan; that ARB contributes no keys.
      final root = Directory.systemTemp.createTempSync('saropa_l10n_');
      try {
        final l10nDir = Directory(p.join(root.path, 'lib', 'l10n'));
        l10nDir.createSync(recursive: true);
        File(
          p.join(l10nDir.path, 'app_en.arb'),
        ).writeAsStringSync('{ not valid json');

        final r = await analyzeUnusedL10n(projectPath: root.path);
        // Assert: no phantom unused keys; path still recorded for transparency.
        expect(r.unusedKeys, isEmpty);
        expect(r.arbPaths, isNotEmpty);
      } finally {
        // Retry-tolerant cleanup: Windows file handles can linger
        safeDeleteDir(root);
      }
    },
  );

  // Regression: `arb-dir: ""` joined to the project folder (which exists)
  // and recursed into the same l10n.yaml branch forever; a missing folder
  // did the same. Both now fall back to lib/l10n.
  test('empty or missing arb-dir falls back to lib/l10n', () {
    final root = Directory.systemTemp.createTempSync('saropa_l10n_');
    try {
      final l10nDir = Directory(p.join(root.path, 'lib', 'l10n'))
        ..createSync(recursive: true);
      File(p.join(l10nDir.path, 'app_en.arb')).writeAsStringSync('{}');
      final yaml = File(p.join(root.path, 'l10n.yaml'));
      for (final content in ['arb-dir: ""\n', 'arb-dir: nope\n']) {
        yaml.writeAsStringSync(content);
        expect(discoverArbPaths(root.path, null), hasLength(1));
      }
    } finally {
      safeDeleteDir(root);
    }
  });

  // Regression: one folder that could not be listed threw out of the
  // recursive listing and aborted the run; it is now reported and skipped.
  test('unlistable folder is reported, not fatal', () {
    final root = Directory.systemTemp.createTempSync('saropa_l10n_');
    try {
      final skipped = <String>[];
      final found = listArbFilesUnder(
        Directory(p.join(root.path, 'missing')),
        (path, reason) => skipped.add(path),
      );
      expect(found, isEmpty);
      expect(skipped.single, endsWith('missing'));
    } finally {
      safeDeleteDir(root);
    }
  });

  test('valid ARB key used in lib is not reported unused', () async {
    // Arrange: one ARB string key referenced as identifier in Dart source.
    final root = Directory.systemTemp.createTempSync('saropa_l10n_');
    try {
      final l10nDir = Directory(p.join(root.path, 'lib', 'l10n'));
      l10nDir.createSync(recursive: true);
      File(
        p.join(l10nDir.path, 'app_en.arb'),
      ).writeAsStringSync('{"helloWorld": "Hello"}');
      final libDir = Directory(p.join(root.path, 'lib'));
      libDir.createSync(recursive: true);
      File(
        p.join(libDir.path, 'main.dart'),
      ).writeAsStringSync('void main() { final _ = helloWorld; }');

      final r = await analyzeUnusedL10n(projectPath: root.path);
      expect(r.unusedKeys, isEmpty);
    } finally {
      safeDeleteDir(root);
    }
  });
}
