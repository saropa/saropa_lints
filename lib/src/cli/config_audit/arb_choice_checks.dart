/// Plural/select findings of `arb_icu_and_encoding_health`.
///
/// Two defects are reported per `{name, plural|select, ...}` construct:
///
/// * no `other` part: ICU MessageFormat requires `other` as the fallback
///   for both plural and select;
/// * two plural parts that land on the same category (`=0`/`zero`,
///   `=1`/`one`, `=2`/`two`, or a selector written twice): gen-l10n keeps the
///   later one and prints "The plural part specified below is overridden by
///   a later plural part." The earlier, dead part is the one reported.
library;

import 'audit_check_ids.dart';
import 'audit_finding.dart';
import 'icu_parser.dart';
import 'jsonc_nodes.dart';
import 'source_text.dart';

/// gen-l10n folds these exact-value selectors into plural categories.
const Map<String, String> _exactToCategory = <String, String>{
  '=0': 'zero',
  '=1': 'one',
  '=2': 'two',
};

/// Message key, string node and document text of the message under check.
typedef ArbMessageRef = ({String key, JsonString value, String text});

/// Issues for one plural/select [choice] of the message [ref].
List<AuditIssue> checkIcuChoice(ArbMessageRef ref, IcuChoice choice) {
  final List<AuditIssue> issues = <AuditIssue>[];
  if (!choice.parts.any((IcuPart p) => p.selector == 'other')) {
    issues.add(_missingOther(ref, choice));
  }
  if (choice.kind == 'plural') issues.addAll(_overriddenParts(ref, choice));
  return issues;
}

/// Source range of decoded `[from, from + length)` in the message string.
({int start, int end}) _range(ArbMessageRef ref, int from, int length) => (
  start: sourceOffsetInString(ref.text, ref.value, from),
  end: sourceOffsetInString(ref.text, ref.value, from + length),
);

/// Issue for a plural/select with no `other` part, on the argument name.
AuditIssue _missingOther(ArbMessageRef ref, IcuChoice choice) {
  final ({int start, int end}) at = _range(
    ref,
    choice.start,
    choice.name.length,
  );
  return AuditIssue(
    checkId: kArbIcuAndEncodingHealth,
    severity: AuditSeverity.error,
    start: at.start,
    end: at.end,
    messageKey: 'configAudit.arbHealth.missingOther',
    message:
        "Message '${ref.key}': the ${choice.kind} on '${choice.name}' has no "
        "'other' part; ICU requires 'other' as the fallback.",
    args: <String, String>{
      'key': ref.key,
      'kind': choice.kind,
      'argument': choice.name,
    },
  );
}

/// Issues for plural parts overridden by a later part of the same category.
List<AuditIssue> _overriddenParts(ArbMessageRef ref, IcuChoice choice) {
  final List<AuditIssue> issues = <AuditIssue>[];
  final List<IcuPart> parts = choice.parts;
  for (int i = 0; i < parts.length; i++) {
    final String category = _categoryOf(parts[i].selector);
    // The first later part with the same category is the one that wins.
    for (int j = i + 1; j < parts.length; j++) {
      if (_categoryOf(parts[j].selector) != category) continue;
      issues.add(_overridden(ref, (earlier: parts[i], later: parts[j])));
      break;
    }
  }
  return issues;
}

/// The plural category gen-l10n files [selector] under.
String _categoryOf(String selector) => _exactToCategory[selector] ?? selector;

/// Issue on the earlier of two parts that share a category.
AuditIssue _overridden(
  ArbMessageRef ref,
  ({IcuPart earlier, IcuPart later}) pair,
) {
  final ({int start, int end}) at = _range(
    ref,
    pair.earlier.start,
    pair.earlier.selector.length,
  );
  return AuditIssue(
    checkId: kArbIcuAndEncodingHealth,
    severity: AuditSeverity.warning,
    start: at.start,
    end: at.end,
    messageKey: 'configAudit.arbHealth.overriddenPluralPart',
    message:
        "Message '${ref.key}': plural part '${pair.earlier.selector}' is "
        "overridden by the later part '${pair.later.selector}' and never "
        'used.',
    args: <String, String>{
      'key': ref.key,
      'part': pair.earlier.selector,
      'laterPart': pair.later.selector,
    },
  );
}
