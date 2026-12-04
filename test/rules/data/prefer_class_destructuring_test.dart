// Resolved-analyzer tests for `prefer_class_destructuring`: the rule needs
// element resolution (field vs getter, final local, class vs record), so a
// syntactic scan cannot exercise it.
library;

import 'package:saropa_lints/src/rules/data/record_pattern_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Shared declarations prepended to every snippet.
const String _types = '''
class User {
  User(this.name, this.age, this.email);
  final String name;
  final int age;
  final String email;
  int visits = 0;
  String get label => name;
  static const String kind = 'user';
}
User make() => User('a', 1, 'b');
void use(Object? a, [Object? b, Object? c]) {}
''';

/// Number of diagnostics the rule reports for [body].
Future<int> _count(String body) async {
  final diagnostics = await runRuleResolved(
    PreferClassDestructuringRule(),
    '$_types\n$body',
  );
  return diagnostics.length;
}

void main() {
  group('prefer_class_destructuring fires', () {
    final Map<String, String> bad = <String, String>{
      'on a parameter': 'void f(User u) { use(u.name, u.age, u.email); }',
      'on a final local':
          'void f() { final u = make(); use(u.name); use(u.age); '
          'use(u.email); }',
      'on a promoted nullable parameter':
          'void f(User? u) { if (u == null) return; '
          'use(u.name, u.age, u.email); }',
      'on reads in if conditions':
          'void f(User u) { use(u.name, u.age); if (u.email.isEmpty) {} }',
    };
    bad.forEach((String label, String body) {
      test(label, () async => expect(await _count(body), 1));
    });

    test('once per block even with many reads', () async {
      expect(
        await _count(
          'void f(User u) { use(u.name, u.age, u.email); '
          'use(u.name, u.age, u.email); }',
        ),
        1,
      );
    });
  });

  group('prefer_class_destructuring stays silent', () {
    final Map<String, String> good = <String, String>{
      'two distinct fields':
          'void f(User u) { use(u.name, u.age); use(u.name, u.age); }',
      'mutable field': 'void f(User u) { use(u.name, u.age, u.visits); }',
      'declared getter': 'void f(User u) { use(u.name, u.age, u.label); }',
      'non-final local':
          'void f() { var u = make(); use(u.name, u.age, u.email); }',
      'reassigned parameter':
          'void f(User u) { use(u.name, u.age, u.email); u = make(); }',
      'pattern-assigned parameter':
          'void f(User u) { use(u.name, u.age, u.email); (u,) = (make(),); }',
      'nullable receiver':
          'void f(User? u) { use(u?.name, u?.age, u?.email); }',
      'conditional reads':
          'void f(User u, bool b) { use(u.name, u.age); '
          'if (b) use(u.email); use(b ? u.email : null); '
          'use(b && u.email.isEmpty); }',
      'reads split across blocks':
          'void f(User u) { use(u.name, u.age); { use(u.email); } }',
      'reads in a closure':
          'void f(User u) { use(u.name, u.age); use(() => u.email); }',
      'different objects':
          'void f(User a, User b) { use(a.name, b.age, a.email); }',
      'record receiver':
          'void f(({int a, int b, int c}) r) { use(r.a, r.b, r.c); }',
      'SDK type':
          'void f(List<int> l) { use(l.length, l.hashCode, l.isEmpty); }',
      'top-level variable':
          'final User g = make(); void f() { use(g.name, g.age, g.email); }',
    };
    good.forEach((String label, String body) {
      test(label, () async => expect(await _count(body), 0));
    });
  });
}
