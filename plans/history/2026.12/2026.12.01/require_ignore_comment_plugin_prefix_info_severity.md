# require_ignore_comment_plugin_prefix reported at warning severity

The rule `require_ignore_comment_plugin_prefix` reported both of its diagnostics (missing `saropa_lints/` prefix, and unknown prefixed rule name) at `DiagnosticSeverity.WARNING`. A missing prefix is a hygiene issue with a one-click quick fix, not a defect in the analyzed code, so warning severity was disproportionate.

## Finish Report (2026-12-01)

- `lib/src/rules/stylistic/formatting_rules.dart`: both `LintCode` definitions (default and `_buildUnknownPrefixedCode`) now use `DiagnosticSeverity.INFO`, each with a comment stating why.
- `lib/src/tiers.dart`: inline comment updated from WARNING to INFO. Tier membership (Essential) unchanged.
- `CHANGELOG.md`: entry under `### Changed` in 17.14.0 Unreleased.
- Tests: `test/rules/stylistic/formatting_rules_test.dart` and `test/support/fixture_message_harness_test.dart` contain no severity assertions; both pass (101 tests).
- `extension/media/rules_catalog.json` still lists `"impact": "warning"` for the rule; that file is generated at publish time and was not hand-edited. Whether the generator derives `impact` from the diagnostic severity or from the rule's `LintImpact` was not verified.
