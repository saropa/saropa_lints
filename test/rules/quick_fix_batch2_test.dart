// End-to-end checks for a batch of quick fixes: each rule runs on resolved
// source, its fix is applied at the reported range, the edited text is
// asserted, and the result is re-resolved to prove it still compiles.
library;

import 'dart:convert';
import 'dart:io';

// ignore_for_file: depend_on_referenced_packages
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer/source/file_source.dart';
import 'package:path/path.dart' as p;
import 'package:saropa_lints/saropa_lints.dart';
import 'package:saropa_lints/src/native/saropa_fix.dart';
import 'package:test/test.dart';

import '../support/resolved_rule_harness.dart';
import '../support/safe_delete.dart';

/// Stand-in packages, keyed by `package/file`, mirroring the real signatures
/// the rules and fixes reason about.
const Map<String, String> _stubs = <String, String>{
  'flutter/widgets.dart': '''
class Key { const Key(String v); }
class Matrix4 { const Matrix4(); }
class Color { const Color(int v); }
abstract class BuildContext {}
class Widget { const Widget({Key? key}); }
class StatelessWidget extends Widget { const StatelessWidget({super.key}); }
class Text extends Widget { const Text(String data, {super.key}); }
class Column extends Widget {
  const Column({super.key, List<Widget> children = const <Widget>[]});
}
class Container extends StatelessWidget {
  Container({super.key, this.child, Matrix4? transform, Color? color});
  final Widget? child;
}
class Transform extends Widget {
  const Transform({super.key, required Matrix4 transform, Widget? child});
}
class BorderSide { const BorderSide({Color? color, double width = 1.0}); }
class Border {
  const Border.fromBorderSide(BorderSide side);
  factory Border.all({Color? color, double width = 1.0}) =>
      const Border.fromBorderSide(BorderSide());
}
class EdgeInsets {
  const EdgeInsets.fromLTRB(double l, double t, double r, double b);
  const EdgeInsets.all(double v);
  const EdgeInsets.only({double left = 0, double top = 0,
      double right = 0, double bottom = 0});
  const EdgeInsets.symmetric({double vertical = 0, double horizontal = 0});
}
class Size {}
class MediaQueryData {
  Size get size => Size();
  bool get boldText => false;
}
class MediaQuery {
  static MediaQueryData of(BuildContext context) => MediaQueryData();
  static Size sizeOf(BuildContext context) => Size();
}
''',
  'flutter_bloc/flutter_bloc.dart': '''
import 'package:flutter/widgets.dart';
class BlocProvider {
  static T of<T>(BuildContext context, {bool listen = false}) => throw '';
}
extension ReadWatch on BuildContext {
  T read<T>() => throw '';
  T watch<T>() => throw '';
}
''',
  'provider/provider.dart': '''
import 'package:flutter/widgets.dart';
class Provider {
  static T of<T>(BuildContext context, {bool listen = true}) => throw '';
}
''',
  'meta/meta.dart': '''
class _AlwaysThrows { const _AlwaysThrows(); }
const alwaysThrows = _AlwaysThrows();
''',
  'matcher/expect.dart': '''
void expect(Object? actual, Object? matcher, {String? reason}) {}
void test(String name, void Function() body, {bool solo = false}) {}
const isTrue = 1;
const isFalse = 2;
const isNull = 3;
Object hasLength(Object? v) => 4;
''',
};

/// Creates a throwaway project that resolves the stub packages.
Directory _createProject(String languageVersion) {
  final dir = Directory.systemTemp.createTempSync('qfb2_');
  final root = p.normalize(dir.resolveSymbolicLinksSync());
  for (final stub in _stubs.entries) {
    final parts = stub.key.split('/');
    File(p.join(root, parts[0], 'lib', parts[1]))
      ..createSync(recursive: true)
      ..writeAsStringSync(stub.value);
  }
  final names = {for (final key in _stubs.keys) key.split('/').first};
  File(p.join(root, '.dart_tool', 'package_config.json'))
    ..createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode(<String, Object>{
        'configVersion': 2,
        'packages': <Object>[
          for (final name in ['app', ...names])
            <String, String>{
              'name': name,
              'rootUri': name == 'app' ? '../' : '../$name/',
              'packageUri': 'lib/',
              'languageVersion': languageVersion,
            },
        ],
      }),
    );
  return Directory(root);
}

