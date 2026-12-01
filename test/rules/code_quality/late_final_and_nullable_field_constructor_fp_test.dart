// Resolved-analyzer regression tests for two constructor-related false
// positives:
//   - avoid_public_late_final_without_initializer ignored that the declaring
//     class assigns the field during construction.
//   - avoid_unnecessary_nullable_fields ignored that a `this.x` formal can
//     pass null.
// Each group pins both the silenced shape and the shapes that must still fire.
library;

import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Number of diagnostics [rule] reports for [code].
Future<int> _count(SaropaLintRule rule, String code) async =>
    (await runRuleResolved(rule, code)).length;

void main() {
  group('avoid_public_late_final_without_initializer', () {
    Future<int> count(String code) =>
        _count(AvoidPublicLateFinalWithoutInitializerRule(), code);

    test('silent: private class assigns in a constructor body', () async {
      expect(
        await count('''
class _Node<T> {
  _Node(T value) {
    this.value = value;
  }
  _Node.head();
  late final T value;
}
'''),
        0,
      );
    });

    test('silent: every generative constructor of a public class', () async {
      expect(
        await count('''
class Task {
  Task(String v) {
    id = v;
  }
  Task.formal(this.id);
  Task.list(String v) : id = v;
  Task.redirect() : this('a');
  factory Task.make() => Task('b');
  late final String id;
}
'''),
        0,
      );
    });

    test('fires: public class with a non-assigning constructor', () async {
      expect(
        await count('''
class Task {
  Task(String v) {
    id = v;
  }
  Task.empty();
  late final String id;
}
'''),
        1,
      );
    });

    test('fires: private class that never assigns the field', () async {
      expect(
        await count('''
class _Task {
  _Task();
  late final String id;
}
'''),
        1,
      );
    });

    test('fires: assignment is conditional or hits a parameter', () async {
      expect(
        await count('''
class Conditional {
  Conditional(bool b) {
    if (b) id = 'a';
  }
  late final String id;
}
class Shadowed {
  Shadowed(String id) {
    id = 'a';
  }
  late final String id;
}
'''),
        2,
      );
    });

    test('fires: static field assigned by a constructor', () async {
      expect(
        await count('''
class _Task {
  _Task() {
    config = 'a';
  }
  static late final String config;
}
'''),
        1,
      );
    });
  });

  group('avoid_unnecessary_nullable_fields', () {
    Future<int> count(String code) =>
        _count(AvoidUnnecessaryNullableFieldsRule(), code);

    test('silent: positional, named, optional and required formals', () async {
      expect(
        await count('''
class Positional {
  const Positional(this.x);
  final String? x;
}
class Named {
  Named({this.x});
  final String? x;
}
class Optional {
  Optional([this.x]);
  final String? x;
}
class RequiredNamed {
  RequiredNamed({required this.x});
  final String? x;
}
class Defaulted {
  Defaulted({this.x = 'a'});
  final String? x;
}
class ExplicitNullable {
  ExplicitNullable(String? this.x);
  final String? x;
}
'''),
        0,
      );
    });

    test('fires: explicitly non-nullable formal', () async {
      expect(
        await count('''
class Typed {
  Typed(String this.x);
  final String? x;
}
class TypedNamed {
  TypedNamed({required String this.x});
  final String? x;
}
'''),
        2,
      );
    });

    test('fires: non-null initializer expression', () async {
      expect(
        await count('''
class AlwaysSet {
  AlwaysSet(String n) : name = n;
  String? name;
}
'''),
        1,
      );
    });
  });
}
