// ignore_for_file: unused_local_variable, unused_element
// ignore_for_file: undefined_function, undefined_identifier
// ignore_for_file: undefined_class, undefined_method

/// Fixture for `require_catch_logging` lint rule.

// dart:io supplies SocketException so the broad-IO-type BAD case resolves.
import 'dart:io';

// NOTE: require_catch_logging fires on catch blocks without
// logging or rethrow statements.
//
// BAD:
// try { ... } catch (e) { } // silently swallowed
//
// GOOD:
// try { ... } catch (e, st) { logger.error(e, stackTrace: st); }

// Undefined-by-design stand-ins for the fixture bodies below; only their
// shape (throws / returns / accepts) matters for exercising the rule, not
// their real implementation.
dynamic riskyCheck() => null;
void showStatus(String message) {}
void processFile(String path) {}

// BAD: catch neither logs, rethrows, nor responds via control flow -- the
// failure vanishes with only a UI side effect to show for it.
// expect_lint: require_catch_logging
void _bad600() {
  try {
    riskyCheck();
  } catch (e) {
    showStatus('failed');
  }
}

// GOOD: catch returns a fallback value. The caller still gets a safe
// result, so this is an intentional "degrade gracefully" response to the
// exception -- not a silent swallow. Mirrors the analyzer-version-probe
// pattern from bugs/require_catch_logging_false_positive_intentional_fallback.md.
dynamic _good600Return() {
  try {
    return riskyCheck();
  } on StateError {
    return false; // Documented fallback when the probe is unsupported.
  }
}

// GOOD: catch continues the loop. The bad item is skipped and the walk
// proceeds with the rest of the list, so the exception is handled via
// control flow, not dropped silently. Mirrors the skip-and-continue file
// walk pattern from the bug report.
void _good600Continue(List<String> files) {
  for (final file in files) {
    try {
      processFile(file);
    } on FormatException {
      // Narrow type: `on Exception` would be reported (too broad to
      // acknowledge one expected failure), so the walk names the failure.
      continue; // Malformed entry -- skip it.
    }
  }
}

// GOOD: catch breaks out of the loop. Stopping the walk on the first
// failure is a deliberate, controlled response to the exception, not a
// silent swallow.
void _good600Break(List<String> files) {
  for (final file in files) {
    try {
      processFile(file);
    } on FormatException {
      break; // Abort the walk entirely once one entry fails to parse.
    }
  }
}

// BAD: `on Exception` is too broad to count as acknowledging a specific
// failure, so a silent fallback is reported (e.g. a failed login).
// expect_lint: require_catch_logging
Future<bool> _bad600OnException() async {
  try {
    riskyCheck();
    return true;
  } on Exception {
    return false;
  }
}

// BAD: broad IO/network type, same reasoning (certificate or connection
// failures are security-relevant and must be logged).
// expect_lint: require_catch_logging
Future<bool> _bad600OnSocketException() async {
  try {
    riskyCheck();
    return true;
  } on SocketException {
    return false;
  }
}

// BAD: narrow type, but the body calls an unrelated method purely to look
// busy; the call is not logging, so the failure is still swallowed.
// expect_lint: require_catch_logging
String? _bad600NarrowWithCall(String s) {
  try {
    return Uri.decodeComponent(s);
  } on FormatException {
    showStatus('skipped');
    return null;
  }
}

// Typed-result stand-ins for the cases below.
enum _Status { ok, failed }

class _Result {
  const _Result(this.status, [this.text]);
  final _Status status;
  final String? text;
}

// GOOD: the failure is mapped to a typed result returned to the caller.
// Mirrors bugs/require_catch_logging_false_positive_typed_result_status_mapping.md.
_Result _good600TypedResult() {
  try {
    riskyCheck();
    return const _Result(_Status.ok);
  } on Object {
    return const _Result(_Status.failed);
  }
}

// GOOD: same with a non-const constructor call and a named/positional arg.
_Result _good600TypedResultNew() {
  try {
    riskyCheck();
    return const _Result(_Status.ok);
  } on Object {
    return _Result(_Status.failed, 'x');
  }
}

// BAD: returning null discards the failure.
// expect_lint: require_catch_logging
_Result? _bad600ReturnNull() {
  try {
    return riskyCheck() as _Result;
  } on Object {
    return null;
  }
}

