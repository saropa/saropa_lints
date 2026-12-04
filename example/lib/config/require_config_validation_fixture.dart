// ignore_for_file: unused_local_variable, unused_element, unused_field

/// Fixture for `require_config_validation` lint rule.

// BAD: undefaulted value used without any check
// expect_lint: require_config_validation
const String badApiUrl = String.fromEnvironment('API_URL');

class BadConfig {
  // BAD: a missing define silently becomes 0
  // expect_lint: require_config_validation
  static const int maxRetries = int.fromEnvironment('MAX_RETRIES');
}

void useBad() {
  print(badApiUrl);
  print(BadConfig.maxRetries);
}

// GOOD: checked for emptiness
const String checkedUrl = String.fromEnvironment('CHECKED_URL');

// GOOD: range checked
const int checkedLimit = int.fromEnvironment('LIMIT');

// GOOD: presence checked by name
const String presentUrl = String.fromEnvironment('PRESENT_URL');
const bool hasPresentUrl = bool.hasEnvironment('PRESENT_URL');

// GOOD: explicit default
const String defaulted = String.fromEnvironment('X', defaultValue: 'x');

// GOOD: false when undefined is the opt-in flag idiom
const bool verbose = bool.fromEnvironment('VERBOSE');

void validate() {
  if (checkedUrl.isEmpty) throw StateError('CHECKED_URL is not defined');
  assert(checkedLimit > 0);
}

void main() {}
