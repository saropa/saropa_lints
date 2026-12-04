/// Project-level switches for the config audit, read from
/// `analysis_options_custom.yaml`:
///
/// ```yaml
/// config_audit:
///   disabled_checks:
///     - redundant_exclude_glob
///     - arb_icu_and_encoding_health
/// ```
///
/// Parsed line-based like the file's other sections (`banned_usage:`,
/// `avoid_ignoring_return_values:`), bounded by `yamlSectionBlock` so a
/// sibling section's list items are never adopted.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../../config/yaml_section_block.dart';
import '../path_guard.dart';

/// Absolute, normalized project folder for the CLI's `--path` value.
///
/// Bug fix: the raw argument went straight into [sanitizePath], so the
/// documented `--path ../my_app` threw an uncaught `ArgumentError`. As
/// `path_guard.dart` itself advises for callers that legitimately point at a
/// sibling project, the path is made absolute first, which resolves every
/// `..` segment; anything the guard still rejects throws `ArgumentError` for
/// the CLI to report as a usage error (exit 2).
String resolveAuditPath(String raw) =>
    sanitizePath(p.normalize(p.absolute(raw)), label: 'project path');

/// Top-level section name in `analysis_options_custom.yaml`.
const String kConfigAuditSection = 'config_audit';

/// Sub-key listing check ids to skip.
const String kDisabledChecksKey = 'disabled_checks';

/// Check ids disabled by the project's custom options at [projectPath].
/// Unknown ids are returned too; the caller decides how to warn.
Set<String> loadDisabledChecks(String projectPath) {
  final File file = File(p.join(projectPath, 'analysis_options_custom.yaml'));
  if (!file.existsSync()) return <String>{};
  try {
    return parseDisabledChecks(file.readAsStringSync());
  } on FileSystemException {
    // An unreadable options file must not abort the audit.
    return <String>{};
  }
}

/// Parses the `config_audit.disabled_checks` list out of [content].
Set<String> parseDisabledChecks(String content) {
  // Windows-authored files: normalize so `$` anchors see bare LF endings.
  final String text = content.replaceAll('\r\n', '\n');
  final Match? header = RegExp(
    '^$kConfigAuditSection:[ \\t]*(?:#.*)?\$',
    multiLine: true,
  ).firstMatch(text);
  if (header == null) return <String>{};
  final String block = yamlSectionBlock(text.substring(header.end));
  final Match? list = RegExp(
    '^\\s+$kDisabledChecksKey:[ \\t]*(.*)\$',
    multiLine: true,
  ).firstMatch(block);
  if (list == null) return <String>{};
  final String inline = list.group(1)!.trim();
  // Flow style: `disabled_checks: [a, b]`.
  if (inline.startsWith('[')) return _flowItems(inline);
  return _blockItems(block.substring(list.end));
}

/// Items of a flow list such as `[a, "b"]  # comment`.
Set<String> _flowItems(String inline) {
  final int close = inline.indexOf(']');
  final String body = inline.substring(1, close < 0 ? inline.length : close);
  return body
      .split(',')
      .map(_unquote)
      .where((String s) => s.isNotEmpty)
      .toSet();
}

/// Items of a block list (`- name` lines) until the first other line.
Set<String> _blockItems(String rest) {
  final Set<String> out = <String>{};
  for (final String line in rest.split('\n')) {
    final String t = line.trim();
    // Blank and comment lines may sit between list items.
    if (t.isEmpty || t.startsWith('#')) continue;
    if (!t.startsWith('- ')) break;
    final String item = _unquote(t.substring(2));
    if (item.isNotEmpty) out.add(item);
  }
  return out;
}

/// Strips a trailing `# comment` and surrounding quotes and whitespace.
String _unquote(String raw) {
  final int hash = raw.indexOf('#');
  final String s = (hash < 0 ? raw : raw.substring(0, hash)).trim();
  return s.replaceAll(RegExp(r'''^['"]|['"]$'''), '');
}
