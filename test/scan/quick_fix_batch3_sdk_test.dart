// Quick fixes for the SDK and Flutter migration rules, applied to resolved
// source and re-checked for compile errors.
library;

import 'package:saropa_lints/src/rules/config/dart_sdk_34_deprecation_rules.dart';
import 'package:saropa_lints/src/rules/config/flutter_sdk_migration_rules.dart';
import 'package:saropa_lints/src/rules/config/migration_rules.dart';
import 'package:test/test.dart';

import '../support/qf3_fix_harness.dart';

const String _io = "import 'dart:io';\n";
const String _js = "import 'dart:js_interop';\n";
const String _flutterImport = "import 'package:flutter/widgets.dart';\n";

/// Minimal stand-in for the `InteractiveViewer` API the fix reasons about.
const Map<String, String> _flutter = <String, String>{
  'widgets.dart': '''
enum PanAxis { aligned, free }
class InteractiveViewer {
  const InteractiveViewer({
    bool alignPanAxis = false,
    PanAxis panAxis = PanAxis.free,
    int child = 0,
  });
}
''',
};

void main() {
  group('prefer_type_sync_over_is_link_sync', () {
    final rule = PreferTypeSyncOverIsLinkSyncRule();
    const call = "FileSystemEntity.isLinkSync('a')";
    const check =
        "FileSystemEntity.typeSync('a', followLinks: false) == "
        'FileSystemEntityType.link';

    test('rewrites a plain call', () async {
      await expectFixed(rule, '${_io}final a = $call;\n', call, check);
    });

    test('parenthesizes under negation', () async {
      await expectFixed(rule, '${_io}final a = !$call;\n', call, '($check)');
    });

    test('no fix when the enum is hidden', () async {
      await expectNoFix(
        rule,
        "import 'dart:io' show FileSystemEntity;\nfinal a = $call;\n",
      );
    });
  });

  group('avoid_legacy_jsboolean_return_assumptions', () {
    final rule = AvoidLegacyJsBooleanReturnAssumptionsRule();

    test('removes .toDart', () async {
      await expectFixed(
        rule,
        "${_js}bool f(JSAny a) => a.typeofEquals('x').toDart;\n",
        '.toDart',
        '',
      );
    });

    test('drops redundant parentheses too', () async {
      await expectFixed(
        rule,
        "${_js}bool f(JSAny a) => (a.typeofEquals('x')).toDart;\n",
        "(a.typeofEquals('x')).toDart",
        "a.typeofEquals('x')",
      );
    });

    test('no fix through a dynamic cast', () async {
      await expectNoFix(
        rule,
        '${_js}Object? f(JSAny a) => '
        "(a.typeofEquals('x') as dynamic).toDart;\n",
      );
    });
  });

  group('prefer_string_for_typeof_equals', () {
    final rule = PreferStringForTypeofEqualsRule();

    test('unwraps .toJS', () async {
      await expectFixed(
        rule,
        "${_js}bool f(JSAny a) => a.typeofEquals('x'.toJS);\n",
        "'x'.toJS",
        "'x'",
      );
    });

    test('no fix for a JSString variable', () async {
      await expectNoFix(
        rule,
        '${_js}bool f(JSAny a, JSString s) => a.typeofEquals(s);\n',
      );
    });
  });

  group('prefer_int_for_jsarray_with_length', () {
    final rule = PreferIntForJsarrayWithLengthRule();

    test('unwraps .toJS and its parentheses', () async {
      await expectFixed(
        rule,
        '${_js}Object f(int n) => JSArray.withLength((n + 1).toJS);\n',
        '(n + 1).toJS',
        'n + 1',
      );
    });

    test('no fix for a double length', () async {
      await expectNoFix(
        rule,
        '${_js}Object f(double n) => JSArray.withLength(n.toJS);\n',
      );
    });
  });

  group('prefer_pan_axis', () {
    final rule = PreferPanAxisRule();

    test('true becomes PanAxis.aligned', () async {
      await expectFixed(
        rule,
        '${_flutterImport}const a = InteractiveViewer(alignPanAxis: true);\n',
        'alignPanAxis: true',
        'panAxis: PanAxis.aligned',
        flutter: _flutter,
      );
    });

    test('false is removed', () async {
      await expectFixed(
        rule,
        '${_flutterImport}const a = '
            'InteractiveViewer(alignPanAxis: false, child: 1);\n',
        'alignPanAxis: false,',
        '',
        flutter: _flutter,
      );
    });

    test('no fix for a non-literal value', () async {
      await expectNoFix(
        rule,
        '${_flutterImport}Object f(bool b) => '
        'InteractiveViewer(alignPanAxis: b);\n',
        flutter: _flutter,
      );
    });

    test('no fix when PanAxis is not imported', () async {
      await expectNoFix(
        rule,
        "import 'package:flutter/widgets.dart' show InteractiveViewer;\n"
        'const a = InteractiveViewer(alignPanAxis: true);\n',
        flutter: _flutter,
      );
    });
  });

  group('avoid_deprecated_file_system_delete_event_is_directory', () {
    final rule = AvoidDeprecatedFileSystemDeleteEventIsDirectoryRule();

    test('parameter read becomes false', () async {
      await expectFixed(
        rule,
        '${_io}bool f(FileSystemDeleteEvent e) => e.isDirectory;\n',
        'e.isDirectory',
        'false',
      );
    });

    test('no fix when the receiver is a call', () async {
      await expectNoFix(
        rule,
        '${_io}bool f(FileSystemDeleteEvent Function() g) => '
        'g().isDirectory;\n',
      );
    });
  });
}
