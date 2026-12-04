// ignore_for_file: unused_local_variable, unused_element

/// Fixture for `avoid_ignoring_return_values` lint rule.
library;

import 'dart:collection';

// BAD: Should trigger avoid_ignoring_return_values
// expect_lint: avoid_ignoring_return_values
void _bad(List<int> list) {
  list.map((e) => e * 2); // Return value ignored — map result discarded
}

// GOOD: Should NOT trigger avoid_ignoring_return_values
void _good(List<int> list) {
  final doubled = list.map((e) => e * 2).toList(); // Return value used
}

// GOOD: Map mutation methods — return value is a convenience, side effect is the goal
void _goodMapMutation(Map<String, int> counts, Map<String, List<int>> grouped) {
  counts.update('key', (v) => v + 1, ifAbsent: () => 1);
  counts.putIfAbsent('other', () => 0);
  grouped.update('key', (v) => [...v, 1], ifAbsent: () => <int>[1]);
}

class _NameSpans {
  final List<String> spans = <String>[];
}

// GOOD: Project-local extension mutator matching the List.add convention —
// mutate-verb name, bool return, declared on an extension.
extension _NameTextSpanExtensions on _NameSpans {
  bool appendNamePart(String? part) {
    if (part == null || part.isEmpty) return false;
    spans.add(part);
    return true;
  }
}

void _goodExtensionMutator(_NameSpans target, String? givenName) {
  if (givenName != null && givenName.isNotEmpty) {
    target.appendNamePart(givenName); // Exempt — extension bool-mutator
  }
}

// BAD: Same mutate-verb name + bool return as appendNamePart above, but
// declared as a plain instance method (not on an extension). Proves the
// extension-only gate is load-bearing: the verb+bool shape alone is not a
// sufficient signal (a class method's bool return may be a real result the
// caller should check), so this must still lint even though it matches
// every other condition of the exemption.
class _NameBuilder {
  final List<String> parts = <String>[];

  bool appendPart(String? part) {
    if (part == null || part.isEmpty) return false;
    parts.add(part);
    return true;
  }
}

void _badNonExtensionMutator(_NameBuilder builder, String? part) {
  // expect_lint: avoid_ignoring_return_values
  builder.appendPart(part);
}

// GOOD: `computeHash` is not in the built-in allowlist or heuristic pattern,
// but the project allowlisted it via analysis_options_custom.yaml
// (`avoid_ignoring_return_values: safe_to_ignore: - computeHash`).
class _Hasher {
  int computeHash(String input) => input.hashCode;
}

void _goodConfigAllowlisted(_Hasher hasher) {
  hasher.computeHash('hello'); // Exempt — project-level config allowlist
}

// GOOD: verb as a later camelCase word in a local extension bool mutator.
extension _ActivityExtensions on _NameSpans {
  bool dbActivityAdd() => true;
  bool dbActivityAddForContact() => true;
  bool validateEmail() => true;
}

void _goodPrefixedVerbExtension(_NameSpans m) {
  m.dbActivityAdd(); // Exempt
  m.dbActivityAddForContact(); // Exempt
  // expect_lint: avoid_ignoring_return_values
  m.validateEmail();
}

// GOOD: Never-returning calls cannot have an ignored value.
Never _fail() => throw StateError('x');

void _goodNever(Object e, StackTrace s) {
  _fail();
  Error.throwWithStackTrace(e, s);
}

// GOOD: `Error.throwWithStackTrace` as the last statement of an async catch
// block, multi-line with a named-argument constructor (static type `Never`).
class _KeyStoreException implements Exception {
  const _KeyStoreException(this.message, {this.unsupported = false});
  final String message;
  final bool unsupported;
}

Future<int?> _goodNeverInAsyncCatch() async {
  try {
    return 1;
  } on Object catch (error, stack) {
    Error.throwWithStackTrace(
      _KeyStoreException('failed: $error', unsupported: true),
      stack,
    );
  }
}

// BAD: an ignored `Future<T>` (non-void) is still reported.
void _badIgnoredTimeout(Future<int> pending) {
  // expect_lint: avoid_ignoring_return_values
  pending.timeout(const Duration(seconds: 1));
}

// GOOD: `removeFirst` drops the head of a queue for its side effect, the
// counterpart of `removeLast`.
void _goodQueueDrain(Queue<int> queue, ListQueue<int> listQueue) {
  queue.removeFirst();
  listQueue.removeFirst();
  queue.removeLast();
}

// BAD: a discarded parse result is still reported.
void _badDiscardedParse() {
  // expect_lint: avoid_ignoring_return_values
  int.parse('1');
}

class _ObserverBinding {
  bool removeObserver(Object observer) => true;
}

// GOOD: teardown discards removeObserver's "was registered" flag.
void _goodRemoveObserver(_ObserverBinding binding, Object observer) {
  binding.removeObserver(observer);
}
