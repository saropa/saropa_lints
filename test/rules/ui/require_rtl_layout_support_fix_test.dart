// Applies the require_rtl_layout_support quick fix to resolved source and
// checks both the rewritten text and that the result still compiles.
library;

import 'dart:convert';
import 'dart:io';

// ignore_for_file: depend_on_referenced_packages
import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer/source/file_source.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/fixes/internationalization/require_rtl_layout_support_fix.dart';
import 'package:saropa_lints/src/rules/ui/internationalization_rules.dart';
import 'package:test/test.dart';

import '../../support/safe_delete.dart';

/// Stands in for the rule's own code; the fix reads only the covered range.
const LintCode _code = LintCode('require_rtl_layout_support', 'Physical side.');

/// Minimal stand-ins mirroring the Flutter signatures the fix reasons about.
const Map<String, String> _flutterStubs = <String, String>{
  'painting.dart': '''
enum TextAlign { left, right, start, end }
enum TextDirection { ltr, rtl }
abstract class AlignmentGeometry {
  const AlignmentGeometry();
}
class Alignment extends AlignmentGeometry {
  const Alignment();
  static const Alignment topLeft = Alignment();
  static const Alignment bottomRight = Alignment();
  static const Alignment centerLeft = Alignment();
  static const Alignment center = Alignment();
}
class AlignmentDirectional extends AlignmentGeometry {
  const AlignmentDirectional();
  static const AlignmentDirectional topStart = AlignmentDirectional();
  static const AlignmentDirectional bottomEnd = AlignmentDirectional();
  static const AlignmentDirectional centerStart = AlignmentDirectional();
  Alignment resolve(TextDirection? direction) => const Alignment();
}
''',
  'widgets.dart': '''
import 'painting.dart';
export 'painting.dart';
abstract class BuildContext {}
class Directionality {
  static TextDirection of(BuildContext context) => TextDirection.ltr;
}
abstract class State {
  BuildContext get context => throw '';
}
class Align {
  const Align({AlignmentGeometry alignment = Alignment.center});
}
class Follower {
  const Follower({Alignment targetAnchor = Alignment.center});
}
class Text {
  const Text(String data, {TextAlign? textAlign});
}
''',
};

const String _import = "import 'package:flutter/widgets.dart';\n";

/// Runs the fix on the first occurrence of [target] in [source]. Returns the
/// rewritten source, or null when no fix is offered. A produced rewrite is
/// re-resolved and must have no compile errors.
Future<String?> _applyFix(String source, String target) async {
  final dir = Directory.systemTemp.createTempSync('rtl_fix_');
  final root = p.normalize(dir.resolveSymbolicLinksSync());
  final path = p.join(root, 'lib', 'a.dart');
  void write(String relative, String content) => File(p.join(root, relative))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  for (final stub in _flutterStubs.entries) {
    write(p.join('flutter', 'lib', stub.key), stub.value);
  }
  write(
    p.join('.dart_tool', 'package_config.json'),
    jsonEncode(<String, Object>{
      'configVersion': 2,
      'packages': <Object>[
        for (final entry in {'app': '../', 'flutter': '../flutter/'}.entries)
          <String, String>{
            'name': entry.key,
            'rootUri': entry.value,
            'packageUri': 'lib/',
            'languageVersion': '3.11',
          },
      ],
    }),
  );
  write(p.join('lib', 'a.dart'), source);

  final collection = AnalysisContextCollection(includedPaths: [root]);
  try {
    final context = collection.contextFor(path);
    final library = await context.currentSession.getResolvedLibrary(path);
    if (library is! ResolvedLibraryResult) {
      throw StateError('Source failed to resolve: $library');
    }
    final offset = source.indexOf(target);
    expect(offset, isNonNegative, reason: 'target missing from source');
    final producerContext = CorrectionProducerContext.createResolved(
      libraryResult: library,
      unitResult: library.units.single,
      diagnostic: Diagnostic.tmp(
        source: FileSource(
          context.currentSession.resourceProvider.getFile(path),
        ),
        offset: offset,
        length: target.length,
        diagnosticCode: _code,
      ),
      selectionOffset: offset,
      selectionLength: target.length,
    );
    final builder = ChangeBuilder(session: context.currentSession);
    await RequireRtlLayoutSupportFix(context: producerContext).compute(builder);
    final fileEdits = builder.sourceChange.edits;
    if (fileEdits.isEmpty) return null;
    // Apply from the end so earlier offsets stay valid.
    final edits = fileEdits.single.edits.toList()
      ..sort((a, b) => b.offset.compareTo(a.offset));
    final result = edits.fold<String>(source, (code, e) => e.apply(code));

    write(p.join('lib', 'a.dart'), result);
    context.changeFile(path);
    await context.applyPendingFileChanges();
    final after = await context.currentSession.getResolvedUnit(path);
    expect(
      (after as ResolvedUnitResult).diagnostics.where(
        (d) => d.severity == Severity.error,
      ),
      isEmpty,
      reason: result,
    );
    return result;
  } finally {
    await collection.dispose();
    safeDeleteDir(dir);
  }
}

