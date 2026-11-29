// Resolved-analyzer regression test for `prefer_static_method`'s bare
// (unprefixed) instance-member access detection
// (see plans/history/2026.08/2026.08.15/prefer_static_method_false_positive_implicit_field_access.md).
//
// The rule previously only recognized an explicit `this.` prefix, so a
// method that reads a field or calls another method via a bare identifier
// (the dominant Dart style) was wrongly flagged as "could be static." This
// pins the fixed detection — including three false-negative regressions
// found while implementing the fix:
//   1. an instance-state-free method calling `.fold(...)` on a LOCAL
//      variable must still lint (`fold`'s element resolves to `List`, an
//      InterfaceElement, even though the receiver isn't `this`);
//   2. same for cascading on a LOCAL variable (cascade sections parse with
//      `target == null`, the same AST shape as a bare call);
//   3. a bare field WRITE (`_field = x`, `_field += x`, `_field++`,
//      `++_field`) must NOT lint — `SimpleIdentifier.element` only resolves
//      a read, so a pure write has a null `.element` and was invisible
//      until the assignment/increment's own `writeElement` was consulted.
// — as a permanent golden-file-style guard against any of these reopening.
library;

import 'package:saropa_lints/src/rules/architecture/structure_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';
import '../../support/syntactic_rule_harness.dart';

