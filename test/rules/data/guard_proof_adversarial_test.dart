// Adversarial probes for the guard proofs in lib/src/guard_proof_utils.dart:
// aliasing, closures, tear-offs, cascades, extension methods, getters,
// setters and operators that can undo a proof between the guard and the use.
// Every case here must still be REPORTED; a silent result is a proof hole.
library;

import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

void main() {
  /// Registers one test per snippet, expecting [count] diagnostics from the
  /// rule built by [rule].
  void cases(
    SaropaLintRule Function() rule,
    int count,
    Map<String, String> snippets,
  ) {
    for (final MapEntry<String, String> entry in snippets.entries) {
      test(entry.key, () async {
        final diags = await runRuleResolved(rule(), entry.value);
        expect(diags, hasLength(count), reason: entry.value);
      });
    }
  }

  group('avoid_null_assertion adversarial -> reported', () {
    cases(AvoidNullAssertionRule.new, 1, <String, String>{
      'call inside an enclosing != null branch':
          'class C { String? _u; void reset() { _u = null; } '
          'void f() { if (_u != null) { reset(); print(_u!); } } }',
      // Regression: the window started at the inner ternary that only
      // mentions `_u`, skipping `reset()` after the real outer guard.
      'call after the outer guard, inner condition only mentions it':
          'class C { String? _u; void reset() { _u = null; } '
          'int f(String o) { if (_u != null) { reset(); '
          'final n = _u == o ? 0 : _u!.length; return n; } return 0; } }',
      // Regression: a local function stopped the walk, so its deferred `!`
      // was exempt while the equivalent closure was reported.
      'local function under the guard runs after a reset':
          'class C { String? _u; void reset() { _u = null; } '
          'void f() { if (_u != null) { void show() => print(_u!); '
          'reset(); show(); } } }',
      'call on the right of && after the check':
          'class C { String? _u; bool reset() { _u = null; return true; } '
          'bool f() => _u != null && reset() && _u!.isEmpty; }',
      'call in a ternary branch before the use':
          'class C { String? _u; int reset() { _u = null; return 0; } '
          'void g(int a, String b) {} '
          'void f() { _u != null ? g(reset(), _u!) : null; } }',
      'cascade assignment nulls the property':
          'class C { String? u; } '
          'void f(C c) { if (c.u == null) return; c..u = null; '
          'final s = c.u!; print(s); }',
      'alias assignment nulls the property':
          'class C { String? u; } '
          'void f(C c) { final d = c; if (c.u == null) return; d.u = null; '
          'final s = c.u!; print(s); }',
      'local closure that nulls the local is called':
          'void f(String? x) { final reset = () { x = null; }; '
          'if (x == null) return; reset(); print(x!); }',
      'method tear-off handed to a call':
          'class C { String? _u; void reset() { _u = null; } '
          'void f(void Function(void Function()) run) { '
          'if (_u == null) return; run(reset); print(_u!); } }',
      'extension method nulls the field':
          'class C { String? u; } '
          'extension on C { void clear() { u = null; } } '
          'void f(C c) { if (c.u == null) return; c.clear(); '
          'final s = c.u!; print(s); }',
      'setter nulls the field':
          'class C { String? _u; set v(int x) { _u = null; } '
          'void f() { if (_u == null) return; v = 1; final s = _u!; '
          'print(s); } }',
      'getter nulls the field':
          'class C { String? _u; int get g { _u = null; return 1; } '
          'void f() { if (_u == null) return; final n = g; final s = _u!; '
          'print(s); print(n); } }',
      'user operator nulls the field':
          'class C { String? _u; C operator +(int o) { _u = null; '
          'return this; } '
          'void f() { if (_u == null) return; final c = this + 1; '
          'final s = _u!; print(s); print(c); } }',
      'user index operator nulls the field':
          'class C { String? _u; int operator [](int i) { _u = null; '
          'return i; } '
          'void f() { if (_u == null) return; final n = this[0]; '
          'final s = _u!; print(s); print(n); } }',
      'extension getter nulls the field':
          'class C { String? u; } '
          'extension on C { int get g { u = null; return 1; } } '
          'void f(C c) { if (c.u == null) return; final n = c.g; '
          'final s = c.u!; print(s); print(n); }',
    });
  });

  group('avoid_unsafe_collection_methods adversarial -> reported', () {
    cases(AvoidUnsafeCollectionMethodsRule.new, 1, <String, String>{
      'cascade clear after add':
          'void f(List<int> l) { l.add(1); l..clear(); print(l.last); }',
      'alias of a parameter cleared':
          'void f(List<int> l) { final m = l; l.add(1); m.clear(); '
          'print(l.last); }',
      'extension method on the list':
          'extension on List<int> { void wipe() => clear(); } '
          'void f(List<int> l) { l.add(1); l.wipe(); print(l.last); }',
      'getter clears the field list':
          'class A { final List<int> l = []; '
          'int get g { l.clear(); return 0; } '
          'int f() { l.add(1); final x = g; return l.last + x; } }',
      'setter clears the field list':
          'class A { final List<int> l = []; set s(int v) { l.clear(); } '
          'int f() { l.add(1); s = 1; return l.last; } }',
      'user operator clears the field list':
          'class A { final List<int> l = []; '
          'A operator -(int v) { l.clear(); return this; } '
          'int f() { l.add(1); final a = this - 1; return l.last + '
          'a.l.length; } }',
      'private local stored into a field, then cleared through it':
          'class A { List<int> _keep = []; void r() => _keep.clear(); '
          'int f() { final xs = <int>[]; _keep = xs; xs.add(1); r(); '
          'return xs.last; } }',
      'private local captured by a closure handed out':
          'void Function()? _cb; '
          'int f() { final xs = <int>[]; _cb = () => xs.clear(); xs.add(1); '
          '_cb!(); return xs.last; }',
    });
  });
}