/// Asserts that fixing [target] in [body] turns it into [replacement].
Future<void> _expectFix(String body, String target, String replacement) async {
  final source = '$_import$body';
  expect(
    await _applyFix(source, target),
    source.replaceFirst(target, replacement),
  );
}

/// Asserts that no fix is offered for [target] in [body].
Future<void> _expectNoFix(String body, String target) async {
  expect(await _applyFix('$_import$body', target), isNull);
}

const String _resolved =
    'AlignmentDirectional.topStart.resolve(Directionality.of(context))';

void main() {
  test('rule registers the quick fix', () {
    expect(RequireRtlLayoutSupportRule().fixGenerators, hasLength(1));
  });

  group('TextAlign', () {
    test('left becomes start inside const', () async {
      await _expectFix(
        "const a = Text('x', textAlign: TextAlign.left);\n",
        'TextAlign.left',
        'TextAlign.start',
      );
    });

    test('right becomes end', () async {
      await _expectFix(
        'final a = TextAlign.right;\n',
        'TextAlign.right',
        'TextAlign.end',
      );
    });

    test('comparison is left alone', () async {
      await _expectNoFix(
        'bool f(TextAlign a) => a == TextAlign.left;\n',
        'TextAlign.left',
      );
    });
  });

  group('AlignmentGeometry slots', () {
    test('const constructor argument', () async {
      await _expectFix(
        'const a = Align(alignment: Alignment.topLeft);\n',
        'Alignment.topLeft',
        'AlignmentDirectional.topStart',
      );
    });

    test('declared variable type', () async {
      await _expectFix(
        'const AlignmentGeometry a = Alignment.bottomRight;\n',
        'Alignment.bottomRight',
        'AlignmentDirectional.bottomEnd',
      );
    });

    test('conditional branch returned from a function', () async {
      await _expectFix(
        'AlignmentGeometry f(bool b) => b ? Alignment.centerLeft '
            ': Alignment.center;\n',
        'Alignment.centerLeft',
        'AlignmentDirectional.centerStart',
      );
    });

    test('adds the name to a show combinator', () async {
      final result = await _applyFix(
        "import 'package:flutter/painting.dart' show Alignment, "
            'AlignmentGeometry;\n'
            'const AlignmentGeometry a = Alignment.topLeft;\n',
        'Alignment.topLeft',
      );
      expect(result, contains('AlignmentDirectional.topStart;'));
    });
  });

  group('Alignment-only slots', () {
    test('resolves with a context parameter', () async {
      await _expectFix(
        'Object f(BuildContext context) => '
            'Follower(targetAnchor: Alignment.topLeft);\n',
        'Alignment.topLeft',
        _resolved,
      );
    });

    test('resolves with the State context getter', () async {
      await _expectFix(
        'class S extends State {\n'
            '  Alignment get a => Alignment.topLeft;\n'
            '}\n',
        'Alignment.topLeft',
        _resolved,
      );
    });

    test('no fix without a context', () async {
      await _expectNoFix(
        'Object f() => Follower(targetAnchor: Alignment.topLeft);\n',
        'Alignment.topLeft',
      );
    });

    test('no fix in a const expression', () async {
      await _expectNoFix(
        'Object f(BuildContext context) => '
            'const Follower(targetAnchor: Alignment.topLeft);\n',
        'Alignment.topLeft',
      );
    });

    test('no fix for a default value', () async {
      await _expectNoFix(
        'void f(BuildContext context, [Alignment a = Alignment.topLeft]) {}\n',
        'Alignment.topLeft',
      );
    });

    test('no fix when context is not a BuildContext', () async {
      await _expectNoFix(
        'Alignment f(String context) => Alignment.topLeft;\n',
        'Alignment.topLeft',
      );
    });

    test('no fix in a static method of a State', () async {
      await _expectNoFix(
        'class S extends State {\n'
            '  static Alignment a() => Alignment.topLeft;\n'
            '}\n',
        'Alignment.topLeft',
      );
    });
  });

  group('undeterminable slots', () {
    test('inferred variable type', () async {
      await _expectNoFix('final a = Alignment.topLeft;\n', 'Alignment.topLeft');
    });

    test('unresolved callee', () async {
      await _expectNoFix(
        'Object f(BuildContext context) => '
            'Missing(alignment: Alignment.topLeft);\n',
        'Alignment.topLeft',
      );
    });

    test('unresolved Alignment', () async {
      expect(
        await _applyFix('Object a = Alignment.topLeft;\n', 'Alignment.topLeft'),
        isNull,
      );
    });
  });
}
