/// Resolved behavior tests for `prefer_firebase_transaction_for_counters`,
/// `prefer_correct_topics` and
/// `require_firebase_email_enumeration_protection`.
///
/// All three match receivers by declaring package, so the fixtures resolve
/// against minimal on-disk Firebase packages built here.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saropa_lints/src/rules/packages/firebase_rules.dart';
import 'package:saropa_lints/src/saropa_lint_rule.dart';
import 'package:test/test.dart';

import '../../support/resolved_fix_apply.dart';
import '../../support/resolved_rule_harness.dart';
import '../../support/safe_delete.dart';

/// Package name to the source of its `lib/<name>.dart`. Only the declarations
/// the fixtures touch are modeled.
const Map<String, String> _stubs = <String, String>{
  'cloud_firestore': '''
class FieldValue {
  static FieldValue increment(num value) => FieldValue();
}
class DocumentSnapshot {
  DocumentReference get reference => DocumentReference();
  Map<String, dynamic>? data() => null;
  dynamic get(Object field) => null;
  dynamic operator [](Object field) => null;
}
class DocumentReference {
  Future<void> update(Map<Object, Object?> data) async {}
  Future<void> set(Map<String, Object?> data) async {}
  Future<DocumentSnapshot> get() async => DocumentSnapshot();
}
class Transaction {
  Future<DocumentSnapshot> get(DocumentReference ref) async =>
      DocumentSnapshot();
  void update(DocumentReference ref, Map<Object, Object?> data) {}
}
class FirebaseFirestore {
  static final FirebaseFirestore instance = FirebaseFirestore();
  Future<void> runTransaction(Future<void> Function(Transaction) body) async {}
}
''',
  'firebase_messaging': '''
class FirebaseMessaging {
  static final FirebaseMessaging instance = FirebaseMessaging();
  Future<void> subscribeToTopic(String topic) async {}
  Future<void> unsubscribeFromTopic(String topic) async {}
}
''',
  // Mirrors the real split: the exception lives in the platform interface.
  'firebase_auth_platform_interface': '''
class FirebaseAuthException implements Exception {
  String get code => '';
}
''',
  'firebase_auth': '''
export 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
''',
};

late Directory _project;

