// Resolved regression tests for two false-positive reports:
// avoid_passing_self_as_argument (immutable value as its own reference) and
// avoid_ignoring_return_values (Queue.removeFirst used for its side effect).
// Each group also pins the cases that must keep reporting.
library;

import 'package:saropa_lints/src/rules/code_quality/code_quality_avoid_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

void main() {
  group('avoid_passing_self_as_argument', () {
    const String code = 'avoid_passing_self_as_argument';

    // Resolves [source] and returns the codes the rule reports for it.
    Future<Set<String>> run(String source) =>
        reportedRuleCodes(AvoidPassingSelfAsArgumentRule(), source);

    // Every exempt type gets its own case so dropping one from the set fails.
    for (final String type in <String>[
      'BigInt',
      'DateTime',
      'DateTime?',
      'Duration',
      'String',
      'Uri',
      'bool',
      'double',
      'int',
      'num',
    ]) {
      test('NO lint: immutable receiver $type', () async {
        // A generic extension gives every type a same-typed parameter; `v!` keeps
        // receiver and argument text identical for the nullable case too.
        final codes = await run('''
extension E<T> on T { void same(T other) {} }
void f($type v) { v!.same(v); }
''');
        expect(codes, isNot(contains(code)));
      });
    }

    test('NO lint: named reference argument', () async {
      final codes = await run('''
extension on DateTime {
  bool isYesterday({required DateTime now}) => isBefore(now);
}
void f(DateTime now) { now.isYesterday(now: now); }
''');
      expect(codes, isNot(contains(code)));
    });

    test('LINT: list added to itself', () async {
      final codes = await run('void f(List<Object> l) { l.add(l); }');
      expect(codes, contains(code));
    });

    test('LINT: StringBuffer written to itself', () async {
      final codes = await run('void f(StringBuffer b) { b.write(b); }');
      expect(codes, contains(code));
    });

    test('LINT: user type', () async {
      final codes = await run('''
class Node { void link(Node other) {} }
void f(Node n) { n.link(n); }
''');
      expect(codes, contains(code));
    });

    test('LINT: user class shadowing a core type name', () async {
      final codes = await run('''
class Duration { void merge(Duration other) {} }
void f(Duration d) { d.merge(d); }
''');
      expect(codes, contains(code));
    });
  });

  group('avoid_ignoring_return_values removeFirst', () {
    const String code = 'avoid_ignoring_return_values';

    // Resolves [source] with dart:collection and returns the reported codes.
    Future<Set<String>> run(String source) => reportedRuleCodes(
      AvoidIgnoringReturnValuesRule(),
      "import 'dart:collection';\n$source",
    );

    for (final String type in <String>[
      'Queue<int>',
      'ListQueue<int>',
      'DoubleLinkedQueue<int>',
    ]) {
      test('NO lint: removeFirst on $type', () async {
        final codes = await run('void f($type q) { q.removeFirst(); }');
        expect(codes, isNot(contains(code)));
      });
    }

    test('LINT: discarded parse result', () async {
      final codes = await run("void f() { int.parse('42'); }");
      expect(codes, contains(code));
    });

    test('LINT: discarded Queue.map result', () async {
      final codes = await run('void f(Queue<int> q) { q.map((e) => e); }');
      expect(codes, contains(code));
    });
  });
}
