// Behavior tests for no_equal_arguments against resolved source.
//
// Regression: a degenerate range such as `rangeSum(i, i)` was reported because
// the rule never looked at which parameters the equal arguments bound to.
// Resolution is required: parameter names and types only exist on a resolved
// AST.
library;

import 'dart:io';

import 'package:saropa_lints/src/rules/data/equality_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

const String _rule = 'no_equal_arguments';

/// Number of diagnostics for a single call to a function declared with
/// [params], passing [args] from a scope that declares [locals].
Future<int> _count(
  String params,
  String args, {
  String locals = 'int i',
}) async {
  final diags = await runRuleResolved(NoEqualArgumentsRule(), '''
void target($params) {}
void caller($locals) {
  target($args);
}
''');
  return diags.length;
}

void main() {
  group('bound pair receiving one value -> silent', () {
    for (final params in <String>[
      'int start, int end',
      'num low, num high',
      'int lo, int hi',
      'int from, int to',
      'int min, int max',
      'int begin, int end',
      'int first, int last',
      // Shared words around the bound word still form a pair.
      'int startIndex, int endIndex',
      'num lowBound, num highBound',
      'int indexFrom, int indexTo',
      // Reversed declaration order is still the same degenerate range.
      'int end, int start',
      'int? start, int? end',
    ]) {
      test(params, () async {
        expect(await _count(params, 'i, i'), 0);
      });
    }

    test('DateTime range', () async {
      expect(
        await _count(
          'DateTime from, DateTime to',
          'd, d',
          locals: 'DateTime d',
        ),
        0,
      );
    });

    test('type parameter bounded by Comparable', () async {
      final diags = await runRuleResolved(NoEqualArgumentsRule(), '''
class Tree<T extends Comparable<T>> {
  void queryRange(T low, T high) {}
  void queryPoint(T point) => queryRange(point, point);
}
''');
      expect(diags, isEmpty);
    });

    test('method and constructor callees', () async {
      final diags = await runRuleResolved(NoEqualArgumentsRule(), '''
class Fenwick {
  num rangeSum(int start, int end) => 0;
  num valueAt(int index) => rangeSum(index, index);
}
class Span {
  Span(int start, int end);
}
Span point(int offset) => Span(offset, offset);
''');
      expect(diags, isEmpty);
    });
  });

  group('still a copy-paste smell -> reported', () {
    test('parameters that are not a bound pair', () async {
      expect(await _count('int x, int y', 'i, i'), 1);
    });

    test('bound words whose remaining words differ', () async {
      expect(await _count('int minX, int maxY', 'i, i'), 1);
    });

    test('two lower bounds', () async {
      expect(await _count('int startX, int startY', 'i, i'), 1);
    });

    test('bound word only as a substring of a longer word', () async {
      expect(await _count('int fromage, int tomato', 'i, i'), 1);
    });

    // Name pairs that are also source/destination or given/family names.
    test('String from/to', () async {
      expect(
        await _count('String from, String to', 's, s', locals: 'String s'),
        1,
      );
    });

    test('unordered type from/to', () async {
      expect(
        await _count('Object from, Object to', 'o, o', locals: 'Object o'),
        1,
      );
    });

    test('bool start/end', () async {
      expect(await _count('bool start, bool end', 'true, true', locals: ''), 1);
    });

    test('third use outside the pair', () async {
      expect(await _count('int start, int end, int step', 'i, i, i'), 1);
    });

    test('unresolved callee', () async {
      final diags = await runRuleResolved(NoEqualArgumentsRule(), '''
void caller(int i) {
  missing(i, i);
}
''');
      expect(diags, hasLength(1));
    });
  });

  test('fixture reports only the marked lines', () async {
    final source = File(
      'example/lib/equality/no_equal_arguments_range_bounds_fixture.dart',
    ).readAsStringSync();
    final lines = source.split('\n');
    final marked = [
      for (var i = 0; i < lines.length; i++)
        // The diagnostic belongs on the 1-based line after the marker.
        if (lines[i].contains('expect_lint: $_rule')) i + 2,
    ];

    final diags = await runRuleResolved(NoEqualArgumentsRule(), source);

    expect(marked, hasLength(2));
    expect(diags.map((d) => d.line), marked);
  });
}
