import 'package:saropa_lints/src/rules/core/async_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Resolved tests for `avoid_future_ignore`: `ignore()` on a future that is
/// still awaited or returned later discards nothing and must stay silent.
void main() {
  /// Shared declarations so each case is only the function under test.
  const preamble = '''
import 'dart:async';

Future<int> fetch() async => 1;

class Holder {
  Holder(this.pending);
  Future<int> pending;
  Future<int> get fresh => fetch();
}
''';

  /// Number of diagnostics the rule reports for [body].
  Future<int> count(String body) async {
    final diags = await runRuleResolved(
      AvoidFutureIgnoreRule(),
      '$preamble$body',
    );
    return diags.length;
  }

  /// Registers one case expecting [expected] reports.
  void check(String name, int expected, String body) {
    test(name, () async => expect(await count(body), expected));
  }

  group('avoid_future_ignore: consumed later (no report)', () {
    check('Completer.future awaited and returned (bug reproducer)', 0, '''
Future<T> race<T>(Future<T> Function() fn, Completer<T> c) async {
  c.future.ignore();
  final T result = await fn();
  if (!c.isCompleted) c.complete(result);
  return await c.future;
}
''');
    check('awaited inside try after another await', 0, '''
Future<int> f(Completer<int> c) async {
  c.future.ignore();
  try {
    final int result = await fetch();
    if (!c.isCompleted) c.complete(result);
    return await c.future;
  } catch (_) {
    rethrow;
  }
}
''');
    check('local returned without await', 0, '''
Future<int> f() {
  final Future<int> p = fetch();
  p.ignore();
  return p;
}
''');
    check('field via this, awaited unqualified', 0, '''
class A {
  A(this.p);
  final Future<int> p;
  Future<void> run() async {
    this.p.ignore();
    await p;
  }
}
''');
    check('ignore inside if, awaited after it', 0, '''
Future<void> f(Future<int> p, bool b) async {
  if (b) p.ignore();
  await p;
}
''');
  });

  group('avoid_future_ignore: still reported', () {
    check('never consumed', 1, '''
void f(Future<int> p) => p.ignore();
''');
    check('call result, even if the same call is awaited', 1, '''
Future<void> f() async {
  fetch().ignore();
  await fetch();
}
''');
    check('a different completer is awaited', 1, '''
Future<void> f(Completer<int> a, Completer<int> b) async {
  a.future.ignore();
  await b.future;
}
''');
    check('same field name on a different object', 1, '''
Future<void> f(Holder a, Holder b) async {
  a.pending.ignore();
  await b.pending;
}
''');
    check('hand-written getter builds a new future', 1, '''
Future<void> f(Holder h) async {
  h.fresh.ignore();
  await h.fresh;
}
''');
    check('variable reassigned before the await', 1, '''
Future<void> f() async {
  var p = fetch();
  p.ignore();
  p = fetch();
  await p;
}
''');
    check('prefix of the receiver reassigned', 1, '''
Future<void> f(Holder h) async {
  h.pending.ignore();
  h = Holder(fetch());
  await h.pending;
}
''');
    check('reassigned by the loop around ignore', 1, '''
Future<void> f(int n) async {
  var p = fetch();
  for (var i = 0; i < n; i++) {
    p = fetch();
    p.ignore();
  }
  await p;
}
''');
    check('awaited only before the ignore', 1, '''
Future<void> f(Future<int> p, bool b) async {
  if (b) {
    await p;
    return;
  }
  p.ignore();
}
''');
    check('awaited only inside a closure', 1, '''
void f(Future<int> p, List<Future<void> Function()> later) {
  p.ignore();
  later.add(() async => await p);
}
''');
    check('branch with ignore returns first', 1, '''
Future<void> f(Future<int> p, bool b) async {
  if (b) {
    p.ignore();
    return;
  }
  await p;
}
''');
    check('awaited only in the else branch', 1, '''
Future<void> f(Future<int> p, bool b) async {
  if (b) {
    p.ignore();
  } else {
    await p;
  }
}
''');
    check('awaited only in another switch case', 1, '''
Future<void> f(Future<int> p, int n) async {
  switch (n) {
    case 0:
      p.ignore();
    case 1:
      await p;
  }
}
''');
  });
}
