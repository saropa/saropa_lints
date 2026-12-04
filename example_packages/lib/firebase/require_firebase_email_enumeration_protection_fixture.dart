// ignore_for_file: unused_local_variable, unused_element, uri_does_not_exist
// ignore_for_file: undefined_class, undefined_identifier
// ignore_for_file: non_type_in_catch_clause

/// Fixture for `require_firebase_email_enumeration_protection` lint rule.
library;

import 'package:firebase_auth/firebase_auth.dart';

void show(String message) {}

Future<void> badIf(Future<void> Function() signIn) async {
  try {
    await signIn();
  } on FirebaseAuthException catch (e) {
    if (e.code == 'user-not-found') {
      show('No user found for that email.');
      // BAD: tells the attacker the email exists
      // expect_lint: require_firebase_email_enumeration_protection
    } else if (e.code == 'wrong-password') {
      show('Wrong password provided.');
    }
  }
}

String badSwitch(FirebaseAuthException e) {
  switch (e.code) {
    case 'user-not-found':
      return 'No account with that email.';
    // BAD
    // expect_lint: require_firebase_email_enumeration_protection
    case 'wrong-password':
      return 'That password is incorrect.';
    default:
      return 'Sign in failed.';
  }
}

String badSwitchExpression(FirebaseAuthException e) => switch (e.code) {
  'user-not-found' => 'No account with that email.',
  // expect_lint: require_firebase_email_enumeration_protection
  'wrong-password' => 'That password is incorrect.',
  _ => 'Sign in failed.',
};

String goodCombined(FirebaseAuthException e) => switch (e.code) {
  'user-not-found' || 'wrong-password' => 'Incorrect email or password.',
  _ => 'Sign in failed.',
};

String goodFallThrough(FirebaseAuthException e) {
  switch (e.code) {
    case 'user-not-found':
    case 'wrong-password':
      return 'Incorrect email or password.';
    default:
      return 'Sign in failed.';
  }
}

void goodSameMessage(FirebaseAuthException e) {
  // GOOD: separate branches, identical text; log text may differ
  if (e.code == 'user-not-found') {
    print('sign in: unknown email');
    show('Incorrect email or password.');
  } else if (e.code == 'wrong-password') {
    print('sign in: bad password');
    show('Incorrect email or password.');
  }
}