/// Compile errors in the resolved file at [path].
Future<List<Diagnostic>> _errors(
  AnalysisContextCollection collection,
  String path,
) async {
  final unit = await collection
      .contextFor(path)
      .currentSession
      .getResolvedUnit(path);
  return [
    for (final d in (unit as ResolvedUnitResult).diagnostics)
      if (d.severity == Severity.error) d,
  ];
}

/// Runs [rule] on [source], applies its fix to report [reportIndex] (the
/// first by default), and returns the new source, or null when the fix
/// declines. Both versions must compile.
Future<String?> _fix(
  SaropaLintRule rule,
  String source, {
  String stem = 'a',
  String languageVersion = '3.11',
  int reportIndex = 0,
}) async {
  final dir = _createProject(languageVersion);
  try {
    final reports = await runRuleResolved(
      rule,
      source,
      fileStem: stem,
      projectRoot: dir,
    );
    expect(reports, isNotEmpty, reason: 'rule did not report:\n$source');

    final path = p.join(dir.path, 'lib', '$stem.dart');
    File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(source);
    final collection = AnalysisContextCollection(includedPaths: [dir.path]);
    try {
      expect(await _errors(collection, path), isEmpty, reason: source);
      final context = collection.contextFor(path);
      final library = await context.currentSession.getResolvedLibrary(path);
      library as ResolvedLibraryResult;
      // Indexed so a test can fix a later finding against the SAME source,
      // the way Fix All computes every fix before applying any.
      final report = reports[reportIndex];
      final producerContext = CorrectionProducerContext.createResolved(
        libraryResult: library,
        unitResult: library.units.single,
        diagnostic: Diagnostic.tmp(
          source: FileSource(
            context.currentSession.resourceProvider.getFile(path),
          ),
          offset: report.offset,
          length: report.length,
          diagnosticCode: const LintCode('quick_fix_test', 'Reported.'),
        ),
        selectionOffset: report.offset,
        selectionLength: report.length,
      );
      final builder = ChangeBuilder(session: context.currentSession);
      final SaropaFixGenerator generator = rule.fixGenerators.single;
      await generator(context: producerContext).compute(builder);
      final fileEdits = builder.sourceChange.edits;
      if (fileEdits.isEmpty) return null;
      // Apply from the end so earlier offsets stay valid.
      final edits = fileEdits.single.edits.toList()
        ..sort((a, b) => b.offset.compareTo(a.offset));
      final result = edits.fold<String>(source, (code, e) => e.apply(code));

      File(path).writeAsStringSync(result);
      context.changeFile(path);
      await context.applyPendingFileChanges();
      expect(await _errors(collection, path), isEmpty, reason: result);
      return result;
    } finally {
      await collection.dispose();
    }
  } finally {
    safeDeleteDir(dir);
  }
}

/// Asserts the fix turns the first [from] in `prelude + body` into [to].
Future<void> _expectFix(
  SaropaLintRule rule,
  String prelude,
  String body,
  String from,
  String to, {
  String stem = 'a',
}) async {
  final result = await _fix(rule, '$prelude$body', stem: stem);
  expect(result, '$prelude${body.replaceFirst(from, to)}');
}

/// Asserts the rule reports `prelude + body` but offers no edit.
Future<void> _expectNoFix(
  SaropaLintRule rule,
  String prelude,
  String body, {
  String stem = 'a',
}) async {
  expect(await _fix(rule, '$prelude$body', stem: stem), isNull);
}

// Widget rules only visit files that declare a widget, hence the extra class.
const String _flutter =
    "import 'package:flutter/widgets.dart';\n"
    'class Page extends StatelessWidget {}\n';
const String _bloc =
    "import 'package:flutter/widgets.dart';\n"
    "import 'package:flutter_bloc/flutter_bloc.dart';\n";
const String _provider =
    "import 'package:flutter/widgets.dart';\n"
    "import 'package:provider/provider.dart';\n"
    // Provider rules only visit files that mention a provider type.
    '// ChangeNotifierProvider\n';
const String _meta = "import 'package:meta/meta.dart';\n";
const String _matcher = "import 'package:matcher/expect.dart';\n";

