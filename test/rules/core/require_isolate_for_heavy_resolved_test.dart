// Behavioral tests: `require_isolate_for_heavy` and `avoid_json_in_main` must be
// silent where there is no Flutter UI thread (server, CLI, pure Dart) and still
// fire in Flutter code. Each case runs the real rule on resolved source.
library;

import 'dart:io';

import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';
import '../../support/safe_delete.dart';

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
    safeDeleteDir(server);
    safeDeleteDir(app);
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

  // Unreadable is not the same as non-Flutter: the rule must keep reporting.
  test('lints when the pubspec cannot be read', () async {
    final root = _project(flutter: false);
    addTearDown(() => safeDeleteDir(root));
    // Invalid UTF-8 makes the pubspec read throw.
    File('${root.path}/pubspec.yaml').writeAsBytesSync([0xC3, 0x28]);
    const code = '''
import 'dart:convert';

Future<void> load(String text) async {
  jsonDecode(text);
}
''';
    expect(await _lines(RequireIsolateForHeavyRule(), code, root), [4]);
  });

  // dart:core members are exempt by declaring library; a user-defined parser
  // returning a primitive is not, however cheap its result type looks.
  test('exempts only dart:core parse and hash', () async {
    const code = '''
class Validator {
  bool parse(String source) => true;
}

Future<void> load(String text, Validator validator) async {
  bool.parse(text);
  Object.hash(text, text);
  validator.parse(text);
}
''';
    expect(await _lines(RequireIsolateForHeavyRule(), code, app), [8]);
  });

  // intl is the one non-SDK exemption. A stand-in package named `intl` is
  // enough, because the rule decides by the declaring library's URI.
  test('exempts parse declared by package:intl', () async {
    final root = _project(flutter: true);
    addTearDown(() => safeDeleteDir(root));
    File('${root.path}/intl/lib/intl.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        'class DateFormat { DateTime parse(String s) => DateTime.now(); }',
      );
    File('${root.path}/.dart_tool/package_config.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '{"configVersion": 2, "packages": ['
        '{"name": "probe", "rootUri": "../", "packageUri": "lib/", '
        '"languageVersion": "3.0"}, '
        '{"name": "intl", "rootUri": "../intl/", "packageUri": "lib/", '
        '"languageVersion": "3.0"}]}',
      );
    const code = '''
import 'package:intl/intl.dart';

Future<void> load(String text) async {
  DateFormat().parse(text);
}
''';
    expect(await _lines(RequireIsolateForHeavyRule(), code, root), isEmpty);
  });

  // avoid_expensive_build shares the cheap-parse predicate.
  test('avoid_expensive_build shares the dart:core-only exemption', () async {
    const code = '''
class Validator {
  bool parse(String source) => true;
}

class StatelessWidget {}

class Page extends StatelessWidget {
  Object build(Validator validator) {
    int.tryParse('1');
    DateTime.parse('2020-01-01');
    return validator.parse('x');
  }
}
''';
    expect(await _lines(AvoidExpensiveBuildRule(), code, app), [11]);
  });

  // The decode sits beside the timer because the rule reads only the nearest
  // function body, not the bodies enclosing a callback.
  test('prefer_binary_format follows the same Flutter gate', () async {
    const code = '''
import 'dart:async';
import 'dart:convert';

void poll(String body) {
  jsonDecode(body);
  Timer.periodic(const Duration(seconds: 1), (_) {});
}
''';
    expect(await _lines(PreferBinaryFormatRule(), code, server), isEmpty);
    expect(await _lines(PreferBinaryFormatRule(), code, app), [5]);
  });

  // Guard the example fixtures: each must still trigger on its BAD cases. The
  // comparison is with the markers, so added cases need no edit here.
  for (final rule in <SaropaLintRule>[
    RequireIsolateForHeavyRule(),
    AvoidJsonInMainRule(),
  ]) {
    final name = rule.code.lowerCaseName;
    test('$name reports the BAD cases in its example fixture', () async {
      final fixture = File(
        'example/lib/performance/${name}_fixture.dart',
      ).readAsStringSync();
      final diags = await runRuleResolved(rule, fixture);
      final marked = '// expect_lint: $name'.allMatches(fixture).length;
      expect(marked, greaterThan(0));
      expect(diags, hasLength(marked));
    });
  }
}
