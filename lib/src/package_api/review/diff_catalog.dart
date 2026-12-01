/// Finding the diff files already on disk. Component (d) never computes a
/// diff; it only reads what `package-api diff` wrote.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../io/package_api_paths.dart';

/// A diff file's identity, read from its `<package>@<from>..<to>.json` name.
typedef DiffName = ({String package, String from, String to, String path});

/// Every diff file under [paths], sorted by path. Files whose names do not
/// follow the contract are ignored.
Future<List<DiffName>> listDiffFiles(PackageApiPaths paths) async {
  final directory = Directory(p.join(paths.dir, 'diff'));
  if (!await directory.exists()) return const [];
  final pattern = RegExp(r'^([^@]+)@(.+?)\.\.(.+)\.json$');
  final out = <DiffName>[];
  await for (final entity in directory.list()) {
    if (entity is! File) continue;
    final match = pattern.firstMatch(p.basename(entity.path));
    if (match == null) continue;
    out.add((
      package: match.group(1)!,
      from: match.group(2)!,
      to: match.group(3)!,
      path: entity.path,
    ));
  }
  return out..sort((a, b) => a.path.compareTo(b.path));
}