// BAD: returning a bool literal discards the failure.
// expect_lint: require_catch_logging
bool _bad600ReturnFalse() {
  try {
    riskyCheck();
    return true;
  } on Object {
    return false;
  }
}

// BAD: empty catch.
// expect_lint: require_catch_logging
void _bad600Empty() {
  try {
    riskyCheck();
  } on Object {}
}

// BAD: two statements, not a pure typed-result mapping.
// expect_lint: require_catch_logging
_Result _bad600TwoStatements() {
  try {
    riskyCheck();
    return const _Result(_Status.ok);
  } on Object {
    showStatus('x');
    return const _Result(_Status.failed);
  }
}

// GOOD: typed catch is expected control flow; the generic sibling logs.
Object? _good600SiblingLogs() {
  try {
    return riskyCheck();
  } on StateError {
    return null;
  } on Object catch (error, stack) {
    print('$error $stack');
    return null;
  }
}

// BAD: near miss - sibling catch does not log either.
// expect_lint: require_catch_logging
Object? _bad600SiblingSilent() {
  try {
    return riskyCheck();
  } on StateError {
    return null;
  } on Object {
    showStatus('x');
    return null;
  }
}

// BAD: an empty typed catch is flagged even beside a logging sibling.
Object? _bad600SiblingLogsButEmpty() {
  try {
    return riskyCheck();
    // expect_lint: require_catch_logging
  } on StateError {
  } on Object catch (error, stack) {
    print('$error $stack');
    return null;
  }
}

// GOOD: narrow typed catch with NO exception variable returns a non-literal
// fallback (the tryParse idiom). Naming FormatException is the
// acknowledgement that this failure is expected. Mirrors
// bugs/require_catch_logging_false_positive_paramless_typed_catch_fallback.md.
String _good600TypedFallback(String s) {
  try {
    return Uri.decodeComponent(s);
  } on FormatException {
    return s;
  }
}

// GOOD: same with the wildcard discard marker.
String _good600TypedWildcard(String s) {
  try {
    return Uri.decodeComponent(s);
  } on FormatException catch (_) {
    return s;
  }
}

// BAD: catch-all `on Object` returning a non-literal still discards the
// failure -- only narrow types are exempt.
// expect_lint: require_catch_logging
String _bad600ObjectReturnsValue(String s) {
  try {
    return Uri.decodeComponent(s);
  } on Object {
    return s;
  }
}

// BAD: untyped catch whose variable is discarded (C1) keeps reporting.
// expect_lint: require_catch_logging
String _bad600UntypedDiscarded(String s) {
  try {
    return Uri.decodeComponent(s);
  } catch (e) {
    return s;
  }
}

// BAD: narrow typed but empty body -- nothing handles the failure.
// expect_lint: require_catch_logging
void _bad600TypedEmpty() {
  try {
    Uri.decodeComponent('%');
  } on FormatException {}
}

// BAD: narrow typed catch with no control flow (UI side effect only).
// expect_lint: require_catch_logging
void _bad600TypedNoControlFlow(String s) {
  try {
    Uri.decodeComponent(s);
  } on FormatException {
    showStatus('x');
  }
}

// GOOD: the returned expression may call; the body itself calls nothing.
String _good600ReturnCallExpr(String s) {
  try {
    return Uri.decodeComponent(s);
  } on FormatException {
    return (int.tryParse(s) ?? 0).toString();
  }
}

// GOOD: bare `return null`-style fallback with no call.
String? _good600ReturnNull(String s) {
  try {
    return Uri.decodeComponent(s);
  } on FormatException {
    return null;
  }
}

// BAD: local declaration whose initializer calls something.
// expect_lint: require_catch_logging
String? _bad600CallInDeclaration(String s) {
  try {
    return Uri.decodeComponent(s);
  } on FormatException {
    final String x = s.trim();
    return x;
  }
}

// BAD: call hidden in a nested block.
// expect_lint: require_catch_logging
String? _bad600CallInNestedBlock(String s) {
  try {
    return Uri.decodeComponent(s);
  } on FormatException {
    if (s.isEmpty) {
      s.trim();
    }
    return null;
  }
}

// BAD: assignment whose right side is a call.
// expect_lint: require_catch_logging
String? _bad600CallInAssignment(String s) {
  try {
    return Uri.decodeComponent(s);
  } on FormatException {
    s = s.trim();
    return s;
  }
}

void main() {}
