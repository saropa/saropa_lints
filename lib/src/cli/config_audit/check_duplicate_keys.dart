/// Check `duplicate_json_keys`.
///
/// VS Code's JSONC parser keeps the last of two equal keys in an object, so
/// an earlier copy is dead text that looks authoritative. Every object in the
/// file is inspected (nested ones included, e.g. a launch configuration that
/// sets `program` twice). Each shadowed copy is reported against the copy
/// that wins; deleting the shadowed copy is always a safe fix because the
/// effective value does not change.
library;

import 'audit_check_ids.dart';
import 'audit_finding.dart';
import 'jsonc_document.dart';
import 'jsonc_nodes.dart';
import 'member_removal.dart';

/// Runs the check over every object in [doc].
List<AuditIssue> checkDuplicateJsonKeys(JsoncDocument doc) {
  final JsonNode? root = doc.root;
  if (root == null) return const <AuditIssue>[];
  final List<AuditIssue> issues = <AuditIssue>[];
  _forEachObject(root, (JsonObject object) {
    issues.addAll(_duplicatesIn(doc, object));
  });
  return issues;
}

/// Calls [visit] for [node] and every object nested inside it.
void _forEachObject(JsonNode node, void Function(JsonObject) visit) {
  if (node is JsonObject) {
    visit(node);
    for (final JsonMember m in node.members) {
      _forEachObject(m.value, visit);
    }
  } else if (node is JsonArray) {
    for (final JsonNode item in node.items) {
      _forEachObject(item, visit);
    }
  }
}

/// Issues for every shadowed member of [object].
List<AuditIssue> _duplicatesIn(JsoncDocument doc, JsonObject object) {
  // Index of the last (winning) member for each key.
  final Map<String, int> winner = <String, int>{
    for (int i = 0; i < object.members.length; i++) object.members[i].key: i,
  };
  final List<AuditIssue> issues = <AuditIssue>[];
  for (int i = 0; i < object.members.length; i++) {
    final int last = winner[object.members[i].key]!;
    // The winning copy itself is not a defect; only earlier copies are.
    if (last == i) continue;
    issues.add(_issue(doc, object, (shadowed: i, winner: last)));
  }
  return issues;
}

/// Builds the issue for the shadowed copy at `pair.shadowed`.
AuditIssue _issue(
  JsoncDocument doc,
  JsonObject object,
  ({int shadowed, int winner}) pair,
) {
  final JsonMember shadowed = object.members[pair.shadowed];
  final JsonMember winning = object.members[pair.winner];
  final bool differ = !jsonValuesEqual(shadowed.value, winning.value);
  final String winnerLine = '${doc.lines.at(winning.keyStart).line}';
  final AuditEdit? edit = memberRemovalEdit(doc.text, object, pair.shadowed);
  return AuditIssue(
    checkId: kDuplicateJsonKeys,
    // A copy with a different value hides an edit the user believes is live.
    severity: differ ? AuditSeverity.warning : AuditSeverity.info,
    start: shadowed.keyStart,
    end: shadowed.keyEnd,
    messageKey: differ
        ? 'configAudit.duplicateJsonKeys.shadowedDifferent'
        : 'configAudit.duplicateJsonKeys.shadowedSame',
    message: differ
        ? "Duplicate key '${shadowed.key}' is overridden by the copy on line "
              '$winnerLine, which has a different value.'
        : "Duplicate key '${shadowed.key}' repeats the copy on line "
              '$winnerLine with the same value.',
    args: <String, String>{
      'key': shadowed.key,
      'winnerLine': winnerLine,
      'valuesDiffer': '$differ',
    },
    fix: edit == null
        ? null
        : AuditFix(
            descriptionKey: 'configAudit.duplicateJsonKeys.fixRemove',
            description: "Remove the overridden copy of '${shadowed.key}'",
            edits: <AuditEdit>[edit],
          ),
  );
}
