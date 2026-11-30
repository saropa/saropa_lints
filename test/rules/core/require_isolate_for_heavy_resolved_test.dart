// Behavioral tests: `require_isolate_for_heavy` and `avoid_json_in_main` must be
// silent where there is no Flutter UI thread (server, CLI, pure Dart) and still
// fire in Flutter code. Each case runs the real rule on resolved source.
library;

import 'dart:io';

import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Server handler from the bug report: a local (non-literal) value encoded and a
/// request body decoded. SDK imports only, so it resolves in any temp project.
const String _serverCode = '''
import 'dart:convert';
import 'dart:io';

Future<void> handle(HttpRequest request, HttpResponse response) async {
  final result = <String, Object>{'status': 'ok'};
  response.write(jsonEncode(result));
  jsonDecode(await utf8.decoder.bind(request).join());
}
''';

/// A temp project whose pubspec declares (or omits) a Flutter dependency.
Directory _project({required bool flutter}) {
  final dir = Directory.systemTemp.createTempSync('isolate_rule_');
  final dependency = flutter
      ? 'dependencies:\n  flutter:\n    sdk: flutter\n'
      : '';
  File(
    '${dir.path}/pubspec.yaml',
  ).writeAsStringSync('name: probe\n$dependency');
  return dir;
}

/// Lines on which [rule] reports in [code] inside the project at [root].
Future<List<int>> _lines(
  SaropaLintRule rule,
  String code,
  Directory root,
) async {
  final diags = await runRuleResolved(rule, code, projectRoot: root);
  return [for (final d in diags) d.line];
}

void main() {
  late Directory server;
  late Directory app;

  setUpAll(() {
    server = _project(flutter: false);
    app = _project(flutter: true);
  });

  tearDownAll(() {
    // Best effort: Windows can keep a handle on a just-analyzed directory.
    for (final dir in [server, app]) {
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // Leftover temp directory is harmless.
      }
    }
  });

  test('silent on server code in a non-Flutter project', () async {
    expect(
      await _lines(RequireIsolateForHeavyRule(), _serverCode, server),
      isEmpty,
    );
    expect(await _lines(AvoidJsonInMainRule(), _serverCode, server), isEmpty);
  });

  // The server fixture promises that nothing in it lints. The Flutter-project
  // run is the control: it proves the silence comes from the pubspec gate and
  // not from a fixture the rules would never report anyway.
  test('server fixture: silent without Flutter, lints with it', () async {
    final fixture = File(
      'example/lib/performance/require_isolate_for_heavy_server_fixture.dart',
    ).readAsStringSync();
    for (final rule in <SaropaLintRule>[
      RequireIsolateForHeavyRule(),
      AvoidJsonInMainRule(),
    ]) {
      expect(await _lines(rule, fixture, server), isEmpty);
      expect(await _lines(rule, fixture, app), isNotEmpty);
    }
  });

  // The exemption is per project, not per file: `dart:io` server code inside a
  // Flutter project can run on the app's isolate, so it must keep linting.
  test('fires on dart:io server code in a Flutter project', () async {
    expect(await _lines(RequireIsolateForHeavyRule(), _serverCode, app), [
      6,
      7,
    ]);
    // avoid_json_in_main only looks at jsonDecode, hence the single line.
    expect(await _lines(AvoidJsonInMainRule(), _serverCode, app), [7]);
  });

  // A Flutter app file without a Flutter import still runs on the UI isolate.
  test('fires in a Flutter project even with only SDK imports', () async {
    const code =
        "import 'dart:convert';\n"
        'Future<void> load(String body) async { jsonDecode(body); }\n';
    expect(await _lines(RequireIsolateForHeavyRule(), code, app), [2]);
    expect(await _lines(AvoidJsonInMainRule(), code, app), [2]);
  });

  test('fires on a Flutter import regardless of the pubspec', () async {
    const code =
        "import 'package:flutter/material.dart';\n"
        "import 'dart:convert';\n"
        'Future<void> load(String body) async { jsonDecode(body); }\n';
    expect(await _lines(RequireIsolateForHeavyRule(), code, server), [3]);
    expect(await _lines(AvoidJsonInMainRule(), code, server), [3]);
  });

  test('ignores primitive parse, still flags a domain-object parse', () async {
    const code = '''
class Report {
  static Report parse(String source) => Report();
}

Future<void> load(String text) async {
  int.parse(text);
  double.parse(text);
  DateTime.parse(text);
  Uri.parse(text);
  Report.parse(text);
}
''';
    expect(await _lines(RequireIsolateForHeavyRule(), code, app), [10]);
  });
}
