/// Reader for one top-level `key: value` line of `analysis_options_custom.yaml`.
///
/// Kept apart from `config_loader.dart` so lightweight CLI code can read a
/// setting without importing the whole plugin configuration graph, while the
/// loader and the CLI still parse these keys identically.
library;

/// Reads the value of a column-0 `key:` in [content], excluding inline
/// comments (`# ...`).
///
/// Strips surrounding YAML quotes (`"` or `'`) and lower-cases the result to
/// mirror the TS `parseLaneFromCustomConfig` in `laneConfig.ts`. Returns null
/// if [content] is null or the key is absent, commented out, or has no value.
String? parseTopLevelScalar(String? content, String key) {
  if (content == null) return null;
  final match = RegExp(
    '^$key:\\s*([^\\s#]+)',
    multiLine: true,
  ).firstMatch(content);
  final raw = match?.group(1);
  if (raw == null) return null;
  // Strip surrounding YAML quotes (single or double) — `lane: "light"` and
  // `lane: light` must both parse as `light`.
  return raw.replaceAll(RegExp(r"""^['"]|['"]$"""), '').toLowerCase();
}
