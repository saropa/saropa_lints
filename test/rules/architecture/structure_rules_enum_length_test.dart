import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:saropa_lints/src/rules/architecture/structure_rules.dart';
import 'package:test/test.dart';

/// Regression tests for avoid_very_long_length_files: enum constant lines
/// cannot be split out of the enum declaration, so they are not counted.
void main() {
  int count(String source) =>
      countCodeLinesExcludingEnumConstants(parseString(content: source).unit);

  // One multi-line constant per iteration, 3 code lines each.
  String constants(int n) => List<String>.generate(
    n,
    (int i) => '  v$i(\n    isAnalytics: true,\n  ),',
  ).join('\n');

  test('enum constants are excluded (false positive guard)', () {
    final String src =
        'enum Pref {\n${constants(1500)}\n  ;\n'
        '  const Pref({required this.isAnalytics});\n'
        '  final bool isAnalytics;\n}\n';
    // 4500 constant lines would exceed 1000; remaining code is tiny.
    expect(count(src), lessThan(20));
  });

  test('non-enum code still counts (positive case still fires)', () {
    final StringBuffer b = StringBuffer('class A {\n');
    for (int i = 0; i < 1200; i++) {
      b.writeln('  int f$i() => $i;');
    }
    b.writeln('}');
    expect(count(b.toString()), greaterThan(1000));
  });

  test('enum members beyond the constants still count', () {
    final StringBuffer b = StringBuffer('enum E {\n  a,\n  b;\n');
    for (int i = 0; i < 1200; i++) {
      b.writeln('  int f$i() => $i;');
    }
    b.writeln('}');
    expect(count(b.toString()), greaterThan(1000));
  });
}
