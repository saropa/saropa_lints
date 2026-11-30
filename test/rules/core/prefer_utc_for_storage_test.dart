// Behavioral tests for prefer_utc_for_storage detection shapes, run against
// fully resolved source via the resolved-rule harness.
library;

import 'package:saropa_lints/src/rules/core/async_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

const String _rule = 'prefer_utc_for_storage';

/// Declares a `toJson` whose block body is [body], with a nullable `at` and a
/// non-null `now` in scope, so each case differs only in the statements.
String _blockToJson(String body) =>
    '''
Map<String, Object?> toJson(DateTime? at, DateTime now) {
$body
}
''';

/// Serializes [expression] directly inside a storage call.
String _stored(String expression) =>
    '''
class Db {
  void save(Object? value) {}
}

void persist(Db db, DateTime? at, DateTime now, bool flag) {
  db.save(($expression)?.toIso8601String());
}
''';

/// A base class whose `at` is UTC by construction, followed by [rest].
String _withSubclass(String rest) =>
    '''
class Base {
  Base(DateTime now) : at = now.toUtc();
  final DateTime at;

  Map<String, Object?> toJson() => {'at': at.toIso8601String()};
}

$rest
''';

/// Registers one test per entry of [cases], expecting the rule to fire or not.
void _expectEach(
  Map<String, String> cases,
  String Function(String) source, {
  required bool fires,
}) {
  cases.forEach((String label, String input) {
    test('${fires ? 'fires' : 'does NOT fire'}: $label', () async {
      final codes = await reportedRuleCodes(
        PreferUtcForStorageRule(),
        source(input),
      );
      expect(codes, fires ? contains(_rule) : isNot(contains(_rule)));
    });
  });
}

void main() {
  group('epoch getters are time-zone independent', () {
    _expectEach(
      const <String, String>{
        'millisecondsSinceEpoch': 'now.millisecondsSinceEpoch',
        'microsecondsSinceEpoch': 'now.microsecondsSinceEpoch',
      },
      (String value) =>
          '''
class Db {
  void save(Object? value) {}
}

void persist(Db db, DateTime now) {
  db.save($value);
}
''',
      fires: false,
    );
  });

  group('block-bodied serialization members', () {
    _expectEach(
      const <String, String>{
        'returned map literal': "  return {'at': now.toIso8601String()};",
        'return nested in an if':
            "  if (at != null) {\n    return {'at': at.toIso8601String()};\n  }\n"
            '  return {};',
        'closure expression inside the returned map':
            "  return {'all': [now].map((d) => d.toIso8601String()).toList()};",
      },
      _blockToJson,
      fires: true,
    );
    _expectEach(
      const <String, String>{
        'display string that is not returned':
            "  final label = now.toIso8601String();\n  return {};",
        'return inside a nested closure':
            '  final label = () {\n    return now.toIso8601String();\n  };\n'
            '  return {};',
      },
      _blockToJson,
      fires: false,
    );
    // A return in a member that is not a serializer stores nothing.
    _expectEach(
      const <String, String>{'return from a display method': 'describe'},
      (String name) =>
          '''
String $name(DateTime now) {
  return now.toIso8601String();
}
''',
      fires: false,
    );
  });

  group('compound UTC expressions', () {
    _expectEach(
      const <String, String>{
        'null-guard ternary': 'at == null ? null : at.toUtc()',
        'ternary with two UTC branches': 'flag ? now.toUtc() : DateTime.utc(1)',
        'null fallback': 'at?.toUtc() ?? DateTime.timestamp()',
        'parenthesized branches': 'flag ? (now.toUtc()) : (null)',
        'null-check of a UTC expression': '(at?.toUtc())!',
        'arithmetic on a ternary':
            '(flag ? now.toUtc() : DateTime.utc(1)).add(Duration.zero)',
      },
      _stored,
      fires: false,
    );
    _expectEach(
      const <String, String>{
        'ternary with one local branch': 'flag ? now.toUtc() : now',
        'local fallback after ??': 'at?.toUtc() ?? now',
        'local left side of ??': 'at ?? now.toUtc()',
      },
      _stored,
      fires: true,
    );
  });

  group('getter overrides in the same file', () {
    _expectEach(
      const <String, String>{
        'subclass getter': '''
class Local extends Base {
  Local() : super(DateTime.now());
  @override
  DateTime get at => DateTime.now();
}''',
        'implementer field': '''
class Fake implements Base {
  @override
  DateTime at = DateTime.now();
  @override
  Map<String, Object?> toJson() => {};
}''',
        'mixin applied by a subclass': '''
mixin LocalAt {
  DateTime get at => DateTime.now();
}

class Mixed = Base with LocalAt;''',
      },
      _withSubclass,
      fires: true,
    );
    _expectEach(
      const <String, String>{
        'subclass that does not override': '''
class Child extends Base {
  Child() : super(DateTime.now());
}''',
        'unrelated class with a same-named getter': '''
class Other {
  DateTime get at => DateTime.now();
}''',
      },
      _withSubclass,
      fires: false,
    );
  });

  // A serializer word must end at a camelCase boundary: `encodedLabel` builds
  // display text and was reported only because it starts with "encode".
  group('serializer names match whole camelCase words', () {
    const List<String> serializers = <String>[
      'encode',
      'encodeUser',
      '_encode',
      'serialize',
      // A genuine `serialize` word; the purpose after it is not interpreted.
      'serializeForLog',
      'toJson',
      'toJSON',
      'toJsonBad',
      'toJsonString',
      'toMap',
      'toMapBad',
      'toMaps',
    ];
    const List<String> others = <String>[
      'encodedLabel',
      'encoderName',
      'encodingNote',
      'serializedLabel',
      'serializerName',
      'toMapperName',
      'toJsonschema',
    ];
    // Each shape reaches the name through a different path in the rule.
    final Map<String, String Function(String)> shapes =
        <String, String Function(String)>{
          'block body': (String name) =>
              '''
String $name(DateTime d) {
  return 'Seen \${d.toIso8601String()}';
}
''',
          'arrow body': (String name) =>
              '''
String $name(DateTime d) => 'Seen \${d.toIso8601String()}';
''',
          // No parameter list follows the name, so only the name can match.
          'arrow getter': (String name) =>
              '''
class View {
  View(this.d);
  DateTime d;
  String get $name => 'Seen \${d.toIso8601String()}';
}
''',
          'call argument': (String name) =>
              '''
String $name(String value) => value;

void show(DateTime d) {
  $name(d.toIso8601String());
}
''',
        };
    shapes.forEach((String shape, String Function(String) source) {
      group(shape, () {
        _expectEach(
          <String, String>{for (final String n in serializers) n: n},
          source,
          fires: true,
        );
        _expectEach(
          <String, String>{for (final String n in others) n: n},
          source,
          fires: false,
        );
      });
    });
  });
}
