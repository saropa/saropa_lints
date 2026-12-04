/// Which files belong to the language server's workspace: the files its
/// startup workspace scan analyzes.
///
/// One definition for two users. The scan walks only these files, and a
/// workspace-wide Fix All must cover the same set: a generated or
/// out-of-scope file the user merely opened (and maybe closed) kept its
/// cached findings, so a workspace Fix All edited code the scan never
/// claims (a `.g.dart` file is overwritten by the next build anyway).
library;

import 'package:path/path.dart' as p;

/// True when [relative] (a path relative to the project root) is code-gen
/// output or a build artifact, which the workspace never covers.
///
/// Covers: build_runner (`.g.dart`), freezed (`.freezed.dart`), auto_route
/// (`.gr.dart`), `.dart_tool` and `build/` folders. Same substring tests as
/// the scan always used, so the scan's file set does not change. If a new
/// codegen tool appears, add its suffix here.
bool lspIsGeneratedOrBuildPath(String relative) =>
    relative.contains('.g.dart') ||
    relative.contains('.freezed.dart') ||
    relative.contains('.gr.dart') ||
    relative.contains('.dart_tool') ||
    relative.contains('build${p.separator}');

/// True when [path] is a Dart file the workspace scan would analyze: under
/// one of [scanDirs] (relative to [root]) and not generated or built.
bool lspInWorkspaceScan(
  String path, {
  required String root,
  required List<String> scanDirs,
}) {
  if (!path.endsWith('.dart')) return false;
  final inScanDir = scanDirs.any(
    (dir) => p.isWithin(p.normalize(p.join(root, dir)), p.normalize(path)),
  );
  if (!inScanDir) return false;
  return !lspIsGeneratedOrBuildPath(p.relative(path, from: root));
}
