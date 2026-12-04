/// Check `conflicting_extension_setting_namespaces`.
///
/// When an extension renames its settings namespace it copies each legacy
/// value to the new key and leaves the legacy key behind. After that, the
/// legacy key is noise at best and, when its value differs, a trap: someone
/// edits the copy the extension no longer reads. Only top-level keys of
/// `settings.json` whose current counterpart is also present are reported;
/// a legacy key alone is left to the extension's own migration.
library;

import 'audit_check_ids.dart';
import 'audit_finding.dart';
import 'jsonc_document.dart';
import 'jsonc_nodes.dart';
import 'member_removal.dart';

/// Legacy namespace prefix -> current prefix (both include the dot).
const Map<String, String> kLegacySettingNamespaces = <String, String>{
  'saropaLogCapture.': 'saropaCapture.',
};

/// Runs the check on the top level of [settings].
List<AuditIssue> checkConflictingNamespaces(JsoncDocument settings) {
  final JsonObject? root = settings.rootObject;
  if (root == null) return const <AuditIssue>[];
  final List<AuditIssue> issues = <AuditIssue>[];
  for (int i = 0; i < root.members.length; i++) {
    final JsonMember legacy = root.members[i];
    final String? current = _currentKeyFor(legacy.key);
    // Earlier duplicates of the legacy key are duplicate_json_keys' job;
    // judge only the copy VS Code applies.
    if (current == null || root.lastMember(legacy.key) != legacy) continue;
    final JsonMember? replacement = root.lastMember(current);
    if (replacement == null) continue;
    issues.add(_issue(settings, root, (index: i, replacement: replacement)));
  }
  return issues;
}

/// The current-namespace key for [key], or null when [key] is not legacy.
String? _currentKeyFor(String key) {
  for (final MapEntry<String, String> e in kLegacySettingNamespaces.entries) {
    if (key.startsWith(e.key) && key.length > e.key.length) {
      return e.value + key.substring(e.key.length);
    }
  }
  return null;
}

/// Builds the issue for the legacy member at `pair.index`.
AuditIssue _issue(
  JsoncDocument settings,
  JsonObject root,
  ({int index, JsonMember replacement}) pair,
) {
  final JsonMember legacy = root.members[pair.index];
  final bool differ = !jsonValuesEqual(legacy.value, pair.replacement.value);
  final String current = pair.replacement.key;
  return AuditIssue(
    checkId: kConflictingExtensionSettingNamespaces,
    severity: differ ? AuditSeverity.warning : AuditSeverity.info,
    start: legacy.keyStart,
    end: legacy.keyEnd,
    messageKey: differ
        ? 'configAudit.conflictingNamespaces.different'
        : 'configAudit.conflictingNamespaces.same',
    message: differ
        ? "Legacy setting '${legacy.key}' is left next to '$current' with a "
              'different value; edit the current key and remove the legacy one.'
        : "Legacy setting '${legacy.key}' duplicates '$current' with the "
              'same value and can be removed.',
    args: <String, String>{
      'legacyKey': legacy.key,
      'currentKey': current,
      'valuesDiffer': '$differ',
    },
    // Removing is only blind-safe when nothing is lost: equal values, and no
    // earlier duplicate that would become the applied copy once this goes.
    fix: differ || root.countOf(legacy.key) > 1
        ? null
        : _removalFix(settings, root, pair.index),
  );
}

/// Removal fix for the legacy member, when it can be deleted cleanly.
AuditFix? _removalFix(JsoncDocument settings, JsonObject root, int index) {
  final AuditEdit? edit = memberRemovalEdit(settings.text, root, index);
  if (edit == null) return null;
  return AuditFix(
    descriptionKey: 'configAudit.conflictingNamespaces.fixRemove',
    description: "Remove legacy setting '${root.members[index].key}'",
    edits: <AuditEdit>[edit],
  );
}
