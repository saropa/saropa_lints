import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:saropa_lints/src/rules/widget/widget_layout_flex_scroll_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// WS-4 false-positive fixes for `avoid_listview_without_item_extent`. The
/// report decision is pure syntactic analysis (written type names + argument
/// shapes), exercised here on unresolved `parseString` ASTs via
/// `shouldReportForTesting`.
void main() {
  bool reports(String listViewExpr) {
    // Unresolved `parseString` parses `ListView.builder(...)` as a
    // MethodInvocation (the instance-creation rewrite happens during
    // resolution). The rule handles both shapes; the test exercises the
    // MethodInvocation path.
    final unit = parseString(
      content: 'Object f() => $listViewExpr;',
      throwIfDiagnostics: false,
    ).unit;
    final finder = _ListViewFinder();
    unit.accept(finder);
    return AvoidListViewWithoutItemExtentRule.shouldReportForTesting(
      finder.found!,
    );
  }

  // Parses a whole library so same-file helper declarations are visible.
  bool reportsIn(String source) {
    final unit = parseString(content: source, throwIfDiagnostics: false).unit;
    final finder = _ListViewFinder();
    unit.accept(finder);
    return AvoidListViewWithoutItemExtentRule.shouldReportForTesting(
      finder.found!,
    );
  }

  // A class whose `build` returns a list using [itemBuilder], plus [members].
  String widgetClass(String itemBuilder, String members) =>
      'class Example { '
      'Object build() => ListView.builder(itemBuilder: $itemBuilder); '
      '$members }';

  const tile = 'Object row(int i) => ListTile();';
  const box = 'Object row(int i) => SizedBox(height: 56);';

  group('helper-built rows', () {
    // Every way of reaching a same-file helper, checked in both directions so
    // the exemption cannot silently become "any helper call is fine".
    final Map<String, String Function(String)> shapes = {
      'same-class method': (h) => widgetClass('(c, i) => row(i)', h),
      'this.method': (h) => widgetClass('(c, i) => this.row(i)', h),
      'static via class name': (h) =>
          widgetClass('(c, i) => Example.row(i)', 'static $h'),
      'method tear-off': (h) => widgetClass('row', h),
      'this tear-off': (h) => widgetClass('this.row', h),
      'block body return': (h) => widgetClass('(c, i) { return row(i); }', h),
      'helper chain': (h) => widgetClass(
        '(c, i) => outer(i)',
        'Object outer(int i) { return row(i); } $h',
      ),
      'switch and parentheses': (h) => widgetClass(
        '(c, i) => switch (i) { 0 => (row(i)), _ => Text("x") }',
        h,
      ),
      'top-level function': (h) =>
          'Object f() => ListView.builder(itemBuilder: (c, i) => row(i)); $h',
      'local function': (h) =>
          'Object f() { $h return ListView.builder('
          'itemBuilder: (c, i) => row(i)); }',
    };
    shapes.forEach((name, source) {
      test('$name returning ListTile is not reported', () {
        expect(reportsIn(source(tile)), isFalse);
      });
      test('$name returning SizedBox is reported', () {
        expect(reportsIn(source(box)), isTrue);
      });
    });

    test('declared *ListTile return type is not reported', () {
      const helper = 'CommonListTile row(int i) => make();';
      expect(reportsIn(widgetClass('(c, i) => row(i)', helper)), isFalse);
    });

    test('method on another object is not matched to a local helper', () {
      expect(reportsIn(widgetClass('(c, i) => other.row(i)', tile)), isTrue);
    });

    test('undeclared helper is reported', () {
      expect(reportsIn(widgetClass('(c, i) => row(i)', '')), isTrue);
    });

    test('recursive helper terminates and is reported', () {
      const helper = 'Object row(int i) => row(i);';
      expect(reportsIn(widgetClass('(c, i) => row(i)', helper)), isTrue);
    });
  });

  group('lookup edge cases', () {
    // Wraps [row] as the itemBuilder result inside a top-level function.
    String list(String row) =>
        'Object f() => ListView.builder(itemBuilder: (c, i) => $row);';

    // Each pair differs only in the widget built: tile exempt, box reported.
    final Map<String, String Function(String)> shapes = {
      'static on another in-file class': (w) =>
          '${list('Rows.row(i)')} class Rows { static Object row(int i) => $w(); }',
      'static tear-off on another class': (w) =>
          'Object f() => ListView.builder(itemBuilder: Rows.row); '
          'class Rows { static Object row(c, i) => $w(); }',
      'inherited from superclass': (w) =>
          'class A extends B { Object f() => '
          'ListView.builder(itemBuilder: (c, i) => row(i)); } '
          'class B { Object row(int i) => $w(); }',
      'inherited from mixin via this': (w) =>
          'class A with M { Object f() => '
          'ListView.builder(itemBuilder: (c, i) => this.row(i)); } '
          'mixin M { Object row(int i) => $w(); }',
      'super call': (w) =>
          'class A extends B { Object f() => '
          'ListView.builder(itemBuilder: (c, i) => super.row(i)); } '
          'class B { Object row(int i) => $w(); }',
      'extension type member': (w) =>
          'extension type E(int v) { Object f() => '
          'ListView.builder(itemBuilder: (c, i) => row(i)); '
          'Object row(int i) => $w(); }',
      'static on extension type': (w) =>
          '${list('E.row(i)')} '
          'extension type E(int v) { static Object row(int i) => $w(); }',
      'returned local variable': (w) =>
          'Object f() => ListView.builder(itemBuilder: (c, i) '
          '{ final row = $w(); return row; });',
      'typed local variable in helper': (w) =>
          '${list('row(i)')} '
          'Object row(int i) { final Object r = $w(); return r; }',
    };
    shapes.forEach((name, source) {
      test('$name: ListTile is not reported', () {
        expect(reportsIn(source('ListTile')), isFalse);
      });
      test('$name: SizedBox is reported', () {
        expect(reportsIn(source('SizedBox')), isTrue);
      });
    });

    // A top-level `row` builds a tile, but each source binds `row` to something
    // else, so the top-level function must not be matched.
    const topLevel = 'Object row(c, i) => ListTile();';
    final Map<String, String> shadowed = {
      'parameter call':
          'Object f(Function row) => '
          'ListView.builder(itemBuilder: (c, i) => row(c, i));',
      'parameter tear-off':
          'Object f(Function row) => ListView.builder(itemBuilder: row);',
      'local variable call':
          'Object f() { final row = other; return '
          'ListView.builder(itemBuilder: (c, i) => row(c, i)); }',
      'field call':
          'class A { final Function row; Object f() => '
          'ListView.builder(itemBuilder: (c, i) => row(c, i)); }',
      'field tear-off':
          'class A { final Function row; Object f() => '
          'ListView.builder(itemBuilder: row); }',
    };
    shadowed.forEach((name, source) {
      test('shadowed by $name is reported', () {
        expect(reportsIn('$source $topLevel'), isTrue);
      });
    });
    test('unshadowed tear-off of the same function is not reported', () {
      const source = 'Object f() => ListView.builder(itemBuilder: row);';
      expect(reportsIn('$source $topLevel'), isFalse);
    });

    test('adaptive named constructors are not reported', () {
      for (final type in ['SwitchListTile', 'CheckboxListTile']) {
        expect(reportsIn(list('$type.adaptive(value: true)')), isFalse);
      }
    });
    test('named constructor of a fixed-size widget is reported', () {
      expect(reportsIn(list('SizedBox.shrink()')), isTrue);
    });
  });

  group('pattern bindings shadow helpers', () {
    // A top-level `row` builds a tile; each source rebinds `row` by pattern.
    const topLevel = 'Object row(c, i) => ListTile();';
    const list = 'ListView.builder(itemBuilder: (c, i) => row(c, i))';
    final Map<String, String> bindings = {
      'declaration pattern':
          'Object f(p) { final (row, _) = p; return $list; }',
      'object field pattern':
          'Object f(p) { final Box(:row) = p; return $list; }',
      'for-in pattern':
          'Object f(p) { for (final (row, _) in p) { return $list; } }',
      'collection for-in pattern':
          'Object f(p) => [for (final (row, _) in p) $list];',
      'if-case': 'Object f(p) { if (p case final row?) { return $list; } }',
      'collection if-case': 'Object f(p) => [if (p case final row?) $list];',
      'switch statement case':
          'Object f(p) { switch (p) { case (final row, _): return $list; } }',
      'switch expression case':
          'Object f(p) => switch (p) { (final row, _) => $list, _ => null };',
    };
    bindings.forEach((name, source) {
      test('$name binding is not matched to the function', () {
        expect(reportsIn('$source $topLevel'), isTrue);
      });
    });

    // Binding some other name, or an else-branch, must not shadow.
    final Map<String, String> unshadowed = {
      'unrelated pattern name':
          'Object f(p) { final (other, _) = p; return $list; }',
      'else branch of if-case':
          'Object f(p) { if (p case final row?) {} else { return $list; } }',
    };
    unshadowed.forEach((name, source) {
      test('$name still reaches the function', () {
        expect(reportsIn('$source $topLevel'), isFalse);
      });
    });
  });

  group('lookup hardening', () {
    String list(String row) =>
        'Object f() => ListView.builder(itemBuilder: (c, i) => $row);';

    // Cycles must terminate; none of them ever produces a tile.
    final Map<String, String> cycles = {
      'self-referencing initializer':
          'Object f() => ListView.builder(itemBuilder: (c, i) '
          '{ final r = r; return r; });',
      'mutually referencing initializers':
          'Object f() => ListView.builder(itemBuilder: (c, i) '
          '{ final a = b; final b = a; return a; });',
      'mutually recursive helpers':
          '${list('a(i)')} Object a(i) => b(i); Object b(i) => a(i);',
      'self-recursive local closure':
          'Object f() { final r = (i) => r(i); '
          'return ListView.builder(itemBuilder: (c, i) => r(i)); }',
      'cyclic superclasses':
          'class A extends B { ${list('row(i)')} } class B extends A {}',
    };
    cycles.forEach((name, source) {
      test('$name terminates and is reported', () {
        expect(reportsIn(source), isTrue);
      });
    });

    // Each pair differs only in the widget built: tile exempt, box reported.
    final Map<String, String Function(String)> shapes = {
      'local closure call': (w) =>
          'Object f() { final row = (i) => $w(); '
          'return ListView.builder(itemBuilder: (c, i) => row(i)); }',
      'local closure tear-off': (w) =>
          'Object f() { final row = (c, i) => $w(); '
          'return ListView.builder(itemBuilder: row); }',
      'local declared in a switch case': (w) =>
          'Object f() => ListView.builder(itemBuilder: (c, i) '
          '{ switch (i) { case 0: final r = $w(); return r; } '
          'return Text("x"); });',
      'abstract mixin member implemented by superclass': (w) =>
          'class A extends B with M { ${list('row(i)')} } '
          'mixin M { Object row(int i); } '
          'class B { Object row(int i) => $w(); }',
      // The superclass static is not inherited, so the top-level one is used.
      'superclass static is not inherited': (w) =>
          'class A extends B { ${list('row(i)')} } '
          'class B { static Object row(int i) => Other(); } '
          'Object row(int i) => $w();',
    };
    shapes.forEach((name, source) {
      test('$name: ListTile is not reported', () {
        expect(reportsIn(source('ListTile')), isFalse);
      });
      test('$name: SizedBox is reported', () {
        expect(reportsIn(source('SizedBox')), isTrue);
      });
    });
  });

  // Static types only exist on resolved ASTs; the helper here is on another
  // object, so only the type can prove the row is a tile.
  group('resolved static type', () {
    Future<Set<String>> codes(String returnType) =>
        reportedRuleCodes(AvoidListViewWithoutItemExtentRule(), '''
class ListView {
  ListView.builder({Object? itemBuilder});
}
class ListTile {}
class SizedBox {}
class Rows {
  $returnType row() => $returnType();
}
Object f(Rows rows) => ListView.builder(itemBuilder: (c, i) => rows.row());
''');

    test('call typed as ListTile is not reported', () async {
      expect(await codes('ListTile'), isEmpty);
    });

    test('call typed as SizedBox is reported', () async {
      expect(await codes('SizedBox'), {'avoid_listview_without_item_extent'});
    });

    // Calling a function-typed value is a FunctionExpressionInvocation once
    // resolved, with only its static type to go on.
    Future<Set<String>> functionValue(String type) =>
        reportedRuleCodes(AvoidListViewWithoutItemExtentRule(), '''
class ListView {
  ListView.builder({Object? itemBuilder});
}
class ListTile {}
class SizedBox {}
class Rows {
  Rows(this.row);
  final $type Function() row;
  Object f() => ListView.builder(itemBuilder: (c, i) => row());
}
''');

    test('function-typed field returning ListTile is not reported', () async {
      expect(await functionValue('ListTile'), isEmpty);
    });

    test('function-typed field returning SizedBox is reported', () async {
      expect(await functionValue('SizedBox'), {
        'avoid_listview_without_item_extent',
      });
    });
  });

  group('NO report (false-positive guards)', () {
    test('shrinkWrap: true with default physics', () {
      expect(
        reports(
          'ListView.builder(shrinkWrap: true, itemCount: 3, '
          'itemBuilder: (c, i) => Text("x"))',
        ),
        isFalse,
      );
    });

    test('shrinkWrap: true + NeverScrollableScrollPhysics (still OK)', () {
      expect(
        reports(
          'ListView.builder(shrinkWrap: true, '
          'physics: const NeverScrollableScrollPhysics(), itemCount: 3, '
          'itemBuilder: (c, i) => Text("x"))',
        ),
        isFalse,
      );
    });

    test(
      'itemBuilder returns ListTile (optional subtitle = variable height)',
      () {
        expect(
          reports(
            'ListView.builder(itemCount: 3, itemBuilder: (c, i) => '
            'ListTile(title: Text("t"), subtitle: i.isEven ? Text("s") : null))',
          ),
          isFalse,
        );
      },
    );

    test('itemBuilder returns ExpansionTile', () {
      expect(
        reports(
          'ListView.builder(itemCount: 3, itemBuilder: (c, i) => '
          'ExpansionTile(title: Text("t")))',
        ),
        isFalse,
      );
    });

    test('itemBuilder (block body) returns CommonListTile wrapper', () {
      expect(
        reports(
          'ListView.builder(itemCount: 3, itemBuilder: (c, i) '
          '{ return CommonListTile(title: Text("t")); })',
        ),
        isFalse,
      );
    });

    test('itemBuilder returns CommonPanelExpandable wrapper', () {
      expect(
        reports(
          'ListView.builder(itemCount: 3, itemBuilder: (c, i) => '
          'CommonPanelExpandable(title: Text("t")))',
        ),
        isFalse,
      );
    });

    test('itemExtent present', () {
      expect(
        reports(
          'ListView.builder(itemExtent: 56, itemCount: 3, '
          'itemBuilder: (c, i) => Text("x"))',
        ),
        isFalse,
      );
    });

    test('ListView.separated is not this rule', () {
      expect(
        reports(
          'ListView.separated(itemCount: 3, '
          'itemBuilder: (c, i) => Text("x"), '
          'separatorBuilder: (c, i) => const Divider())',
        ),
        isFalse,
      );
    });
  });

  group('REPORT (true positives preserved)', () {
    test('plain scrolling, fixed-height row, no extent', () {
      expect(
        reports(
          'ListView.builder(itemCount: 3, itemBuilder: (c, i) => '
          'SizedBox(height: 56, child: Text("x")))',
        ),
        isTrue,
      );
    });

    test('plain scrolling, simple Text row, no shrinkWrap, no extent', () {
      expect(
        reports(
          'ListView.builder(itemCount: 3, itemBuilder: (c, i) => Text("x"))',
        ),
        isTrue,
      );
    });
  });
}

class _ListViewFinder extends RecursiveAstVisitor<void> {
  MethodInvocation? found;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final Expression? target = node.realTarget;
    if (found == null &&
        target is SimpleIdentifier &&
        target.name == 'ListView') {
      found = node;
    }
    super.visitMethodInvocation(node);
  }
}
