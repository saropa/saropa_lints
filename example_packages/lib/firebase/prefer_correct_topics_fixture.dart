// ignore_for_file: unused_local_variable, unused_element, uri_does_not_exist
// ignore_for_file: undefined_class, undefined_identifier

/// Fixture for `prefer_correct_topics` lint rule.
library;

import 'package:firebase_messaging/firebase_messaging.dart';

Future<void> bad(String id) async {
  // BAD: server-API prefix is not part of the topic name
  // expect_lint: prefer_correct_topics
  await FirebaseMessaging.instance.subscribeToTopic('/topics/news');
  // expect_lint: prefer_correct_topics
  await FirebaseMessaging.instance.unsubscribeFromTopic('user news');
  // expect_lint: prefer_correct_topics
  await FirebaseMessaging.instance.subscribeToTopic('user/$id');
}

Future<void> good(String id, String topic) async {
  // GOOD: only allowed characters
  await FirebaseMessaging.instance.subscribeToTopic('news');
  await FirebaseMessaging.instance.subscribeToTopic('user_$id');
  await FirebaseMessaging.instance.unsubscribeFromTopic('a-b.c~d%20');
  // GOOD: value is not a literal, so it cannot be checked
  await FirebaseMessaging.instance.subscribeToTopic(topic);
}
