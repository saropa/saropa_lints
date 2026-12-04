// ignore_for_file: unused_local_variable, unused_element, uri_does_not_exist
// ignore_for_file: undefined_class, undefined_identifier

/// Fixture for `prefer_firebase_transaction_for_counters` lint rule.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

Future<void> bad(DocumentReference ref, int likes, int currentViews) async {
  // BAD: writes a value computed from an earlier read
  // expect_lint: prefer_firebase_transaction_for_counters
  await ref.update({'likes': likes + 1});
  // expect_lint: prefer_firebase_transaction_for_counters
  await ref.update({'views': currentViews - 1});
  final DocumentSnapshot snapshot = await ref.get();
  // expect_lint: prefer_firebase_transaction_for_counters
  await ref.set({'score': (snapshot.get('score') as int) + 10});
}

Future<void> good(DocumentReference ref, int likes, int price, int tax) async {
  // GOOD: server-side increment
  await ref.update({'likes': FieldValue.increment(1)});
  // GOOD: arithmetic on values other than the written field
  await ref.update({'total': price + tax});
  await ref.update({'page': likes + 1});
  // GOOD: not a Firestore reference
  <String, Object>{}.addAll({'likes': likes + 1});
}

Future<void> goodTransaction(DocumentReference ref) async {
  // GOOD: read and write through the transaction
  await FirebaseFirestore.instance.runTransaction((Transaction t) async {
    final DocumentSnapshot snapshot = await t.get(ref);
    t.update(ref, {'likes': (snapshot.get('likes') as int) + 1});
  });
}

Future<void> badTransaction(DocumentReference ref) async {
  await FirebaseFirestore.instance.runTransaction((Transaction t) async {
    final DocumentSnapshot snapshot = await t.get(ref);
    // BAD: a direct write bypasses the transaction
    // expect_lint: prefer_firebase_transaction_for_counters
    await ref.update({'likes': (snapshot.get('likes') as int) + 1});
  });
}
