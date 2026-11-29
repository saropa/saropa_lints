/// The "please rate" notice the user-facing CLI commands print after a run.
///
/// Single source of truth on the Dart side for the review URLs, the opt-out
/// names and the rules for when the line may appear. It only ever writes to
/// stderr, so stdout (JSON, SARIF, reports) is never altered.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../config/top_level_scalar.dart';

/// Store listing page (not the review tab). Must equal
/// `MARKETPLACE_LISTING_URL` in `extension/src/ratePrompt.ts`.
const String kMarketplaceListingUrl =
    'https://marketplace.visualstudio.com/items?itemName=saropa.saropa-lints';

/// VS Code Marketplace review page. Must equal `MARKETPLACE_REVIEW_URL` in
/// `extension/src/ratePrompt.ts` (a test fails if they drift).
const String kMarketplaceReviewUrl =
    'https://marketplace.visualstudio.com/items?itemName=saropa.saropa-lints&ssr=false#review-details';

/// Open VSX review page. Must equal `OPEN_VSX_REVIEW_URL` in
/// `extension/src/ratePrompt.ts`.
const String kOpenVsxReviewUrl =
    'https://open-vsx.org/extension/saropa/saropa-lints/reviews';

/// Command-line opt-out. Commands that reject unknown flags must accept it.
const String kNoRatePromptFlag = '--no-rate-prompt';

/// Project opt-out key in `analysis_options_custom.yaml` (`false` hides it).
const String kRatePromptConfigKey = 'rate_prompt';

/// Where to report what would make the package more helpful. Must equal
/// `issue_tracker` in `pubspec.yaml` and `ISSUES_URL` in
/// `extension/src/ratePrompt.ts`.
const String kIssuesUrl = 'https://github.com/saropa/saropa_lints/issues';

/// The exact notice printed: why it matters, where to go, how to stop it.
/// Capped at four lines so it never buries the results above it.
const String kRatePromptNotice =
    'Finding Saropa Lints helpful? A quick rating or review helps other '
    'developers find it, and it really motivates the people building it. '
    'Every one counts!\n'
    'Store page: $kMarketplaceListingUrl | Review: $kMarketplaceReviewUrl or '
    '$kOpenVsxReviewUrl\n'
    'If it could be more helpful, please raise an issue report: $kIssuesUrl\n'
    'Turn off: $kNoRatePromptFlag, or $kRatePromptConfigKey: false in '
    'analysis_options_custom.yaml';

/// Prints [kRatePromptNotice] to stderr unless something rules it out.
///
/// Call only after a run that produced results (finding lint issues counts; a
/// crash or bad configuration does not). [args] are the command's raw
/// arguments, [projectDir] the analyzed folder, and [quiet] the command's own
/// `--quiet`, which promises no status output on stderr.
void maybeShowRatePrompt({
  required List<String> args,
  required String projectDir,
  bool quiet = false,
}) {
  if (quiet || args.contains(kNoRatePromptFlag)) return;
  // Only a person at a terminal gets the line. The VS Code extension and CI
  // pipe stderr, and already-released extension versions show or parse it: an
  // exit-1 "findings" run with any stderr text becomes an error message, and
  // report views mix it into their output. They cannot be told to pass the
  // opt-out flag, so the pipe itself has to suppress the line.
  if (!stderr.hasTerminal) return;
  if (_disabledByProject(projectDir)) return;
  stderr.writeln(kRatePromptNotice);
}

/// True when the project's custom options set `rate_prompt: false`.
///
/// Walks up from [projectDir] to the package root so that scanning a
/// subfolder (`scan lib`) still honors the project's setting.
bool _disabledByProject(String projectDir) {
  var dir = p.normalize(p.absolute(projectDir));
  while (true) {
    final custom = File(p.join(dir, 'analysis_options_custom.yaml'));
    if (custom.existsSync()) return _turnsPromptOff(custom);
    // A pubspec marks the package root: do not adopt a parent project's file.
    if (File(p.join(dir, 'pubspec.yaml')).existsSync()) return false;
    final parent = p.dirname(dir);
    if (parent == dir) return false;
    dir = parent;
  }
}

/// Reads the opt-out from [custom]. An unreadable file hides the line: an
/// optional courtesy must never turn a finished run into a failure.
bool _turnsPromptOff(File custom) {
  try {
    final content = custom.readAsStringSync();
    return parseTopLevelScalar(content, kRatePromptConfigKey) == 'false';
  } on FileSystemException {
    return true;
  }
}
