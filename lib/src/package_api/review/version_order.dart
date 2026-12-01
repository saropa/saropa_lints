/// Semantic version comparison for component (d). Review state, diff
/// discovery and the "predates the reviewed version" filter all order
/// versions, so the tolerant comparison lives in one place.
library;

import 'package:pub_semver/pub_semver.dart';

/// Compares [a] and [b] as semantic versions; null when either does not
/// parse, so callers must decide what an unorderable pair means instead of
/// getting a misleading string order (`1.10.0` sorting before `1.9.0`).
int? compareVersions(String a, String b) {
  try {
    return Version.parse(a).compareTo(Version.parse(b));
  } on FormatException {
    return null;
  }
}
