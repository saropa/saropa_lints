/// Check `arb_icu_and_encoding_health`: per-message findings.
///
/// File-level problems (invalid UTF-8, invalid JSON) come from
/// `arb_files.dart` and stop a file's analysis. For every message of a file
/// that parsed, this reports:
///
/// * U+FFFD replacement characters (text that was mis-decoded at some point;
///   one finding per message, at the first occurrence);
/// * plural/select defects (see `arb_choice_checks.dart`);
/// * placeholder names that differ from the template ARB's message.
///
/// Locale plural categories and untranslated counts are out of scope;
/// messages outside the `icu_parser.dart` subset are skipped, not guessed.
library;

import 'arb_choice_checks.dart';
import 'arb_files.dart';
import 'audit_check_ids.dart';
import 'audit_finding.dart';
import 'icu_parser.dart';
import 'jsonc_document.dart';
import 'jsonc_nodes.dart';
import 'source_text.dart';

/// Per-directory inputs: l10n options and the placeholder sets of the
/// directory's own template (null when missing or unreadable: no comparison).
typedef ArbRunContext = ({
  L10nOptions options,
  String templatePath,
  Map<String, TemplateMessage>? template,
});

/// What the template says about one message's placeholders: the names its
/// text [used], and the names its `@key.placeholders` metadata [declared].
///
/// Both matter: gen-l10n builds the method's parameters from the declared
/// metadata plus every placeholder in the text (flutter_tools
/// `gen_l10n_types.dart`), so a declared-only name is a usable parameter.
typedef TemplateMessage = ({Set<String> used, Set<String> declared});

/// Placeholder sets of each parsable message of the template [doc].
Map<String, TemplateMessage> templatePlaceholders(
  JsoncDocument doc,
  L10nOptions options,
) {
  final Map<String, TemplateMessage> out = <String, TemplateMessage>{};
  final JsonObject? root = doc.rootObject;
  for (final JsonMember m in _messages(doc)) {
    final Set<String> declared = _declared(root, m.key);
    final IcuMessage? icu = parseIcuMessage(
      (m.value as JsonString).value,
      useEscaping: options.useEscaping,
      // The template reads its own declared names under relax-syntax.
      relaxedPlaceholders: options.relaxSyntax ? declared : null,
    );
    if (icu == null) continue;
    out[m.key] = (used: icu.placeholders, declared: declared);
  }
  return out;
}

/// Parses [m] of [doc] as gen-l10n reads it under the `l10n.yaml` options.
/// Null when unsupported, or under relax-syntax when the template's declared
/// names for [m] are unknown: a `{` is then undecidable, so skip, not guess.
IcuMessage? _parse(JsonMember m, JsoncDocument doc, ArbRunContext run) {
  final L10nOptions options = run.options;
  Set<String>? relaxed;
  if (options.relaxSyntax) {
    // gen-l10n passes the TEMPLATE's declared names for every locale.
    relaxed = doc.relativePath == run.templatePath
        ? _declared(doc.rootObject, m.key)
        : run.template?[m.key]?.declared;
    if (relaxed == null) return null;
  }
  return parseIcuMessage(
    (m.value as JsonString).value,
    useEscaping: options.useEscaping,
    relaxedPlaceholders: relaxed,
  );
}

/// Names under `"@key": {"placeholders": {...}}` in [root], or empty.
Set<String> _declared(JsonObject? root, String key) {
  final JsonNode? meta = root?.lastMember('@$key')?.value;
  if (meta is! JsonObject) return const <String>{};
  final JsonNode? declared = meta.lastMember('placeholders')?.value;
  if (declared is! JsonObject) return const <String>{};
  return <String>{for (final JsonMember p in declared.members) p.key};
}

