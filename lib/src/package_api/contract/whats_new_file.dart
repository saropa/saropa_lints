/// Output of `package-api whats-new --json` (plan 3.6, 3.7): the tiered
/// advice list per package and range. Printed, not stored; the extension's
/// What's New view renders it as-is.
library;

import 'diff_file.dart';
import 'json_read.dart';
import 'schema.dart';
import 'wire_enums.dart';

/// One piece of advice.
class AdviceItem {
  /// Creates an advice item.
  const AdviceItem({
    required this.itemId,
    required this.tier,
    required this.state,
    this.apiId,
    this.changeKind,
    this.group,
    this.references = 0,
    this.breaking = false,
    this.text,
    this.changelog = const [],
    this.since,
  });

  /// Reads an advice item.
  factory AdviceItem.fromJson(Map<String, Object?> json) => AdviceItem(
    itemId: reqString(json, 'itemId'),
    tier: AdviceTier.parse(json['tier']),
    state: ItemState.parse(json['state']),
    apiId: optString(json, 'apiId'),
    changeKind: json['changeKind'] == null
        ? null
        : ApiChangeKind.parse(json['changeKind']),
    group: optString(json, 'group'),
    references: intOr(json, 'references', 0),
    breaking: boolOr(json, 'breaking', false),
    text: optString(json, 'text'),
    changelog: stringList(json, 'changelog'),
    since: optParse(json, 'since', SinceInfo.fromJson),
  );

  /// Stable id used by `dismiss` and `done` (see `changeItemId` and
  /// `changelogItemId` in `api_id.dart`).
  final String itemId;

  /// Tier the item was placed in.
  final AdviceTier tier;

  /// Open, dismissed or done.
  final ItemState state;

  /// API id, for items that come from a diff change.
  final String? apiId;

  /// Change kind, for items that come from a diff change.
  final ApiChangeKind? changeKind;

  /// Owning class id, so new members and parameters group by class.
  final String? group;

  /// References the project makes to [group] (or the API), the tier 2
  /// ordering key.
  final int references;

  /// Whether the underlying change is breaking.
  final bool breaking;

  /// Bullet text, for items that come only from the changelog.
  final String? text;

  /// Changelog bullets attached to the change.
  final List<String> changelog;

  /// First version of the API, when known.
  final SinceInfo? since;

  /// Serializes, omitting absent optional fields.
  Map<String, Object?> toJson() => {
    'itemId': itemId,
    'tier': tier.wire,
    'state': state.wire,
    if (apiId != null) 'apiId': apiId,
    if (changeKind != null) 'changeKind': changeKind!.wire,
    if (group != null) 'group': group,
    'references': references,
    'breaking': breaking,
    if (text != null) 'text': text,
    'changelog': changelog,
    if (since != null) 'since': since!.toJson(),
  };
}

/// Advice for one version range of one package.
class RangeAdvice {
  /// Creates range advice.
  const RangeAdvice({
    required this.range,
    required this.from,
    required this.to,
    this.items = const [],
    this.moreCount = 0,
    this.alsoNew = const [],
    this.fixes = const [],
  });

  /// Reads range advice.
  factory RangeAdvice.fromJson(Map<String, Object?> json) => RangeAdvice(
    range: ReleaseRange.parse(json['range']),
    from: reqString(json, 'from'),
    to: reqString(json, 'to'),
    items: objectList(json, 'items', AdviceItem.fromJson),
    moreCount: intOr(json, 'moreCount', 0),
    alsoNew: objectList(json, 'alsoNew', AdviceItem.fromJson),
    fixes: objectList(json, 'fixes', AdviceItem.fromJson),
  );

  /// Just installed or available.
  final ReleaseRange range;

  /// Lower version.
  final String from;

  /// Upper version.
  final String to;

  /// Tier 1 items (all, never capped) followed by the shown tier 2 and 3
  /// items (capped, decision 3: 5 per package).
  final List<AdviceItem> items;

  /// Exact count of tier 2 and 3 items beyond the cap ("N more").
  final int moreCount;

  /// Tier 4 items, shown as a count until expanded.
  final List<AdviceItem> alsoNew;

  /// Fix bullets, collapsed under a count.
  final List<AdviceItem> fixes;

  /// Serializes.
  Map<String, Object?> toJson() => {
    'range': range.wire,
    'from': from,
    'to': to,
    'items': [for (final i in items) i.toJson()],
    'moreCount': moreCount,
    'alsoNew': [for (final i in alsoNew) i.toJson()],
    'fixes': [for (final i in fixes) i.toJson()],
  };
}

/// Advice for one package.
class PackageAdvice {
  /// Creates package advice.
  const PackageAdvice({
    required this.package,
    required this.reviewedVersion,
    required this.installedVersion,
    this.latestVersion,
    this.usageComplete = false,
    this.ranges = const [],
  });

  /// Reads package advice.
  factory PackageAdvice.fromJson(Map<String, Object?> json) => PackageAdvice(
    package: reqString(json, 'package'),
    reviewedVersion: strOr(json, 'reviewedVersion', ''),
    installedVersion: strOr(json, 'installedVersion', ''),
    latestVersion: optString(json, 'latestVersion'),
    usageComplete: boolOr(json, 'usageComplete', false),
    ranges: objectList(json, 'ranges', RangeAdvice.fromJson),
  );

  /// Package name.
  final String package;

  /// Reviewed version from `review.json`.
  final String reviewedVersion;

  /// Installed version.
  final String installedVersion;

  /// Latest stable published version, when known.
  final String? latestVersion;

  /// Copied from usage `complete`; false means reference counts used for
  /// ordering may undercount.
  final bool usageComplete;

  /// Non-empty ranges only.
  final List<RangeAdvice> ranges;

  /// Serializes.
  Map<String, Object?> toJson() => {
    'package': package,
    'reviewedVersion': reviewedVersion,
    'installedVersion': installedVersion,
    'latestVersion': latestVersion,
    'usageComplete': usageComplete,
    'ranges': [for (final r in ranges) r.toJson()],
  };
}

/// The whole whats-new report.
class WhatsNewReport {
  /// Creates a report.
  const WhatsNewReport({
    required this.generator,
    required this.stale,
    this.generatedAt,
    this.staleReasons = const [],
    this.packages = const [],
  });

  /// Reads and validates a report.
  factory WhatsNewReport.fromJson(Object? decoded) {
    final json = asObject(decoded, 'whats-new report');
    checkSchemaHeader(json, PackageApiSchemas.whatsNew);
    return WhatsNewReport(
      generator: Generator.fromJson(optObject(json, 'generator')),
      generatedAt: optDate(json, 'generatedAt'),
      // Absent `stale` reads as stale: never present old data as fresh.
      stale: boolOr(json, 'stale', true),
      staleReasons: stringList(json, 'staleReasons'),
      packages: objectList(json, 'packages', PackageAdvice.fromJson),
    );
  }

  /// Producer.
  final Generator generator;

  /// When the report was produced.
  final DateTime? generatedAt;

  /// True when any input file was stale (plan 4.5: say so rather than
  /// silently return old results).
  final bool stale;

  /// One line per stale input, naming the fixing command.
  final List<String> staleReasons;

  /// Packages with advice, sorted by name.
  final List<PackageAdvice> packages;

  /// Serializes with the shared header first.
  Map<String, Object?> toJson() => {
    ...schemaHeader(PackageApiSchemas.whatsNew, generator),
    'generatedAt': generatedAt == null ? null : isoUtc(generatedAt!),
    'stale': stale,
    'staleReasons': staleReasons,
    'packages': [for (final p in packages) p.toJson()],
  };
}
