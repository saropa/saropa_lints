/// Rule ids that saropa_lints once registered and has since removed outright
/// (no successor rule).
///
/// Why this list exists: an ignore comment or config entry that still names a
/// removed rule is otherwise treated as an unknown id, and the typo suggester
/// (`closestRuleName`) then proposes the nearest live name. For a removed rule
/// that nearest name is an unrelated rule (e.g. `prefer_builder_pattern` ->
/// `prefer_wildcard_pattern`), so the "did you mean" hint would push users to
/// suppress a different rule. Consulting this list first lets the tooling say
/// "removed" instead.
///
/// Keep in step with the `"new": null` entries in
/// `lib/src/config/rule_renames.json` (the VS Code extension's migration
/// registry, which drops these ids from ignore comments). The integrity test
/// `test/integrity/rule_renames_test.dart` fails when the two disagree.
library;

/// YAML keys in [yaml] that name a removed rule, in order of first
/// appearance, each once.
///
/// Why: the plugin and `init` skip config keys that are not live rule names,
/// so `prefer_show_hide: true` under `diagnostics:` or in RULE OVERRIDES was
/// silently ignored and the user never learned the rule is gone. `init`
/// uses this to say so. Matches any `key:` line (map or `- key:` list form,
/// any value); comment lines start with `#` and never match.
List<String> removedRuleKeysIn(String yaml) {
  final RegExp key = RegExp(
    r'^[ \t]*-?[ \t]*([a-z][a-z0-9_]*)[ \t]*:',
    multiLine: true,
  );
  final Set<String> found = <String>{};
  for (final Match m in key.allMatches(yaml)) {
    final String? name = m.group(1);
    if (name != null && removedRuleNames.contains(name)) found.add(name);
  }
  return found.toList();
}

/// Removed in 17.15.1: placeholder rules registered with an empty
/// `runWithReporter`, so none of them ever reported anything.
const Set<String> removedRuleNames = <String>{
  'avoid_screenshot_in_ci',
  'avoid_semantics_in_animation',
  'prefer_announce_for_changes',
  'prefer_branch_io_or_firebase_links',
  'prefer_builder_pattern',
  'prefer_cancellation_token_pattern',
  'prefer_closest_context',
  'prefer_compile_time_config',
  'prefer_deactivate_for_cleanup',
  'prefer_deep_link_auth',
  'prefer_deferred_imports',
  'prefer_disk_cache_for_persistence',
  'prefer_external_keyboard',
  'prefer_flavor_configuration',
  'prefer_flex_for_complex_layout',
  'prefer_high_contrast_mode',
  'prefer_isar_for_complex_queries',
  'prefer_outlined_icons',
  'prefer_part_over_import',
  'prefer_show_hide',
  'prefer_stale_while_revalidate',
  'prefer_test_report',
  'prefer_weak_references',
  'prefer_whitelist_validation',
  'prefer_zone_error_handler',
  'require_api_version_handling',
  'require_auto_route_deep_link_config',
  'require_backup_exclusion',
  'require_cancellable_operations',
  'require_connectivity_resume_check',
  'require_dispose_verification_tests',
  'require_error_context_in_logs',
  'require_error_message_clarity',
  'require_error_recovery',
  'require_firebase_offline_persistence',
  'require_focus_order',
  'require_getit_dispose_registration',
  'require_heading_hierarchy',
  'require_image_memory_cache_limit',
  'require_interface_for_dependency',
  'require_json_date_format_consistency',
  'require_keychain_access',
  'require_link_distinction',
  'require_multi_factor',
  'require_performance_test',
  'require_permission_lifecycle_observer',
  'require_provider_update_should_notify',
  'require_reduced_motion_support',
  'require_rtl_support',
  'require_sqflite_index_for_queries',
  'require_stream_cancel_on_error',
  'require_subscription_composite',
  'require_switch_control',
  'require_webview_user_agent',
  'require_will_pop_scope',
  'use_specific_deprecation',
};
