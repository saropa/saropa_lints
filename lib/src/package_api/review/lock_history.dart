/// Reading earlier `pubspec.lock` revisions from git, for the first-run
/// review baseline (plan 3.5).
library;

import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

/// How far back history is searched. Bounds the number of `git show` calls
/// for a package that never changed in a long-lived repository.
const int _maxRevisions = 200;

/// Memoized view of one project's lockfile history, so building advice for
/// many packages reads each revision once instead of once per package.
class LockHistory {
  /// Creates a view of the lockfile under [projectRoot].
  LockHistory(this.projectRoot);

  /// Directory holding `pubspec.lock`; may be below the repository root.
  final String projectRoot;

  // Commit hashes touching the lockfile, newest first; loaded on first use.
  List<String>? _revisions;

  // Package versions per commit; a null value marks an unreadable revision.
  final Map<String, Map<String, String>?> _versions = {};

  /// The version of [package] locked before [installedVersion], or null
  /// when there is no git repository, no earlier lockfile, or the package
  /// is new.
  Future<String?> previousVersion(
    String package,
    String installedVersion,
  ) async {
    for (final revision in _revisions ??= await _loadRevisions()) {
      final versions = await _versionsAt(revision);
      // A deleted or unparsable revision says nothing about the package.
      if (versions == null) continue;
      final version = versions[package];
      // Reaching a lockfile without the package means it was added after
      // that point with the current version: there is no previous one.
      if (version == null) return null;
      if (version != installedVersion) return version;
    }
    return null;
  }

  /// Commits that changed `pubspec.lock`, newest first.
  Future<List<String>> _loadRevisions() async {
    final out = await _git([
      'log',
      '--max-count=$_maxRevisions',
      '--format=%H',
      '--',
      'pubspec.lock',
    ]);
    if (out == null) return const [];
    return [
      for (final line in const LineSplitter().convert(out))
        if (line.trim().isNotEmpty) line.trim(),
    ];
  }

  /// Package name to version in the lockfile as of [revision].
  Future<Map<String, String>?> _versionsAt(String revision) async {
    if (_versions.containsKey(revision)) return _versions[revision];
    // `./` makes the path relative to the working directory, which keeps a
    // project in a repository subdirectory (monorepo) readable.
    final text = await _git(['show', '$revision:./pubspec.lock']);
    return _versions[revision] = text == null ? null : _parseLock(text);
  }

  /// Parses lockfile text; null when it is not a readable lockfile (for
  /// example a committed merge conflict).
  Map<String, String>? _parseLock(String text) {
    try {
      final lock = loadYaml(text);
      final packages = lock is YamlMap ? lock['packages'] : null;
      if (packages is! YamlMap) return null;
      return {
        for (final entry in packages.entries)
          if (entry.value case final YamlMap info)
            if (info['version'] != null)
              entry.key.toString(): info['version'].toString(),
      };
    } on YamlException {
      return null;
    }
  }

  /// Runs git in the project and returns stdout, or null on any failure:
  /// git absent, not a repository and unknown path all mean "no history".
  Future<String?> _git(List<String> args) async {
    try {
      final result = await Process.run(
        'git',
        args,
        workingDirectory: projectRoot,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      return result.exitCode == 0 ? result.stdout as String : null;
    } on ProcessException {
      return null;
    }
  }
}
