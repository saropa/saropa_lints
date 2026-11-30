// ignore_for_file: unused_element
// Test fixture for: require_isolate_for_heavy and avoid_json_in_main
// Server-side Dart: no Flutter import, in a non-Flutter package. There is no UI
// thread to block, so NOTHING in this file may lint.

import 'dart:convert';
import 'dart:io';

// GOOD: response encoding of a local (non-literal) value.
Future<void> _goodServerEncode(HttpResponse response) async {
  final result = <String, Object>{'status': 'ok', 'count': 42};
  response.write(jsonEncode(result));
  await response.close();
}

// GOOD: decoding a request body.
Future<void> _goodServerDecode(HttpRequest request) async {
  final body = await utf8.decoder.bind(request).join();
  jsonDecode(body);
}
