/// Tests for tiering, the shared cap, auto-done and dismissal (plan 3.6).
library;

import 'package:saropa_lints/src/package_api/contract/contract.dart';
import 'package:saropa_lints/src/package_api/review/advice_tiers.dart';
import 'package:test/test.dart';

const _lib = 'package:ui/ui.dart';
const _generator = Generator(name: 'saropa_lints', version: '0');

/// A change on the test library.
ApiChange _change(
  String name,
  ApiChangeKind kind, {
  bool breaking = false,
  Deprecation? deprecation,
  SinceInfo? since,
}) => ApiChange(
  id: '$_lib#$name',
  kind: kind,
  libraries: const [_lib],
  breaking: breaking,
  deprecation: deprecation,
  since: since,
);

DiffFile _diff(
  List<ApiChange> changes, {
  String from = '1.0.0',
  String to = '2.0.0',
  List<ChangelogBullet> bullets = const [],
}) => DiffFile(
  generator: _generator,
  package: 'ui',
  from: from,
  to: to,
  changes: changes,
  walked: true,
  unmatchedChangelog: bullets,
);

/// Usage where each entry is `qualified name -> references`.
PackageUsage _usage(
  Map<String, int> apis, {
  Map<String, Map<String, int>> named = const {},
}) => PackageUsage(
  name: 'ui',
  version: '2.0.0',
  dependency: DependencyKind.direct,
  complete: true,
  references: apis.values.fold(0, (a, b) => a + b),
  apis: [
    for (final e in apis.entries)
      ApiUsage(
        id: '$_lib#${e.key}',
        kind: DeclarationKind.other,
        references: {'app': e.value},
        namedArguments: named[e.key] ?? const {},
      ),
  ],
);

PackageAdvice _build({
  DiffFile? justInstalled,
  DiffFile? available,
  PackageUsage? usage,
  String reviewed = '1.0.0',
  List<String> dismissed = const [],
}) => const AdviceTierer().build(
  PackageAdviceInput(
    package: 'ui',
    review: PackageReviewState(
      reviewedVersion: reviewed,
      baselineSource: BaselineSource.user,
      dismissed: dismissed,
    ),
    installedVersion: '2.0.0',
    justInstalled: justInstalled,
    available: available,
    usage: usage,
  ),
);

void main() {
  test('unused APIs are not listed; only new top-level ones are tier 4', () {
    final range = _build(
      usage: _usage({'Used': 1}),
      justInstalled: _diff([
        _change('Other.gone', ApiChangeKind.removed, breaking: true),
        _change('Other.added', ApiChangeKind.added),
        _change('Fresh', ApiChangeKind.added),
        _change('Fresh.member', ApiChangeKind.added),
      ]),
    ).ranges.single;
    expect(range.items, isEmpty);
    expect(range.alsoNew.map((i) => i.apiId), ['$_lib#Fresh']);
  });

  test('tier 1 is never capped; tiers 2 and 3 share the cap of 5', () {
    final used = {for (var i = 0; i < 8; i++) 'Used.old$i': 1};
    final advice = _build(
      usage: _usage(used),
      justInstalled: _diff([
        for (final name in used.keys)
          _change(name, ApiChangeKind.removed, breaking: true),
        for (var i = 0; i < 4; i++) _change('Used.a$i', ApiChangeKind.added),
      ]),
      available: _diff(
        [for (var i = 0; i < 4; i++) _change('Used.b$i', ApiChangeKind.added)],
        from: '2.0.0',
        to: '3.0.0',
      ),
    );
    final first = advice.ranges.first;
    final second = advice.ranges.last;
    expect(first.items.where((i) => i.tier == AdviceTier.check), hasLength(8));
    expect(
      first.items.where((i) => i.tier == AdviceTier.newOnUsed),
      hasLength(4),
    );
    expect(first.moreCount, 0);
    // One slot of the package's five is left for the second range.
    expect(second.items, hasLength(1));
    expect(second.moreCount, 3);
  });

  test('tier 2 is ordered by class references', () {
    final range = _build(
      usage: _usage({'Rare': 1, 'Busy.call': 9}),
      justInstalled: _diff([
        _change('Rare.x', ApiChangeKind.added),
        _change('Busy.y', ApiChangeKind.added),
      ]),
    ).ranges.single;
    expect(range.items.map((i) => i.group), ['$_lib#Busy', '$_lib#Rare']);
    expect(range.items.first.references, 9);
  });

  test('a deprecation message names the tier 3 replacement', () {
    final range = _build(
      usage: _usage({'OldThing': 2}),
      justInstalled: _diff([
        _change(
          'OldThing',
          ApiChangeKind.deprecated,
          deprecation: const Deprecation(message: 'Use NewThing instead.'),
        ),
        _change('NewThing', ApiChangeKind.added),
      ]),
    ).ranges.single;
    expect(range.items.map((i) => i.tier), [
      AdviceTier.check,
      AdviceTier.replacement,
    ]);
    expect(range.alsoNew, isEmpty);
  });

  test('a used named argument is done; dismissed stays dismissed', () {
    final added = _change(
      'Tooltip.new(showOnFocus:)',
      ApiChangeKind.parameterAdded,
    );
    final other = _change('Tooltip.new(delay:)', ApiChangeKind.parameterAdded);
    final range = _build(
      usage: _usage(
        {'Tooltip.new': 3},
        named: {
          'Tooltip.new': {'showOnFocus': 1},
        },
      ),
      justInstalled: _diff([added, other]),
      dismissed: [changeItemId('parameterAdded', other.id)],
    ).ranges.single;
    final states = {for (final i in range.items) i.apiId: i.state};
    expect(states[added.id], ItemState.done);
    expect(states[other.id], ItemState.dismissed);
    expect(range.moreCount, 0);
  });

  test('removing a named parameter matters only to calls that pass it', () {
    final advice = _build(
      usage: _usage({'Tooltip.new': 3}),
      justInstalled: _diff([
        _change(
          'Tooltip.new(old:)',
          ApiChangeKind.parameterRemoved,
          breaking: true,
        ),
      ]),
    );
    expect(advice.ranges, isEmpty);
  });

  test('behavior bullets are checked; fixes are collapsed', () {
    final range = _build(
      usage: _usage({'Used': 1}),
      justInstalled: _diff(
        const [],
        bullets: const [
          ChangelogBullet(
            version: '2.0.0',
            category: ChangelogCategory.behavior,
            text: 'Uses a new default.',
          ),
          ChangelogBullet(
            version: '2.0.0',
            category: ChangelogCategory.fixed,
            text: 'Fixed a crash.',
          ),
        ],
      ),
    ).ranges.single;
    expect(range.items.single.tier, AdviceTier.check);
    expect(range.fixes.single.text, 'Fixed a crash.');
  });

  test('APIs that predate the reviewed version never appear', () {
    final advice = _build(
      reviewed: '2.0.0',
      usage: _usage({'Used': 1}),
      available: _diff(
        [
          _change(
            'Used.old',
            ApiChangeKind.added,
            since: const SinceInfo(version: '1.5.0', exact: true),
          ),
        ],
        from: '1.0.0',
        to: '3.0.0',
      ),
    );
    expect(advice.ranges, isEmpty);
  });
}