/// Writes the stub packages and a package config that points at them.
Directory _createProject() {
  final Directory root = Directory.systemTemp.createTempSync('saropa_fb_');
  void write(String relative, String content) {
    File(p.join(root.path, relative))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  for (final MapEntry<String, String> stub in _stubs.entries) {
    write(p.join('stubs', stub.key, 'lib', '${stub.key}.dart'), stub.value);
  }
  write(
    p.join('.dart_tool', 'package_config.json'),
    jsonEncode(<String, Object>{
      'configVersion': 2,
      'packages': <Object>[
        for (final String name in _stubs.keys)
          <String, String>{
            'name': name,
            'rootUri': '../stubs/$name/',
            'packageUri': 'lib/',
            'languageVersion': '3.11',
          },
      ],
    }),
  );
  write('pubspec.yaml', 'name: app\n');
  return root;
}

/// 1-based lines [rule] reports for [code].
Future<List<int>> _lines(SaropaLintRule rule, String code) async {
  final List<HarnessDiagnostic> diagnostics = await runRuleResolved(
    rule,
    code,
    projectRoot: _project,
  );
  return diagnostics.map((HarnessDiagnostic d) => d.line).toList()..sort();
}

/// Asserts the rule reports exactly the lines following its fixture markers.
Future<void> _expectFixture(SaropaLintRule rule) async {
  final String name = rule.code.lowerCaseName;
  final String source = File(
    'example_packages/lib/firebase/${name}_fixture.dart',
  ).readAsStringSync().replaceAll('\r\n', '\n');
  final List<String> lines = source.split('\n');
  final List<int> expected = <int>[
    for (int i = 0; i < lines.length; i++)
      if (lines[i].trim() == '// expect_lint: $name') i + 2,
  ];
  expect(expected, isNotEmpty);
  expect(await _lines(rule, source), expected);
}

/// [applyResolvedFix] against this file's stub project.
Future<String?> _applyFix(SaropaLintRule rule, String source) =>
    applyResolvedFix(rule, source, projectRoot: _project);

const String _store =
    "import 'package:cloud_firestore/cloud_firestore.dart';\n";

const String _push =
    "import 'package:firebase_messaging/firebase_messaging.dart';\n";

void main() {
  setUpAll(() => _project = _createProject());
  tearDownAll(() => safeDeleteDir(_project));

  group('prefer_firebase_transaction_for_counters', () {
    PreferFirebaseTransactionForCountersRule rule() =>
        PreferFirebaseTransactionForCountersRule();

    test('fixture lines match', () => _expectFixture(rule()));

    test('fires on map reads, reversed operands and cascades', () async {
      expect(
        await _lines(rule(), '''
import 'package:cloud_firestore/cloud_firestore.dart';
Future<void> f(DocumentReference ref, Map<String, int> data, int step) async {
  await ref.update({'likes': data['likes']! + step});
  await ref.update({'stats.likes': 1 + (data['likes'] ?? 0)});
  ref..update({'like_count': data['likeCount']! - 2});
}
'''),
        <int>[3, 4, 5],
      );
    });

    test('silent on look-alikes and unrelated arithmetic', () async {
      expect(
        await _lines(rule(), '''
import 'package:cloud_firestore/cloud_firestore.dart';
class Fake {
  void update(Map<String, Object> data) {}
}
Future<void> f(DocumentReference ref, Fake fake, int likes, int step) async {
  fake.update({'likes': likes + 1});
  await ref.update({'likes': likes + step});
  await ref.update({'likes': 1 - likes});
  await ref.update({'likes': likes * 2});
  await ref.update({'name': 'x', 'likes': likes});
}
'''),
        isEmpty,
      );
    });

    test('fix rewrites update arithmetic, negating subtraction', () async {
      const String source =
          '${_store}Future<void> f(DocumentReference r) async {\n'
          '  final snap = await r.get();\n'
          "  r.update({'likes': snap.get('likes') - 2});\n}\n";
      expect(
        await _applyFix(rule(), source),
        source.replaceFirst(
          "snap.get('likes') - 2",
          'FieldValue.increment(-2)',
        ),
      );
    });

    // Each body proves the old value came from the written document.
    const Map<String, String> fixable = <String, String>{
      'data map with a zero fallback':
          'final data = (await r.get()).data()!;\n'
          "r.update({'likes': (data['likes'] ?? 0) + 1});",
      'final local read':
          "final likes = (await r.get()).get('likes') as int;\n"
          "r.update({'likes': likes + 1});",
      'snapshot reference':
          'final snap = await r.get();\n'
          "snap.reference.update({'likes': snap['likes'] + 1});",
    };

    // None of these may be rewritten: the increment would store another value.
    const Map<String, String> unfixable = <String, String>{
      'copy from another object': "other.update({'likes': likes + 1});",
      'non-zero fallback':
          'final data = (await r.get()).data()!;\n'
          "r.update({'likes': (data['likes'] ?? 100) - 1});",
      'snapshot of another document':
          'final snap = await other.get();\n'
          "r.update({'likes': snap.get('likes') + 1});",
      'plain map': "r.update({'likes': map['likes']! + 1});",
      'another field':
          'final snap = await r.get();\n'
          "r.update({'stats.likes': snap.get('likes') + 1});",
    };

    String body(String statements) =>
        '${_store}Future<void> f(DocumentReference r, DocumentReference other, '
        'int likes, Map<String, int> map) async {\n$statements\n}\n';

    fixable.forEach((String name, String statements) {
      test('fix offered: $name', () async {
        expect(
          await _applyFix(rule(), body(statements)),
          contains('FieldValue.increment(1)'),
        );
      });
    });

    unfixable.forEach((String name, String statements) {
      test('no fix: $name', () async {
        expect(await _applyFix(rule(), body(statements)), isNull);
      });
    });

    test('reports direct writes inside runTransaction only', () async {
      expect(
        await _lines(rule(), '''
import 'package:cloud_firestore/cloud_firestore.dart';
Future<void> f(DocumentReference ref, int likes) async {
  await FirebaseFirestore.instance.runTransaction((tx) async {
    tx.update(ref, {'likes': likes + 1});
    await ref.update({'likes': likes + 1});
  });
}
'''),
        <int>[5],
      );
    });

    test('no fix for set, which replaces the document', () async {
      const String source =
          '${_store}void f(DocumentReference r, int likes) {\n'
          "  r.set({'likes': likes + 1});\n}\n";
      expect(await _applyFix(rule(), source), isNull);
    });
  });

  group('prefer_correct_topics', () {
    test(
      'fixture lines match',
      () => _expectFixture(PreferCorrectTopicsRule()),
    );

    test('fires on empty and over-long names', () async {
      expect(
        await _lines(PreferCorrectTopicsRule(), '''
import 'package:firebase_messaging/firebase_messaging.dart';
void f(FirebaseMessaging m) {
  m.subscribeToTopic('');
  m.subscribeToTopic('${'a' * 901}');
  m.subscribeToTopic('${'a' * 900}');
}
'''),
        <int>[3, 4],
      );
    });

    test('silent on a same-named class outside firebase_messaging', () async {
      expect(
        await _lines(PreferCorrectTopicsRule(), '''
class FirebaseMessaging {
  void subscribeToTopic(String topic) {}
}
void f(FirebaseMessaging m) => m.subscribeToTopic('/topics/news');
'''),
        isEmpty,
      );
    });

    test('fix removes the /topics/ prefix', () async {
      const String source =
          '${_push}void f(FirebaseMessaging m) {\n'
          "  m.subscribeToTopic('/topics/news');\n}\n";
      expect(
        await _applyFix(PreferCorrectTopicsRule(), source),
        source.replaceFirst('/topics/', ''),
      );
    });

    test('no fix when the rest of the name is still invalid', () async {
      const String source =
          '${_push}void f(FirebaseMessaging m) {\n'
          "  m.subscribeToTopic('/topics/a b');\n}\n";
      expect(await _applyFix(PreferCorrectTopicsRule(), source), isNull);
    });
  });

  group('require_firebase_email_enumeration_protection', () {
    RequireFirebaseEmailEnumerationProtectionRule rule() =>
        RequireFirebaseEmailEnumerationProtectionRule();

    test('fixture lines match', () => _expectFixture(rule()));

    test('fires on sibling ifs in an untyped catch', () async {
      expect(
        await _lines(rule(), '''
import 'package:firebase_auth/firebase_auth.dart';
String f(void Function() signIn) {
  try {
    signIn();
  } catch (e) {
    if (e is FirebaseAuthException && e.code == 'user-not-found') {
      return 'No such user here';
    }
    if (e is FirebaseAuthException && 'wrong-password' == e.code) {
      return 'Bad password given';
    }
  }
  return '';
}
'''),
        <int>[9],
      );
    });

    /// Source with the two codes shown through [call] in separate branches.
    String shown(String call) =>
        '''
import 'package:firebase_auth/firebase_auth.dart';
class Ui { void error(String s) {} void e(String s) {} }
class AppLogger { void error(String s) {} }
void f(FirebaseAuthException e, Ui toast, Ui snack, Ui dialog, Ui logger, AppLogger sink) {
  if (e.code == 'user-not-found') {
    $call('No user found for that email.');
  } else if (e.code == 'wrong-password') {
    $call('Wrong password provided.');
  }
}
''';

    for (final String call in <String>[
      'toast.error',
      'snack.e',
      'dialog.error',
    ]) {
      test('fires when shown through $call', () async {
        expect(await _lines(rule(), shown(call)), <int>[7]);
      });
    }

    // Recognized by receiver name (`logger`) or by type name (`AppLogger`).
    for (final String call in <String>[
      'logger.e',
      'logger.error',
      'sink.error',
    ]) {
      test('silent when only logged through $call', () async {
        expect(await _lines(rule(), shown(call)), isEmpty);
      });
    }

    test('silent without two differing messages', () async {
      expect(
        await _lines(rule(), '''
import 'package:firebase_auth/firebase_auth.dart';
void go(String route) {}
void f(FirebaseAuthException e) {
  if (e.code == 'user-not-found') {
    go('/register');
  } else if (e.code == 'wrong-password') {
    go('Bad password given');
  }
}
void g(FirebaseAuthException e) {
  if (e.code == 'user-not-found') {
    go('No such user here');
  }
}
'''),
        isEmpty,
      );
    });

    test('silent on a non-Firebase exception with the same codes', () async {
      expect(
        await _lines(rule(), '''
class FirebaseAuthException {
  String get code => '';
}
String f(FirebaseAuthException e) => switch (e.code) {
  'user-not-found' => 'No such user here',
  'wrong-password' => 'Bad password given',
  _ => '',
};
'''),
        isEmpty,
      );
    });
  });
}
