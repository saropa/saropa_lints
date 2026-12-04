/// Unit tests of the language server's workspace file set, shared by the
/// startup workspace scan and the workspace-wide Fix All scope.
library;

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/lsp/lsp_workspace_scope.dart';
import 'package:test/test.dart';

void main() {
  final root = p.absolute('proj');
  const dirs = ['lib', 'test'];

  bool inScan(String relative) =>
      lspInWorkspaceScan(p.join(root, relative), root: root, scanDirs: dirs);

  test('a hand-written file under a scan directory is in scope', () {
    expect(inScan(p.join('lib', 'a.dart')), isTrue);
    expect(inScan(p.join('test', 'deep', 'b_test.dart')), isTrue);
  });

  test('generated and build output is out of scope', () {
    // Regression: these were cached when opened and kept after close, so a
    // workspace Fix All edited code the scan never claims.
    expect(inScan(p.join('lib', 'a.g.dart')), isFalse);
    expect(inScan(p.join('lib', 'a.freezed.dart')), isFalse);
    expect(inScan(p.join('lib', 'router.gr.dart')), isFalse);
    expect(inScan(p.join('lib', 'build', 'x.dart')), isFalse);
  });

  test('files outside the scan directories or not Dart are out of scope', () {
    expect(inScan(p.join('bin', 'tool.dart')), isFalse);
    expect(inScan(p.join('example', 'lib', 'main.dart')), isFalse);
    expect(inScan(p.join('lib', 'notes.txt')), isFalse);
    // A sibling folder whose name merely starts with a scan directory.
    expect(inScan(p.join('library', 'a.dart')), isFalse);
  });

  test('the generated-path patterns match the scan exactly', () {
    expect(lspIsGeneratedOrBuildPath(p.join('.dart_tool', 'x.dart')), isTrue);
    expect(lspIsGeneratedOrBuildPath(p.join('lib', 'a.dart')), isFalse);
  });
}
