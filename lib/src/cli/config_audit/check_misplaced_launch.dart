/// Check `misplaced_dart_launch_setting`.
///
/// Flags four properties inside `"type": "dart"` entries of the
/// `configurations` array of `.vscode/launch.json`. The Dart-Code 3.148.0
/// launch configuration schema does not declare them, so VS Code reports
/// "Property ... is not allowed" there. The messages claim exactly that and
/// nothing more: whether Dart-Code still reads the property at runtime is
/// deliberately not asserted, which is also why moving a value is never an
/// automatic fix (a per-configuration value and a workspace-wide setting are
/// not equivalent when configurations disagree).
///
/// Only `configurations` is inspected; `compounds` entries name
/// configurations and never carry debug-adapter properties.
library;

import 'audit_check_ids.dart';
import 'audit_finding.dart';
import 'jsonc_document.dart';
import 'jsonc_nodes.dart';
import 'member_removal.dart';

/// Dart-Code version whose launch schema the messages were checked against.
const String kDartCodeSchemaVersion = '3.148.0';

/// Undeclared property -> replacement `settings.json` key (null = remove).
const Map<String, String?> kMisplacedDartLaunchProperties = <String, String?>{
  'evaluateGettersInDebugViews': 'dart.evaluateGettersInDebugViews',
  'evaluateToStringInDebugViews': 'dart.evaluateToStringInDebugViews',
  'debugExternalPackageLibraries': 'dart.debugExternalPackageLibraries',
  'sendLogsToClient': null,
};

/// Runs the check on [launch], consulting [settings] for equal values.
List<AuditIssue> checkMisplacedDartLaunchSettings(
  JsoncDocument launch,
  JsoncDocument? settings,
) {
  final JsonNode? configs = launch.rootObject
      ?.lastMember('configurations')
      ?.value;
  if (configs is! JsonArray) return const <AuditIssue>[];
  final List<AuditIssue> issues = <AuditIssue>[];
  for (final JsonNode config in configs.items) {
    // Only Dart configurations: other debuggers have their own schemas.
    if (config is! JsonObject || !_isDartConfig(config)) continue;
    for (int i = 0; i < config.members.length; i++) {
      if (!kMisplacedDartLaunchProperties.containsKey(config.members[i].key)) {
        continue;
      }
      issues.add(_issueFor(launch, settings, (config: config, index: i)));
    }
  }
  return issues;
}

/// True when the configuration's effective `type` is the string `dart`.
bool _isDartConfig(JsonObject config) {
  final JsonNode? type = config.lastMember('type')?.value;
  return type is JsonString && type.value == 'dart';
}

/// One member of one configuration.
typedef _Slot = ({JsonObject config, int index});

/// Builds the issue (and, when safe, the removal fix) for one property.
AuditIssue _issueFor(
  JsoncDocument launch,
  JsoncDocument? settings,
  _Slot slot,
) {
  final JsonMember member = slot.config.members[slot.index];
  final String? setting = kMisplacedDartLaunchProperties[member.key];
  final JsonNode? name = slot.config.lastMember('name')?.value;
  final Map<String, String> args = <String, String>{
    'property': member.key,
    'configuration': name is JsonString ? name.value : '',
    'schemaVersion': kDartCodeSchemaVersion,
    if (setting != null) 'setting': setting,
  };
  final String declared =
      "'${member.key}' is not declared by the Dart-Code launch configuration "
      'schema (checked against Dart-Code $kDartCodeSchemaVersion)';
  return AuditIssue(
    checkId: kMisplacedDartLaunchSetting,
    severity: AuditSeverity.warning,
    start: member.keyStart,
    end: member.value.end,
    messageKey: setting == null
        ? 'configAudit.misplacedDartLaunchSetting.remove'
        : 'configAudit.misplacedDartLaunchSetting.move',
    message: setting == null
        ? '$declared; remove it from this configuration.'
        : "$declared; set '$setting' in .vscode/settings.json instead.",
    args: args,
    fix: _fixFor(launch, settings, slot),
  );
}

/// Removal fix: always for remove-only properties; for movable ones only
/// when `settings.json` already sets the replacement to the same value, so
/// deleting the launch copy loses nothing.
AuditFix? _fixFor(JsoncDocument launch, JsoncDocument? settings, _Slot slot) {
  final JsonMember member = slot.config.members[slot.index];
  final String? setting = kMisplacedDartLaunchProperties[member.key];
  if (setting != null) {
    final JsonNode? existing = settings?.rootObject?.lastMember(setting)?.value;
    if (existing == null || !jsonValuesEqual(existing, member.value)) {
      return null;
    }
  }
  final AuditEdit? edit = memberRemovalEdit(
    launch.text,
    slot.config,
    slot.index,
  );
  if (edit == null) return null;
  return AuditFix(
    descriptionKey: 'configAudit.misplacedDartLaunchSetting.fixRemove',
    description: "Remove '${member.key}' from this launch configuration",
    edits: <AuditEdit>[edit],
    // A movable property's removal is lossless only while settings.json
    // still holds the same value; declare that so a later apply re-checks
    // settings.json too (a remove-only property depends on nothing).
    dependsOn: <String>[
      if (setting != null && settings != null) settings.relativePath,
    ],
  );
}
