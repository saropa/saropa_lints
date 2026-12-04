/// Init-time warning for configuration entries that name removed rules.
///
/// Why: such entries are skipped without a word by the plugin and by `init`,
/// so a user who enabled or tuned a removed rule believes it still runs.
library;

import 'package:saropa_lints/src/init/display.dart';
import 'package:saropa_lints/src/init/log_writer.dart';
import 'package:saropa_lints/src/removed_rule_names.dart';

/// Prints one warning listing the removed rules that [content] (the text of
/// [fileName]) still configures; prints nothing when there are none.
void warnRemovedRuleKeys(String fileName, String content) {
  final List<String> names = removedRuleKeysIn(content);
  if (names.isEmpty) return;
  log.terminal(
    '${InitColors.yellow}⚠ $fileName configures ${names.length} removed '
    'rule(s). Removed rules never run, so these entries have no effect and '
    'can be deleted:${InitColors.reset}',
  );
  for (final String name in names) {
    log.terminal('${InitColors.dim}  - $name${InitColors.reset}');
  }
}
