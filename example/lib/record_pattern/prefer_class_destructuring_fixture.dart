// ignore_for_file: unused_local_variable, unused_element

/// Fixture for `prefer_class_destructuring` lint rule.

class _User {
  _User(this.name, this.age, this.email);

  final String name;
  final int age;
  final String email;

  /// Mutable on purpose: reads of it must not count toward the threshold.
  int visits = 0;
}

// BAD: three final fields of one parameter read one at a time
String bad(_User user) {
  // expect_lint: prefer_class_destructuring
  final title = '${user.name} (${user.age})';
  return '$title ${user.email}';
}

// GOOD: destructured with an object pattern
String goodDestructured(_User user) {
  final _User(:name, :age, :email) = user;
  return '$name ($age) $email';
}

// GOOD: only two distinct fields
String goodTwoFields(_User user) {
  final title = '${user.name} (${user.age})';
  return '$title ${user.name}';
}

// GOOD: the third field is mutable
String goodMutableField(_User user) {
  return '${user.name} ${user.age} ${user.visits}';
}

// GOOD: the third read is conditional
String goodConditional(_User user, bool verbose) {
  final title = '${user.name} (${user.age})';
  if (verbose) {
    return user.email;
  }
  return title;
}

// GOOD: the parameter is reassigned
String goodReassigned(_User user) {
  final first = '${user.name} ${user.age}';
  user = _User('b', 2, 'c');
  return '$first ${user.email}';
}

void main() {}
