import 'dart:io';

import 'package:saropa_lints/src/rules/network/connectivity_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Behavior of `prefer_connectivity_debounce` on resolved code.
const _stubs = '''
class Connectivity {
  Stream<int> get onConnectivityChanged => const Stream.empty();
}
class Other {
  Stream<int> get onConnectivityChanged => const Stream.empty();
}
class Timer {
  Timer(Duration d, void Function() f);
}
''';

/// Wraps [body] in a class offering the three update methods.
Future<int> _count(String body) async =>
    (await runRuleResolved(PreferConnectivityDebounceRule(), '''
$_stubs
class S {
  int? _last;
  void setState(void Function() f) {}
  void notifyListeners() {}
  void emit(int v) {}
  void start() {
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
  group('prefer_connectivity_debounce fires', () {
    const cases = <String, String>{
      'setState':
          'Connectivity().onConnectivityChanged.listen((r) { setState(() {}); });',
      'emit via a stored instance':
          'final c = Connectivity(); c.onConnectivityChanged.listen((r) => emit(r));',
      'constant comparison only':
          'Connectivity().onConnectivityChanged.listen((r) { if (r == 0) return; setState(() {}); });',
      'method tear-off':
          'Connectivity().onConnectivityChanged.listen(_onChange);',
      'emit parameter':
          'void h(void Function(int) emit) { Connectivity().onConnectivityChanged.listen((r) { emit(r); }); }',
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
      'timer debounce':
          'Connectivity().onConnectivityChanged.listen((r) { Timer(Duration.zero, () => setState(() {})); });',
    };

    cases.forEach((name, code) {
      test(name, () async => expect(await _count(code), 0));
    });
  });

  test('fixture reports exactly the marked lines', () async {
    final source = File(
      'example/lib/connectivity/prefer_connectivity_debounce_fixture.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final diagnostics = await runRuleResolved(
      PreferConnectivityDebounceRule(),
      source,
    );
    expect(
      diagnostics.map((d) => d.line).toList()..sort(),
      _markedLines(source),
    );
  });
}
