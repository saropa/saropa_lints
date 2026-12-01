/// Copying the immutable contract `ApiChange` as the later diff stages fill
/// in fields. Kept in the diff component because the contract is frozen.
library;

import '../contract/diff_file.dart';

/// A copy of [c] with the given later-stage fields replaced.
ApiChange copyChange(
  ApiChange c, {
  SinceInfo? since,
  SinceInfo? deprecatedSince,
  List<String>? changelog,
}) => ApiChange(
  id: c.id,
  kind: c.kind,
  declarationKind: c.declarationKind,
  libraries: c.libraries,
  breaking: c.breaking,
  since: since ?? c.since,
  deprecatedSince: deprecatedSince ?? c.deprecatedSince,
  deprecation: c.deprecation,
  before: c.before,
  after: c.after,
  changelog: changelog ?? c.changelog,
);
