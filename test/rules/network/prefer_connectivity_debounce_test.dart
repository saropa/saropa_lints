import 'dart:convert';
import 'dart:io';

import 'package:saropa_lints/src/rules/network/connectivity_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';
import '../../support/safe_delete.dart';

/// Behavior of `prefer_connectivity_debounce` on resolved code. The rule
/// matches `Connectivity` by declaring package, so a temp project supplies a
/// stand-in `package:connectivity_plus`.
const _package = '''
class Connectivity {
  Stream<int> get onConnectivityChanged => const Stream.empty();
  Future<int> checkConnectivity() async => 0;
}
''';

const _import = "import 'package:connectivity_plus/connectivity_plus.dart';\n";

const _stubs = '''
class Other {
  Stream<int> get onConnectivityChanged => const Stream.empty();
}
class Timer {
  Timer(Duration d, void Function() f);
}
class User { int id = 0; }
''';

late Directory _project;

/// Writes the stub package and a package config that points at it.
Directory _createProject() {
  final root = Directory.systemTemp.createTempSync('saropa_conn_');
  void write(String path, String content) => File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
  write('connectivity_plus/lib/connectivity_plus.dart', _package);
  write(
    '.dart_tool/package_config.json',
    jsonEncode({
      'configVersion': 2,
      'packages': [
        {
          'name': 'connectivity_plus',
          'rootUri': '../connectivity_plus/',
          'packageUri': 'lib/',
          'languageVersion': '3.11',
        },
      ],
    }),
  );
  return root;
}

Future<List<HarnessDiagnostic>> _run(String code) => runRuleResolved(
  PreferConnectivityDebounceRule(),
  code,
  projectRoot: _project,
);

/// Wraps [body] in a class offering the three update methods.
Future<int> _count(String body) async => (await _run('''
$_import$_stubs
class S {
  int? _last;
  int _seen = 0;
  void setState(void Function() f) {}
  void notifyListeners() {}
  void emit(int v) {}
  void start(User user, int currentId) {
    $body
  }
  void _onChange(int r) { notifyListeners(); }
  void _log(int r) {}
}
''')).length;

/// 1-based lines that directly follow an `expect_lint` marker.
List<int> _markedLines(String source) {
  final lines = source.split('\n');
  return [
    for (var i = 0; i < lines.length; i++)
      if (lines[i].trim().startsWith('// expect_lint:')) i + 2,
  ];
}

void main() {
  setUpAll(() => _project = _createProject());
  tearDownAll(() => safeDeleteDir(_project));

  group('prefer_connectivity_debounce fires', () {
    const cases = <String, String>{
      'setState':
          'Connectivity().onConnectivityChanged.listen((r) { setState(() {}); });',
      'emit via a stored instance':
          'final c = Connectivity(); c.onConnectivityChanged.listen((r) => emit(r));',
      'constant comparison only':
          'Connectivity().onConnectivityChanged.listen((r) { if (r == 0) return; setState(() {}); });',
      'unrelated comparison':
          'Connectivity().onConnectivityChanged.listen((r) { if (user.id == currentId) print(1); setState(() {}); });',
      'method tear-off':
          'Connectivity().onConnectivityChanged.listen(_onChange);',
      'emit parameter':
          'void h(void Function(int) emit) { Connectivity().onConnectivityChanged.listen((r) { emit(r); }); }',
      // Near misses of the compare-then-store de-duplication: the compared
      // value is stored in another field, or the field gets another value.
      're-queried value stored in another field':
          'Connectivity().onConnectivityChanged.listen((_) async { final r = await Connectivity().checkConnectivity(); if (r == _last) return; _seen = r; setState(() {}); });',
      'compared field given another value':
          'Connectivity().onConnectivityChanged.listen((_) async { final r = await Connectivity().checkConnectivity(); if (r == _last) return; _last = _seen; setState(() {}); });',
    };

    cases.forEach((name, code) {
      test(name, () async => expect(await _count(code), 1));
    });
  });

  group('prefer_connectivity_debounce stays silent', () {
    const cases = <String, String>{
      'distinct':
          'Connectivity().onConnectivityChanged.distinct().listen((r) { setState(() {}); });',
      'other operator':
          'Connectivity().onConnectivityChanged.map((r) => r).listen((r) { setState(() {}); });',
      'unrelated class':
          'Other().onConnectivityChanged.listen((r) { setState(() {}); });',
      'no update':
          'Connectivity().onConnectivityChanged.listen((r) { print(r); });',
      'logging tear-off': 'Connectivity().onConnectivityChanged.listen(_log);',
      'manual dedupe':
          'Connectivity().onConnectivityChanged.listen((r) { if (r == _last) return; setState(() {}); });',
      'dedupe through a derived local':
          'Connectivity().onConnectivityChanged.listen((r) { final online = r > 0; if (online == (_last != null)) return; setState(() {}); });',
      'dedupe through an assigned field':
          'Connectivity().onConnectivityChanged.listen((r) { _seen = r; if (_seen == _last) return; setState(() {}); });',
      // Regression: a state re-queried in the callback never reads the event,
      // but comparing it with a field and then storing it there filters
      // repeats just the same.
      're-queried value compared then stored':
          'Connectivity().onConnectivityChanged.listen((_) async { final r = await Connectivity().checkConnectivity(); if (r == _last) return; _last = r; setState(() {}); });',
      're-queried value compared with this.field then stored':
          'Connectivity().onConnectivityChanged.listen((_) async { final r = await Connectivity().checkConnectivity(); if (r != this._last) { this._last = r; setState(() {}); } });',
      'timer debounce':
          'Connectivity().onConnectivityChanged.listen((r) { Timer(Duration.zero, () => setState(() {})); });',
    };

    cases.forEach((name, code) {
      test(name, () async => expect(await _count(code), 0));
    });
  });

  test('silent on a project class that is only named Connectivity', () async {
    final diagnostics = await _run('''
$_package
void setState() {}
void f() => Connectivity().onConnectivityChanged.listen((r) => setState());
''');
    expect(diagnostics, isEmpty);
  });

  test('fixture reports exactly the marked lines', () async {
    final source = File(
      'example/lib/connectivity/prefer_connectivity_debounce_fixture.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final diagnostics = await _run(source);
    expect(
      diagnostics.map((d) => d.line).toList()..sort(),
      _markedLines(source),
    );
  });
}
