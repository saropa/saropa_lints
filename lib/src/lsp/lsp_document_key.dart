/// Canonical cache key for an LSP document URI.
///
/// Pulled out of `bin/lsp_server.dart` so it can be unit-tested: the server
/// keys its per-file diagnostic cache by URI, and two producers write those
/// keys in different forms for the same Windows file:
///
/// - VS Code sends `file:///d%3A/src/a.dart` (lower-case drive letter,
///   percent-encoded colon).
/// - The workspace scan built `Uri.file(path).toString()`, which is
///   `file:///D:/src/a.dart` or `file:///d:/src/a.dart` depending on how the
///   path was spelled.
///
/// A raw-string lookup missed across those forms, so a file whose findings
/// came only from the workspace scan got no quick fixes until it was saved.
library;

/// Matches a Windows drive segment (`d:` after decoding) at the start of a
/// file URI path.
final RegExp _drivePath = RegExp(r'^/([A-Za-z]):(/|$)');

/// Returns one canonical spelling of [uri] for use as a map key.
///
/// For `file:` URIs: percent-decodes the path (so `%3A` becomes `:`) and
/// lower-cases the drive letter, then re-renders as `file:///d:/...`.
/// The result is still a valid file URI, which matters because the server
/// re-analyzes cached keys after a config change by converting them back to
/// paths. Non-file URIs (and unparsable strings) are returned unchanged:
/// they never reach the analyzer, so there is nothing to reconcile.
String lspDocumentKey(String uri) {
  final parsed = Uri.tryParse(uri);
  // Only file URIs come in two spellings; leave everything else alone.
  if (parsed == null || parsed.scheme != 'file') return uri;
  // Decoded path: `%3A` -> `:`, `%20` -> space, so both producers agree.
  final path = Uri.decodeFull(parsed.path);
  // Drive letters are case-insensitive on Windows; VS Code lower-cases them
  // and Dart preserves whatever the path had, so pick lower case.
  final normalized = path.replaceFirstMapped(
    _drivePath,
    (m) => '/${m[1]!.toLowerCase()}:${m[2]}',
  );
  return Uri(scheme: 'file', path: normalized).toString();
}
