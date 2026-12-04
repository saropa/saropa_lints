// Cross-file **unused l10n** helper: compares ARB message keys against `lib/` + `test/` Dart text.
// Discovery order: explicit `--arb-dir`, `l10n.yaml` `arb-dir`, then `lib/l10n` and `l10n/`.
// Matching is regex word-boundary on the raw key string (fast, heuristic; may miss dynamic lookups).
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/cli/generated_dart_files.dart';
import 'package:yaml/yaml.dart';

/// ARB keys that do not appear as Dart identifiers in project sources.
class UnusedL10nResult {
  const UnusedL10nResult({required this.arbPaths, required this.unusedKeys});

  final List<String> arbPaths;
  final List<String> unusedKeys;

  bool get hasUnused => unusedKeys.isNotEmpty;
}

/// Scans [projectPath] for ARB keys vs `\bkey\b` usage in `lib/` and `test/`.
Future<UnusedL10nResult> analyzeUnusedL10n({
  required String projectPath,
  String? arbDirOverride,
}) async {
  final arbPaths = discoverArbPaths(projectPath, arbDirOverride);
  if (arbPaths.isEmpty) {
    return const UnusedL10nResult(arbPaths: [], unusedKeys: []);
  }

  final keys = <String>{};
  for (final arbPath in arbPaths) {
    keys.addAll(_readArbKeys(arbPath));
  }

  final sources = _readDartSources(projectPath);
  final unused = <String>[];
  for (final key in keys) {
    if (!_isPlausibleL10nKey(key)) continue;
    final pattern = RegExp('\\b${RegExp.escape(key)}\\b');
    var used = false;
    for (final content in sources.values) {
      if (pattern.hasMatch(content)) {
        used = true;
        break;
      }
    }
    if (!used) unused.add(key);
  }
  unused.sort();
  return UnusedL10nResult(
    arbPaths: arbPaths.map((e) => p.relative(e, from: projectPath)).toList(),
    unusedKeys: unused,
  );
}

/// Told about a folder that could not be listed: its [path] and the [reason].
typedef ArbSkipHandler = void Function(String path, String reason);

/// Default [ArbSkipHandler]: a stderr note, so a skipped folder is never silent.
void _warnSkippedFolder(String path, String reason) =>
    stderr.writeln('l10n: skipped unreadable folder $path: $reason');

/// Resolves `.arb` paths from an override, `l10n.yaml`, or conventional folders under [projectPath].
///
/// Public so `config_audit`'s ARB health check finds exactly the same files
/// as `cross_file unused-l10n`; one discovery rule for both tools. A folder
/// that cannot be listed is reported to [onSkipped] and passed over.
List<String> discoverArbPaths(
  String projectPath,
  String? override, [
  ArbSkipHandler onSkipped = _warnSkippedFolder,
]) {
  if (override != null && override.trim().isNotEmpty) {
    final dir = Directory(p.normalize(p.join(projectPath, override)));
    if (dir.existsSync()) return listArbFilesUnder(dir, onSkipped);
  }
  final String? arbDir = _l10nYamlArbDir(projectPath);
  if (arbDir != null) return discoverArbPaths(projectPath, arbDir, onSkipped);
  final candidates = [
    Directory(p.join(projectPath, 'lib', 'l10n')),
    Directory(p.join(projectPath, 'l10n')),
  ];
  final out = <String>[];
  for (final dir in candidates) {
    if (dir.existsSync()) out.addAll(listArbFilesUnder(dir, onSkipped));
  }
  return out;
}

/// The `l10n.yaml` `arb-dir` under [projectPath] when it names an existing
/// folder, else null (no file, malformed file, empty or missing folder).
///
/// Recursing on this value is only safe when it is non-empty and exists:
/// a missing `arb-dir` used to fall through to the same l10n.yaml branch and
/// recurse forever (stack overflow), and an empty one (`arb-dir: ""`) joined
/// to the project folder itself, which exists, and did the same. Both now
/// fall back to the conventional candidates, as gen-l10n's default does.
String? _l10nYamlArbDir(String projectPath) {
  final l10nYaml = File(p.join(projectPath, 'l10n.yaml'));
  if (!l10nYaml.existsSync()) return null;
  try {
    final doc = loadYaml(l10nYaml.readAsStringSync());
    if (doc is! YamlMap) return null;
    final arbDir = doc['arb-dir'] ?? doc['arb_dir'];
    if (arbDir is! String || arbDir.trim().isEmpty) return null;
    final exists = Directory(
      p.normalize(p.join(projectPath, arbDir)),
    ).existsSync();
    return exists ? arbDir : null;
  } on Object catch (e) {
    stderr.writeln('cross_file unused-l10n: skipped malformed l10n.yaml: $e');
    return null;
  }
}

/// `.arb` files under [dir], recursively.
///
/// Bug fix: `listSync(recursive: true)` threw on the first unreadable
/// subfolder and aborted the whole run. Each folder is now listed on its own;
/// one that cannot be listed goes to [onSkipped] and the walk continues.
/// Folders are tracked by resolved path so a symlink cycle cannot loop.
List<String> listArbFilesUnder(Directory dir, ArbSkipHandler onSkipped) {
  final out = <String>[];
  final seen = <String>{};
  final pending = <Directory>[dir];
  while (pending.isNotEmpty) {
    final next = pending.removeLast();
    final List<FileSystemEntity> entries;
    try {
      // Already walked through another link: skip, do not loop.
      if (!seen.add(next.resolveSymbolicLinksSync())) continue;
      entries = next.listSync();
    } on FileSystemException catch (e) {
      onSkipped(next.path, e.osError?.message ?? e.message);
      continue;
    }
    for (final e in entries) {
      if (e is Directory) {
        pending.add(e);
      } else if (e is File && e.path.endsWith('.arb')) {
        out.add(e.path);
      }
    }
  }
  return out;
}

/// Returns user message keys from an ARB JSON map (skips `@meta` entries and malformed files).
Set<String> _readArbKeys(String arbPath) {
  final String text;
  try {
    text = File(arbPath).readAsStringSync();
  } on FileSystemException catch (e) {
    // One unreadable ARB must not abort the whole unused-key report.
    stderr.writeln('cross_file unused-l10n: skipped unreadable $arbPath: $e');
    return const {};
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException catch (e) {
    stderr.writeln('cross_file unused-l10n: malformed JSON in $arbPath: $e');
    return const {};
  }
  if (decoded is! Map) return const {};
  final keys = <String>{};
  for (final entry in decoded.entries) {
    final k = entry.key;
    if (k is! String || k.startsWith('@')) continue;
    keys.add(k);
  }
  return keys;
}

/// Loads non-generated Dart sources under `lib/` and `test/` keyed by absolute path.
Map<String, String> _readDartSources(String projectPath) {
  final out = <String, String>{};
  for (final sub in ['lib', 'test']) {
    final dir = Directory(p.join(projectPath, sub));
    if (!dir.existsSync()) continue;
    for (final e in dir.listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      if (isGeneratedDartPath(e.path)) continue;
      out[e.path] = e.readAsStringSync();
    }
  }
  return out;
}

/// Filters ARB keys to simple identifier shapes so metadata keys do not dominate noise.
bool _isPlausibleL10nKey(String key) {
  if (key.isEmpty) return false;
  return RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(key);
}