/// All per-message issues of one parsed ARB [doc].
List<AuditIssue> checkArbMessages(JsoncDocument doc, ArbRunContext run) {
  final bool isTemplate = doc.relativePath == run.templatePath;
  final List<AuditIssue> issues = <AuditIssue>[];
  for (final JsonMember m in _messages(doc)) {
    final ArbMessageRef ref = (
      key: m.key,
      value: m.value as JsonString,
      text: doc.text,
    );
    final AuditIssue? fffd = _replacementChar(ref);
    if (fffd != null) issues.add(fffd);
    final IcuMessage? icu = _parse(m, doc, run);
    if (icu == null) continue;
    for (final IcuChoice choice in icu.choices) {
      issues.addAll(checkIcuChoice(ref, choice));
    }
    final TemplateMessage? expected = run.template?[m.key];
    if (!isTemplate && expected != null) {
      issues.addAll(_placeholderIssues(m, icu.placeholders, expected));
    }
  }
  return issues;
}

/// Effective top-level string messages, skipping `@` metadata keys.
Iterable<JsonMember> _messages(JsoncDocument doc) sync* {
  final JsonObject? root = doc.rootObject;
  if (root == null) return;
  // gen-l10n reads duplicates last-wins; judge only the applied copy. One
  // map, because a per-member `lastMember` scan was quadratic (minutes).
  final Map<String, JsonMember> applied = <String, JsonMember>{
    for (final JsonMember m in root.members) m.key: m,
  };
  for (final JsonMember m in root.members) {
    if (m.key.startsWith('@') || m.value is! JsonString) continue;
    if (identical(applied[m.key], m)) yield m;
  }
}

/// U+FFFD, written by code point so the source file stays plain ASCII.
final String _replacementCharacter = String.fromCharCode(0xFFFD);

/// Issue at the first U+FFFD of the message, or null.
AuditIssue? _replacementChar(ArbMessageRef ref) {
  final int index = ref.value.value.indexOf(_replacementCharacter);
  if (index < 0) return null;
  final int start = sourceOffsetInString(ref.text, ref.value, index);
  final int end = sourceOffsetInString(ref.text, ref.value, index + 1);
  return AuditIssue(
    checkId: kArbIcuAndEncodingHealth,
    severity: AuditSeverity.warning,
    start: start,
    end: end,
    messageKey: 'configAudit.arbHealth.replacementCharacter',
    message:
        "Message '${ref.key}' contains U+FFFD (replacement character), a "
        'sign the text was mis-decoded.',
    args: <String, String>{'key': ref.key},
  );
}

/// Unknown and missing placeholders of a translation against the template.
///
/// Unknown: used here but neither used by the template text nor declared in
/// its metadata. Bug fix: declared-only names were reported as unknown,
/// although gen-l10n makes them method parameters the translation may use.
///
/// Missing: used by the template text but not here. Declared-only names are
/// not expected, because the template itself does not use them and gen-l10n
/// never requires a translation to use any parameter.
List<AuditIssue> _placeholderIssues(
  JsonMember m,
  Set<String> actual,
  TemplateMessage expected,
) {
  final Set<String> allowed = expected.used.union(expected.declared);
  final List<String> unknown = actual.difference(allowed).toList()..sort();
  final List<String> missing = expected.used.difference(actual).toList()
    ..sort();
  return <AuditIssue>[
    if (unknown.isNotEmpty) _placeholderIssue(m, unknown, unknown: true),
    if (missing.isNotEmpty) _placeholderIssue(m, missing, unknown: false),
  ];
}

/// One placeholder-mismatch issue on the message key.
AuditIssue _placeholderIssue(
  JsonMember m,
  List<String> names, {
  required bool unknown,
}) {
  final String list = names.join(', ');
  return AuditIssue(
    checkId: kArbIcuAndEncodingHealth,
    // An unknown name has no template definition to bind to; a missing
    // one may be a deliberate omission (e.g. a plural that spells it out).
    severity: unknown ? AuditSeverity.warning : AuditSeverity.info,
    start: m.keyStart,
    end: m.keyEnd,
    messageKey: unknown
        ? 'configAudit.arbHealth.placeholderUnknown'
        : 'configAudit.arbHealth.placeholderMissing',
    message: unknown
        ? "Message '${m.key}' uses placeholder(s) not in the template "
              'message: $list.'
        : "Message '${m.key}' does not use template placeholder(s): $list.",
    args: <String, String>{'key': m.key, 'placeholders': list},
  );
}
