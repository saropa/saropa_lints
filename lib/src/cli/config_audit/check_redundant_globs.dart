/// Check `redundant_exclude_glob`.
///
/// In `files.watcherExclude`, `files.exclude` and `search.exclude` of
/// `settings.json`, flags an entry whose glob is provably covered by another
/// entry of the same map, when both are literally `true`. Precision is
/// preferred over coverage (a wrong "remove this" costs a user a slow
/// watcher or a hidden file), so an entry is skipped when:
///
/// * either glob uses syntax `glob_cover.dart` cannot reason about;
/// * the map has any non-`true` entry (`false` re-include, `{"when": ...}`
///   condition, anything else) that is not provably disjoint from it;
/// * its only coverer is itself covered by some other entry, so mutually
///   covering entries are never all reported for removal.
///
/// Stale versioned paths (an exclude for a folder that no longer exists) are
/// out of scope: proving staleness needs the file system at a point in time.
library;

import 'audit_check_ids.dart';
import 'audit_finding.dart';
import 'glob_cover.dart';
import 'jsonc_document.dart';
import 'jsonc_nodes.dart';
import 'member_removal.dart';

/// Settings whose values are `glob -> true|false|{when}` maps.
const List<String> kExcludeSettingKeys = <String>[
  'files.watcherExclude',
  'files.exclude',
  'search.exclude',
];

/// A supported `true` entry with its parsed segments.
typedef _Entry = ({int index, JsonMember member, List<String> segments});

/// Runs the check over each exclude map in [settings].
List<AuditIssue> checkRedundantExcludeGlobs(JsoncDocument settings) {
  final JsonObject? root = settings.rootObject;
  if (root == null) return const <AuditIssue>[];
  final List<AuditIssue> issues = <AuditIssue>[];
  for (final String setting in kExcludeSettingKeys) {
    final JsonNode? map = root.lastMember(setting)?.value;
    if (map is JsonObject) issues.addAll(_redundantIn(settings, setting, map));
  }
  return issues;
}

/// Issues for one exclude map.
List<AuditIssue> _redundantIn(
  JsoncDocument doc,
  String setting,
  JsonObject map,
) {
  final List<_Entry> entries = _trueEntries(map);
  // Keys whose effective value is not `true` can re-include or condition
  // paths; any overlap with them voids a redundancy proof.
  final List<String> others = <String>[
    for (final JsonMember m in map.members)
      if (map.lastMember(m.key) == m && !_isTrue(m)) m.key,
  ];
  final List<_Entry> maximal = <_Entry>[
    for (final _Entry e in entries)
      if (!entries.any((_Entry o) => o != e && _covers(o, e))) e,
  ];
  final List<AuditIssue> issues = <AuditIssue>[];
  for (final _Entry narrow in entries) {
    final _Entry? broad = maximal
        .where((_Entry b) => b != narrow && _covers(b, narrow))
        .firstOrNull;
    if (broad == null) continue;
    final String key = narrow.member.key;
    if (!others.every((String o) => globsProvablyDisjoint(o, key))) continue;
    issues.add(_issue(doc, map, (setting: setting, narrow: narrow, by: broad)));
  }
  return issues;
}

/// Effective (last-copy) entries valued `true` whose glob is supported.
/// Globs with `:` (drive letters, absolute paths) are left out: whether a
/// relative pattern reaches an absolute path depends on the workspace.
List<_Entry> _trueEntries(JsonObject map) {
  final List<_Entry> out = <_Entry>[];
  for (int i = 0; i < map.members.length; i++) {
    final JsonMember m = map.members[i];
    if (map.lastMember(m.key) != m || !_isTrue(m) || m.key.contains(':')) {
      continue;
    }
    final List<String>? segments = globSegments(m.key);
    if (segments != null) out.add((index: i, member: m, segments: segments));
  }
  return out;
}

/// True when the member's value is the literal `true`.
bool _isTrue(JsonMember m) {
  final JsonNode v = m.value;
  return v is JsonLiteral && v.value == true;
}

/// True when [broad] provably covers [narrow].
bool _covers(_Entry broad, _Entry narrow) =>
    globCovers(broad.segments, narrow.segments);

/// Builds the issue (and removal fix) for a covered entry.
AuditIssue _issue(
  JsoncDocument doc,
  JsonObject map,
  ({String setting, _Entry narrow, _Entry by}) found,
) {
  final JsonMember member = found.narrow.member;
  // Removing one copy of a duplicated key would promote the other copy.
  final AuditEdit? edit = map.countOf(member.key) == 1
      ? memberRemovalEdit(doc.text, map, found.narrow.index)
      : null;
  return AuditIssue(
    checkId: kRedundantExcludeGlob,
    severity: AuditSeverity.info,
    start: member.keyStart,
    end: member.value.end,
    messageKey: 'configAudit.redundantExcludeGlob.covered',
    message:
        "'${member.key}' in ${found.setting} is already covered by "
        "'${found.by.member.key}'.",
    args: <String, String>{
      'glob': member.key,
      'coveredBy': found.by.member.key,
      'setting': found.setting,
    },
    fix: edit == null
        ? null
        : AuditFix(
            descriptionKey: 'configAudit.redundantExcludeGlob.fixRemove',
            description: "Remove '${member.key}' from ${found.setting}",
            edits: <AuditEdit>[edit],
          ),
  );
}
