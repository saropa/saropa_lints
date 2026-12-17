/// Single source of truth for the "exclude git worktrees from scans" option.
///
/// A project that uses `git worktree` (including agent tooling that parks
/// checkouts under `.claude/worktrees/` or `.worktrees/`) holds several full
/// copies of its own source inside its tree. Walking them multiplies scan time
/// and reports every finding once per copy. The option is OFF by default so
/// nothing changes for existing users; when ON, every directory that is a
/// linked worktree checkout is pruned from the file walk.
///
/// Detection is by content, not by directory name, so any location works
/// (`.worktrees`, `.claude/worktrees`, a sibling folder symlinked in, ...).
library;

import 'dart:io' show Directory, File, FileSystemException;

import 'package:path/path.dart' as p;

/// Top-level key in `analysis_options_custom.yaml` that turns the option on.
const String kExcludeWorktreesKey = 'exclude_worktrees';

/// CLI flag (scan, project_vibrancy) that turns the option on for one run.
/// The VS Code setting `saropaLints.excludeWorktrees` passes this flag.
const String kExcludeWorktreesFlag = '--exclude-worktrees';

/// Matches `exclude_worktrees: true` at column 0 (the custom file has no
/// `plugins:` wrapper). A trailing comment is allowed. Anything other than a
/// literal `true` leaves the option at its default (off).
final RegExp _excludeWorktreesLine = RegExp(
  '^$kExcludeWorktreesKey:\\s*true\\s*(#.*)?\$',
  multiLine: true,
);

/// Marker git writes into a linked worktree's `.git` file:
/// `gitdir: <main>/.git/worktrees/<name>`. Submodules also use a `.git` FILE
/// but point at `.git/modules/<name>`, so the `worktrees` path segment is what
/// tells the two apart. Submodules are real dependencies of the project and
/// must keep being scanned.
final RegExp _worktreeGitdir = RegExp(r'^gitdir:\s*.*[/\\]worktrees[/\\]');

/// True when [dirPath] is the root of a linked git worktree checkout.
///
/// A linked worktree has a `.git` entry that is a FILE (a pointer to the main
/// repository), whereas a normal clone has a `.git` DIRECTORY. The pointer's
/// target must contain a `worktrees` segment to exclude submodules (see
/// [_worktreeGitdir]). Never throws: an unreadable `.git` file means "not a
/// worktree", so an odd directory is scanned rather than silently dropped.
bool isGitWorktreeDir(String dirPath) {
  final gitPath = p.join(dirPath, '.git');
  // A directory `.git` is an ordinary clone; only a file can be a worktree.
  if (!File(gitPath).existsSync()) return false;
  try {
    // The pointer file is one short line, so reading it whole is cheap.
    final firstLine = File(gitPath).readAsLinesSync().firstOrNull ?? '';
    return _worktreeGitdir.hasMatch(firstLine.trim());
  } on FileSystemException {
    return false;
  }
}

/// Whether `analysis_options_custom.yaml` under [projectRoot] opts in to
/// worktree exclusion. Missing file or key means off (the default).
bool loadExcludeWorktrees(String projectRoot) {
  final file = File(p.join(projectRoot, 'analysis_options_custom.yaml'));
  if (!file.existsSync()) return false;
  try {
    return _excludeWorktreesLine.hasMatch(file.readAsStringSync());
  } on FileSystemException {
    return false;
  }
}

/// Resolves the effective option: the CLI flag wins when present, otherwise the
/// yaml key decides. One function so every walker agrees on precedence.
bool resolveExcludeWorktrees(
  String projectRoot, {
  required bool flagPresent,
}) => flagPresent || loadExcludeWorktrees(projectRoot);

/// Convenience for walkers that hold a [Directory] entry: true when the option
/// is [enabled] AND [dir] is a linked worktree root. Keeping the `enabled`
/// check here means the default-off path costs a single boolean test per
/// directory, with no filesystem access.
bool shouldPruneWorktree(Directory dir, {required bool enabled}) =>
    enabled && isGitWorktreeDir(dir.path);
