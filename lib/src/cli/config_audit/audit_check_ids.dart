/// Identifiers of the config-audit checks.
///
/// These are audit checks run by `dart run saropa_lints:config_audit`, not
/// tiered lint rules: they read editor and localization files the Dart
/// analyzer never sees. Each id is the single spelling used on the command
/// line (`--disable`), in `analysis_options_custom.yaml`, and in the JSON
/// output's `checkId` field.
library;

/// `launch.json` Dart configurations carrying properties the Dart-Code
/// launch schema does not declare.
const String kMisplacedDartLaunchSetting = 'misplaced_dart_launch_setting';

/// A key repeated inside one object of `settings.json` / `launch.json`.
const String kDuplicateJsonKeys = 'duplicate_json_keys';

/// Legacy and current extension-setting namespaces both present.
const String kConflictingExtensionSettingNamespaces =
    'conflicting_extension_setting_namespaces';

/// An exclude glob provably covered by another glob in the same map.
const String kRedundantExcludeGlob = 'redundant_exclude_glob';

/// ARB encoding, JSON and ICU message problems.
const String kArbIcuAndEncodingHealth = 'arb_icu_and_encoding_health';

/// Every check id with a one-line description, in run order.
const Map<String, String> kConfigAuditChecks = <String, String>{
  kMisplacedDartLaunchSetting:
      'Dart launch configurations with properties the Dart-Code launch '
      'schema does not declare',
  kDuplicateJsonKeys:
      'Duplicate keys in .vscode/settings.json and .vscode/launch.json',
  kConflictingExtensionSettingNamespaces:
      'Legacy extension settings left next to their renamed replacements',
  kRedundantExcludeGlob:
      'files.exclude / files.watcherExclude / search.exclude entries already '
      'covered by a broader entry',
  kArbIcuAndEncodingHealth:
      'ARB encoding, JSON syntax, plural/select and placeholder problems',
};
