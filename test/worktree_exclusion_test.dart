import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/config/worktree_exclusion.dart';
import 'package:saropa_lints/src/scan/scan_runner.dart';
import 'package:test/test.dart';

/// Positive tests for the opt-in "exclude git worktrees" option: a worktree
/// directory must be skipped when enabled and included when disabled.
void main() {
  late Directory root;

  /// Layout: main/lib/a.dart (real), plus a linked worktree, a submodule and
  /// a plain nested clone, each holding one Dart file.
  setUp(() {
    root = Directory.systemTemp.createTempSync('saropa_worktree_test_');
    void dart(String rel) {
      final f = File(p.join(root.path, rel))..createSync(recursive: true);
      f.writeAsStringSync('void main() {}\n');
    }

    dart('lib/a.dart');
    dart('.claude/worktrees/wt1/lib/b.dart');
    File(p.join(root.path, '.claude/worktrees/wt1/.git')).writeAsStringSync(
      'gitdir: /repo/.git/worktrees/wt1\n',
    );
    dart('vendor/sub/lib/c.dart');
    File(p.join(root.path, 'vendor/sub/.git')).writeAsStringSync(
      'gitdir: ../../.git/modules/sub\n',
    );
    dart('clone/lib/d.dart');
    Directory(p.join(root.path, 'clone/.git')).createSync(recursive: true);
  });

  tearDown(() => root.deleteSync(recursive: true));

  List<String> names(bool exclude) =>
      ScanRunner.discoverDartFiles(root.path, excludeWorktrees: exclude)
          .map(p.basename)
          .toList()
        ..sort();

  test('worktree is detected by a .git file pointing at /worktrees/', () {
    expect(
      isGitWorktreeDir(p.join(root.path, '.claude/worktrees/wt1')),
      isTrue,
    );
    // Submodule `.git` file and ordinary clone `.git` dir are not worktrees.
    expect(isGitWorktreeDir(p.join(root.path, 'vendor/sub')), isFalse);
    expect(isGitWorktreeDir(p.join(root.path, 'clone')), isFalse);
  });

  test('disabled (default): worktree files are discovered', () {
    expect(names(false), ['a.dart', 'b.dart', 'c.dart', 'd.dart']);
  });

  test('enabled: only the worktree is skipped', () {
    expect(names(true), ['a.dart', 'c.dart', 'd.dart']);
  });

  test('yaml key enables it without the flag', () {
    File(p.join(root.path, 'analysis_options_custom.yaml'))
        .writeAsStringSync('exclude_worktrees: true # skip copies\n');
    expect(loadExcludeWorktrees(root.path), isTrue);
    expect(names(false), ['a.dart', 'c.dart', 'd.dart']);
  });

  test('yaml key false or absent leaves it off', () {
    expect(loadExcludeWorktrees(root.path), isFalse);
    File(p.join(root.path, 'analysis_options_custom.yaml'))
        .writeAsStringSync('exclude_worktrees: false\n');
    expect(loadExcludeWorktrees(root.path), isFalse);
  });
}