void main() {
  group('prefer_static_method — bare instance-member access', () {
    test('does NOT flag a bare field read', () async {
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Counter {
  int _count = 0;

  int readBare() => _count;
}
''');
      expect(codes, isNot(contains('prefer_static_method')));
    });

    test('does NOT flag a bare field WRITE '
        '(regression: SimpleIdentifier.element is null for a pure write '
        'target, unlike a read — must fall back to writeElement)', () async {
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Counter {
  int _count = 0;

  void writeBare() {
    _count = 5;
  }
}
''');
      expect(codes, isNot(contains('prefer_static_method')));
    });

    test(
      'does NOT flag a bare field increment/decrement/compound-assign',
      () async {
        final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Counter {
  int _count = 0;

  void incGood() {
    _count++;
  }

  void decGood() {
    --_count;
  }

  void compoundGood() {
    _count += 1;
  }
}
''');
        expect(codes, isNot(contains('prefer_static_method')));
      },
    );

    test('does NOT flag a bare instance-method call', () async {
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Counter {
  int _count = 0;

  int _helper() => _count;

  int callsBare() => _helper();
}
''');
      expect(codes, isNot(contains('prefer_static_method')));
    });

    test('does NOT flag methods reading only bare final fields '
        '(immutable class, no this., no instance calls)', () async {
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Range {
  const Range(this.start, this.end);
  final int? start;
  final int? end;

  bool covers(int? s, int? e) => start == s && end == e;
}
''');
      expect(codes, isNot(contains('prefer_static_method')));
    });

    test('does NOT flag a bare field read inside a nested closure', () async {
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Counter {
  int _count = 0;

  int Function() closureGood() {
    return () => _count;
  }
}
''');
      expect(codes, isNot(contains('prefer_static_method')));
    });

    test('still flags a method with no instance-state access', () async {
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Counter {
  int _count = 0;

  int add(int a, int b) => a + b;
}
''');
      expect(codes, contains('prefer_static_method'));
    });

    test('still flags a method whose only calls are on a LOCAL variable '
        '(regression: values.fold(...) resolves to List, an InterfaceElement, '
        'even though the receiver is not `this`)', () async {
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Counter {
  int _count = 0;

  int computeLocal(int x, int y) {
    final List<int> values = <int>[x, y];
    return values.fold(0, (int a, int b) => a + b);
  }
}
''');
      expect(codes, contains('prefer_static_method'));
    });

    test('still flags a method whose only calls are cascaded on a LOCAL '
        'variable (regression: cascade sections also parse with '
        'target == null, same AST shape as a bare call)', () async {
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Counter {
  int _count = 0;

  int cascadeLocal(int x, int y) {
    final List<int> values = <int>[]..add(x)..add(y);
    return values.length;
  }
}
''');
      expect(codes, contains('prefer_static_method'));
    });

    test('does NOT flag a cascade on `this`', () async {
      // `_helper` itself must also read instance state here, or its own
      // (correct) true-positive diagnostic would contaminate this
      // assertion — it is scoped to the whole snippet, not just resetGood.
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Counter {
  int _count = 0;

  void resetGood() {
    this
      .._count = 0
      .._helper();
  }

  void _helper() {
    _count = 0;
  }
}
''');
      expect(codes, isNot(contains('prefer_static_method')));
    });

    test('does NOT flag a method that only calls another instance method '
        'as an argument (unawaited-style wrapper)', () async {
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
void sink(Object? o) {}

class S {
  int _n = 0;
  void onChanged() => sink(reload());
  int reload() => _n;
}
''');
      expect(codes, isNot(contains('prefer_static_method')));
    });

    test(
      'does NOT flag a state-free method invoked through an instance '
      'receiver from another class (making it static breaks callers)',
      () async {
        final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Button {
  int buildTile(int a) => a + 1;
}

class Host {
  final Button button = Button();
  int use() => button.buildTile(2);
}
''');
        expect(codes, isNot(contains('prefer_static_method')));
      },
    );

    test('does NOT flag a state-free method invoked on a constructor-call '
        'receiver', () async {
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Util {
  int twice(int a) => a * 2;
}

int use() => Util().twice(1) + 0;
''');
      // Instance receiver `Util()` is an instance call site.
      expect(codes, isNot(contains('prefer_static_method')));
    });

    test('does NOT flag explicit this.field access', () async {
      final codes = await reportedRuleCodes(PreferStaticMethodRule(), '''
class Counter {
  int _count = 0;

  void resetGood() {
    this._count = 0;
  }
}
''');
      expect(codes, isNot(contains('prefer_static_method')));
    });
  });

  // The default scan CLI resolves nothing, and a package whose imports fail
  // leaves Flutter members unresolved even under the resolved pass, so every
  // case runs through both oracles.
  group('prefer_static_method — inherited and mixin members', () {
    const String id = 'prefer_static_method';

    // Compares reported lines in each pass, so a case pins WHICH method was
    // reported rather than only whether anything was.
    Future<void> expectLines(String code, List<int> lines) async {
      final resolved = await runRuleResolved(PreferStaticMethodRule(), code);
      final syntactic = runRuleSyntactic(PreferStaticMethodRule(), code);
      expect(
        [
          for (final d in resolved)
            if (d.ruleName == id) d.line,
        ],
        lines,
        reason: 'resolved pass',
      );
      expect(
        [
          for (final d in syntactic)
            if (d.ruleName == id) d.line,
        ],
        lines,
        reason: 'syntactic pass',
      );
    }

    test('does NOT flag State methods using inherited members', () async {
      await expectLines('''
import 'package:flutter/widgets.dart';

class PanelState extends State<Panel> {
  String title() => widget.label;

  void save() {
    if (!mounted) return;
    print(context);
  }

  void refresh() => setState(() {});
}
''', <int>[]);
    });

    test('does NOT flag `mixin on State` methods using mixin or State '
        'members', () async {
      await expectLines('''
import 'package:flutter/widgets.dart';

mixin PanelHelper on State<Panel> {
  int hiddenCount = 0;
  int get total => 1;

  void recount(int n) {
    hiddenCount = n;
  }

  void describe() {
    recount(total);
  }

  String label() => widget.label;
}
''', <int>[]);
    });

    test('does NOT flag a method using members of a same-file superclass, '
        'mixin or `on` constraint', () async {
      await expectLines('''
class Base {
  int count = 0;
}

mixin Extra {
  int extra = 0;
}

class Child extends Base with Extra {
  int readInherited() => count;
  int readMixedIn() => extra;
}

mixin OnBase on Base {
  int readConstraint() => count;
}
''', <int>[]);
    });

    test('still flags State and mixin methods that use only parameters, '
        'including one named like a State member', () async {
      await expectLines(
        '''
import 'package:flutter/widgets.dart';

class PanelState extends State<Panel> {
  String format(BuildContext context) => context.toString();
}

mixin PanelHelper on State<Panel> {
  int hiddenCount = 0;

  int add(int a, int b) => a + b;
}
''',
        <int>[4, 10],
      );
    });

    test('does NOT flag ConsumerState or `on ConsumerState` methods using '
        '`ref`', () async {
      await expectLines('''
import 'package:flutter_riverpod/flutter_riverpod.dart';

class PanelState extends ConsumerState<Panel> {
  void load() => ref.read(provider);
}

mixin PanelHelper on ConsumerState<Panel> {
  void watchIt() => ref.watch(provider);
}
''', <int>[]);
    });

    test('still flags a bare `ref` on a plain State', () async {
      await expectLines(
        '''
import 'package:flutter/widgets.dart';

class PanelState extends State<Panel> {
  Object? load() => ref;
}
''',
        <int>[4],
      );
    });

    test('still flags methods whose locals, loop variables, pattern '
        'variables or closure parameters shadow a member', () async {
      await expectLines(
        '''
class Util {
  int count = 0;

  int local() {
    final int count = 1;
    return count;
  }

  void closure(List<int> values) => values.forEach((count) => print(count));

  void loop(List<int> values) {
    for (final count in values) {
      print(count);
    }
  }

  void pattern(Object value) {
    if (value case final int count) print(count);
  }

  void destructured() {
    final (count, other) = (1, 2);
    print(count + other);
  }

  void switched(Object value) {
    switch (value) {
      case final int count:
        print(count);
    }
  }

  void caught() {
    try {
      print(1);
    } catch (count) {
      print(count);
    }
  }
}
''',
        <int>[4, 9, 11, 17, 21, 26, 33],
      );
    });

    test('does NOT flag a member read outside the shadowing scope', () async {
      await expectLines('''
class Util {
  int count = 0;
  List<int> items = <int>[];

  void closureThenMember(List<int> values) {
    values.forEach((count) => print(count));
    print(count);
  }

  void loopOverMember() {
    for (final items in items) {
      print(items);
    }
  }

  void elseBranch(Object value) {
    if (value case final int count) {
      print(count);
    } else {
      print(count);
    }
  }

  void nestedBlock() {
    {
      final int count = 1;
      print(count);
    }
    print(count);
  }
}
''', <int>[]);
    });

    // The remaining shadowing forms: local function, C-style loop variable,
    // collection-for, if-case element, switch expression, stack trace.
    test('still flags the remaining forms that shadow a member', () async {
      await expectLines(
        '''
class Util {
  int count = 0;

  void localFunction() {
    int count() => 1;
    print(count());
  }

  void cStyleLoop() {
    for (var count = 0; count < 3; count++) {
      print(count);
    }
  }

  Object forElement(List<int> v) => [for (final count in v) count];

  Object ifElement(Object v) => [if (v case final int count) count];

  Object switchExpression(Object v) => switch (v) {
    final int count => count,
    _ => 0,
  };

  void stackTrace() {
    try {
      print(1);
    } catch (e, count) {
      print(count);
    }
  }
}
''',
        <int>[4, 9, 15, 17, 19, 24],
      );
    });

    // Documents the suffix match: any supertype named `*State` is granted the
    // Flutter `State` member names, even when it is unrelated to Flutter.
    test('a non-Flutter `*State` supertype still flags methods that use no '
        'listed name', () async {
      await expectLines(
        '''
class MachineState {}

class DoorState extends MachineState {
  int add(int a, int b) => a + b;
}
''',
        <int>[4],
      );
    });

    // Accepted over-match: without resolution a top-level `context` read from
    // such a class is taken for `State.context`, so the INFO hint is lost.
    // Resolution gives the top-level symbol an element and keeps the report.
    test('a non-Flutter `*State` supertype hides a top-level `context` only '
        'in the unresolved pass', () async {
      const String code = '''
final Object context = 1;

class MachineState {}

class DoorState extends MachineState {
  Object read() => context;
}
''';
      final resolved = await runRuleResolved(PreferStaticMethodRule(), code);
      final syntactic = runRuleSyntactic(PreferStaticMethodRule(), code);
      expect([for (final d in resolved) d.line], <int>[6]);
      expect(syntactic, isEmpty);
    });

    test('still flags a bare `context` outside any State hierarchy', () async {
      await expectLines(
        '''
class Util {
  Object? read() => context;
}
''',
        <int>[2],
      );
    });
  });
}