void main() {
  group('avoid_unnecessary_containers_resolved', () {
    final rule = AvoidUnnecessaryContainersRule();
    test('unwraps into a widget slot', () async {
      await _expectFix(
        rule,
        _flutter,
        "Widget f() => Container(child: const Text('a'));\n",
        "Container(child: const Text('a'))",
        "const Text('a')",
      );
    });
    test('keeps a keyed container', () async {
      await _expectNoFix(
        rule,
        _flutter,
        "Widget f() => Container(key: Key('k'), child: Text('a'));\n",
      );
    });
    test('no fix when the declared type is Container', () async {
      await _expectNoFix(
        rule,
        _flutter,
        "Container f() => Container(child: Text('a'));\n",
      );
    });
    test('no fix for an inferred variable', () async {
      await _expectNoFix(
        rule,
        _flutter,
        "final a = Container(child: Text('a'));\n",
      );
    });
  });

  group('prefer_const_literals_to_create_immutables_widget_scoped', () {
    final rule = PreferConstLiteralsToCreateImmutablesRule();
    test('adds const', () async {
      await _expectFix(
        rule,
        _flutter,
        "Widget f() => Column(children: [const Text('a')]);\n",
        '[',
        'const [',
      );
    });
    test('no fix for a nested non-constant value', () async {
      await _expectNoFix(
        rule,
        '${_flutter}class W extends Widget { W(List<Object> a); }\n',
        'Widget f(int x) => W([[x]]);\n',
      );
    });
  });

  group('avoid_mediaquery_in_build', () {
    final rule = AvoidMediaQueryInBuildRule();
    test('uses sizeOf', () async {
      await _expectFix(
        rule,
        _flutter,
        'Object f(BuildContext c) => MediaQuery.of(c).size;\n',
        'MediaQuery.of(c).size',
        'MediaQuery.sizeOf(c)',
      );
    });
    test('no fix without a dedicated method', () async {
      await _expectNoFix(
        rule,
        _flutter,
        'Object f(BuildContext c) => MediaQuery.of(c).boldText;\n',
      );
    });
    test('no fix when the data object is kept', () async {
      await _expectNoFix(
        rule,
        _flutter,
        'Object f(BuildContext c) => MediaQuery.of(c);\n',
      );
    });
  });

  group('avoid_unused_callback_parameters', () {
    final rule = AvoidUnusedCallbackParametersRule();
    test('renames to a wildcard', () async {
      await _expectFix(
        rule,
        _flutter,
        'final int Function(int, int) f = (a, b) => b;\n',
        '(a,',
        '(_,',
      );
    });
    test('avoids a duplicate underscore before wildcards', () async {
      const source =
          '${_flutter}final int Function(int, int, int) f = (_, b, c) => c;\n';
      expect(
        await _fix(rule, source, languageVersion: '3.5'),
        source.replaceFirst('b, c)', '__, c)'),
      );
    });
    test('two unused parameters get distinct names under Fix All', () async {
      // Regression: both fixes, computed against the same source, picked
      // `_`, so applying both was a duplicate definition below Dart 3.7.
      const source =
          '${_flutter}final int Function(int, int) f = (a, b) => 1;\n';
      final first = await _fix(rule, source, languageVersion: '3.5');
      final second = await _fix(
        rule,
        source,
        languageVersion: '3.5',
        reportIndex: 1,
      );
      expect(first, source.replaceFirst('(a, b)', '(_, b)'));
      expect(second, source.replaceFirst('(a, b)', '(a, __)'));
    });
    test('no fix for a named parameter', () async {
      await _expectNoFix(rule, _flutter, 'final f = ({int? a}) => 1;\n');
    });
  });

  group('avoid_border_all', () {
    final rule = AvoidBorderAllRule();
    test('uses const fromBorderSide', () async {
      await _expectFix(
        rule,
        _flutter,
        'final a = Border.all(color: const Color(1), width: 2);\n',
        'Border.all(color: const Color(1), width: 2)',
        'const Border.fromBorderSide(BorderSide(color: const Color(1), '
            'width: 2))',
      );
    });
    test('no fix for a runtime argument', () async {
      await _expectNoFix(
        rule,
        _flutter,
        'Border f(double w) => Border.all(width: w);\n',
      );
    });
    test('no fix when BorderSide is hidden', () async {
      await _expectNoFix(
        rule,
        "import 'package:flutter/widgets.dart' show Border, StatelessWidget;\n"
            'class Page extends StatelessWidget {}\n',
        'final a = Border.all();\n',
      );
    });
  });

  group('prefer_correct_edge_insets_constructor', () {
    final rule = PreferCorrectEdgeInsetsConstructorRule();
    test('fromLTRB to all', () async {
      await _expectFix(
        rule,
        _flutter,
        'const a = EdgeInsets.fromLTRB(8, 8, 8, 8);\n',
        'fromLTRB(8, 8, 8, 8)',
        'all(8)',
      );
    });
    test('fromLTRB to symmetric', () async {
      await _expectFix(
        rule,
        _flutter,
        'Object f(double h) => EdgeInsets.fromLTRB(h, 2, h, 2);\n',
        'fromLTRB(h, 2, h, 2)',
        'symmetric(horizontal: h, vertical: 2)',
      );
    });
    test('only to symmetric', () async {
      await _expectFix(
        rule,
        _flutter,
        'const a = EdgeInsets.only(top: 4, bottom: 4);\n',
        'only(top: 4, bottom: 4)',
        'symmetric(vertical: 4)',
      );
    });
    test('no fix when values call a function', () async {
      await _expectNoFix(
        rule,
        _flutter,
        'double g() => 1;\n'
        'Object f() => EdgeInsets.fromLTRB(g(), g(), g(), g());\n',
      );
    });
  });

  group('prefer_transform_over_container', () {
    final rule = PreferTransformOverContainerRule();
    test('renames to Transform', () async {
      await _expectFix(
        rule,
        _flutter,
        "Widget f() => Container(transform: Matrix4(), child: Text('a'));\n",
        'Container',
        'Transform',
      );
    });
    test('no fix without a child', () async {
      await _expectNoFix(
        rule,
        _flutter,
        'Widget f() => Container(transform: Matrix4());\n',
      );
    });
    test('no fix for a nullable matrix', () async {
      await _expectNoFix(
        rule,
        _flutter,
        "Widget f(Matrix4? m) => Container(transform: m, child: Text('a'));\n",
      );
    });
  });

  group('prefer_bloc_extensions', () {
    final rule = PreferBlocExtensionsRule();
    test('of becomes read', () async {
      await _expectFix(
        rule,
        _bloc,
        'int f(BuildContext c) => BlocProvider.of<int>(c);\n',
        'BlocProvider.of<int>(c)',
        'c.read<int>()',
      );
    });
    test('listen true becomes watch', () async {
      await _expectFix(
        rule,
        _bloc,
        'int f(BuildContext c) => BlocProvider.of<int>(c, listen: true);\n',
        'BlocProvider.of<int>(c, listen: true)',
        'c.watch<int>()',
      );
    });
    test('no fix without a type argument', () async {
      await _expectNoFix(
        rule,
        _bloc,
        'int f(BuildContext c) => BlocProvider.of(c);\n',
      );
    });
    test('no fix for a dynamic listen flag', () async {
      await _expectNoFix(
        rule,
        _bloc,
        'int f(BuildContext c, bool l) => BlocProvider.of<int>(c, listen: l);\n',
      );
    });
  });

  group('prefer_matcher_over_equals', () {
    final rule = PreferMatcherOverEqualsRule();
    Future<void> check(String body, String from, String to) =>
        _expectFix(rule, _matcher, body, from, to, stem: 'a_test');
    test('true becomes isTrue', () async {
      await check('void f(bool a) => expect(a, true);\n', 'true', 'isTrue');
    });
    test('null becomes isNull', () async {
      await check('void f(int? a) => expect(a, null);\n', 'null', 'isNull');
    });
    test('length becomes hasLength', () async {
      await check(
        "void f(List<int> a) => expect(a.length, 2, reason: 'r');\n",
        'a.length, 2',
        'a, hasLength(2)',
      );
    });
    test('no fix for a custom length', () async {
      await _expectNoFix(
        rule,
        _matcher,
        'class R { int get length => 1; }\n'
        'void f(R r) => expect(r.length, 1);\n',
        stem: 'a_test',
      );
    });
  });

  group('require_provider_generic_type', () {
    final rule = RequireProviderGenericTypeRule();
    test('writes the inferred type', () async {
      await _expectFix(
        rule,
        '${_provider}class M {}\n',
        'M f(BuildContext c) => Provider.of(c);\n',
        'of(',
        'of<M>(',
      );
    });
    test('no fix when nothing informs inference', () async {
      await _expectNoFix(
        rule,
        _provider,
        'void f(BuildContext c) { final a = Provider.of(c); a.toString(); }\n',
      );
    });
  });

  group('prefer_never_over_always_throws', () {
    final rule = PreferNeverOverAlwaysThrowsRule();
    test('replaces the annotation', () async {
      await _expectFix(
        rule,
        _meta,
        "@alwaysThrows\nvoid fail() {\n  throw StateError('x');\n}\n",
        '@alwaysThrows\nvoid',
        'Never',
      );
    });
    test('no fix for an overridable method', () async {
      await _expectNoFix(
        rule,
        _meta,
        "class A { @alwaysThrows void f() => throw StateError('x'); }\n",
      );
    });
    test('no fix when the body can complete', () async {
      await _expectNoFix(
        rule,
        _meta,
        "@alwaysThrows\nvoid f(bool b) { if (b) throw StateError('x'); }\n",
      );
    });
    test('no fix when the body returns early', () async {
      await _expectNoFix(
        rule,
        _meta,
        '@alwaysThrows\n'
        "void f(bool b) { if (b) return; throw StateError('x'); }\n",
      );
    });
  });

  group('avoid_focused_tests', () {
    final rule = AvoidFocusedTestsRule();
    test('removes solo', () async {
      await _expectFix(
        rule,
        _matcher,
        "void main() { test('a', () {}, solo: true); }\n",
        ', solo: true',
        '',
        stem: 'a_test',
      );
    });
  });

  // Regression: this rule's fix used to delete the else body outright.
  group('avoid_redundant_else', () {
    final rule = AvoidRedundantElseRule();
    test('removes the keyword and keeps the else body', () async {
      const source =
          'int f(bool b) {\n'
          '  if (b) {\n'
          '    return 1;\n'
          '  } else {\n'
          '    print(b);\n'
          '    return 2;\n'
          '  }\n'
          '}\n';
      expect(
        await _fix(rule, source),
        'int f(bool b) {\n'
        '  if (b) {\n'
        '    return 1;\n'
        '  }\n'
        '  print(b);\n'
        '  return 2;\n'
        '}\n',
      );
    });
    test('no fix when unwrapping would clash declarations', () async {
      await _expectNoFix(
        rule,
        '',
        'int f(bool b) { if (b) { return 1; } else { final x = 2; return x; } }\n',
      );
    });
  });

  group('avoid_unnecessary_else_after_control_flow', () {
    final rule = AvoidUnnecessaryElseAfterControlFlowRule();
    test('keeps the else body', () async {
      const source =
          'int f(bool b) {\n'
          '  if (b) {\n'
          '    return 1;\n'
          '  } else {\n'
          '    // kept\n'
          '    print(b);\n'
          '    return 2;\n'
          '  }\n'
          '}\n';
      expect(
        await _fix(rule, source),
        'int f(bool b) {\n'
        '  if (b) {\n'
        '    return 1;\n'
        '  }\n'
        '  // kept\n'
        '  print(b);\n'
        '  return 2;\n'
        '}\n',
      );
    });
    test('unwraps else if', () async {
      const source =
          'int f(int a) {\n'
          '  if (a > 0) {\n'
          '    return 1;\n'
          '  } else if (a < 0) {\n'
          '    return -1;\n'
          '  }\n'
          '  return 0;\n'
          '}\n';
      expect(
        await _fix(rule, source),
        source.replaceFirst('} else if', '}\n  if'),
      );
    });
    test('no fix when the else body declares a name', () async {
      await _expectNoFix(
        rule,
        '',
        'int f(bool b) { if (b) { return 1; } else { final x = 2; return x; } }\n',
      );
    });
    test('no fix inside an else-if chain', () async {
      await _expectNoFix(
        rule,
        '',
        'void f(int a) { if (a > 1) { a.abs(); } '
            'else if (a > 0) { return; } else { a.abs(); } }\n',
      );
    });
  });
}
