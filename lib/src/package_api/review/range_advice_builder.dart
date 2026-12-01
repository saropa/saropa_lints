/// Sorting one diff's changes into the plan 3.6 tiers. The per-package cap
/// arrives as a budget because both ranges of a package share it.
library;

import '../contract/api_id.dart';
import '../contract/diff_file.dart';
import '../contract/review_file.dart';
import '../contract/usage_file.dart';
import '../contract/whats_new_file.dart';
import '../contract/wire_enums.dart';
import 'replacement_matcher.dart';
import 'usage_index.dart';
import 'version_order.dart';

/// Builds the advice of one version range. Single use.
class RangeAdviceBuilder {
  /// Creates a builder for [diff] of one package.
  RangeAdviceBuilder({
    required this.diff,
    required this.review,
    required this.usage,
  }) : _index = UsageIndex(usage);

  /// The range's diff.
  final DiffFile diff;

  /// Review state (reviewed version, dismissed and done ids).
  final PackageReviewState review;

  /// The package's usage, or null when unknown.
  final PackageUsage? usage;

  final UsageIndex _index;
  final ReplacementMatcher _replacements = ReplacementMatcher();

  // Keyed by item id so a repeated diff entry cannot appear twice.
  final Map<String, AdviceItem> _check = {};
  final Map<String, AdviceItem> _capped = {};
  final Map<String, AdviceItem> _alsoNew = {};
  final Map<String, AdviceItem> _fixes = {};

  /// Builds the range, showing at most [budget] open tier 2 and 3 items.
  /// Returns the advice (null when empty) and how much budget it used.
  ({RangeAdvice? advice, int used}) build(
    ReleaseRange range, {
    required int budget,
  }) {
    final additions = <(ApiChange, ChangeTarget)>[];
    // First pass: changes to what exists, which also feeds tier 3 matching.
    for (final change in diff.changes) {
      final target = ChangeTarget.of(change);
      if (target == null) continue;
      if (_isAddition(change)) {
        // Anything present at the reviewed version is not news (this also
        // covers a range that starts below it after a downgrade).
        if (!_predatesReview(change.since?.version)) {
          additions.add((change, target));
        }
      } else if (_affectsProject(change, target)) {
        _addCheck(change, target);
      }
    }
    _addBullets();
    _addAdditions(additions);
    return _assemble(range, budget);
  }

  /// Non-breaking new declarations and parameters. Breaking ones (a new
  /// required parameter) are changes the project has to check instead.
  bool _isAddition(ApiChange change) =>
      !change.breaking &&
      (change.kind == ApiChangeKind.added ||
          change.kind == ApiChangeKind.parameterAdded);

  bool _predatesReview(String? version) {
    if (version == null) return false;
    final order = compareVersions(version, review.reviewedVersion);
    return order != null && order <= 0;
  }

  /// Whether a removal, deprecation or change touches code the project has.
  bool _affectsProject(ApiChange change, ChangeTarget target) {
    final libraries = target.libraries;
    // A new required member matters to whoever uses the owning type.
    if (change.kind == ApiChangeKind.added) {
      final owner = target.owner;
      return owner != null && _index.typeReferences(libraries, owner) > 0;
    }
    final parameter = target.parameter;
    // Removing or deprecating a named parameter only touches calls that
    // pass it; other parameter changes (a new default, required) reach
    // every caller.
    if (parameter != null &&
        target.named &&
        (change.kind == ApiChangeKind.parameterRemoved ||
            change.kind == ApiChangeKind.deprecated)) {
      return _index.passes(libraries, target.name, parameter);
    }
    return _declarationReferences(target) > 0;
  }

  /// References to the changed declaration; a type counts its members,
  /// because `Foo.bar` breaks when `Foo` is removed.
  int _declarationReferences(ChangeTarget target) => target.owner == null
      ? _index.typeReferences(target.libraries, target.name)
      : _index.references(target.libraries, target.name);

  void _addCheck(ApiChange change, ChangeTarget target) {
    _replacements.addUsed(
      target,
      change.deprecation?.message,
      change.changelog,
    );
    _place(
      _check,
      change,
      target,
      AdviceTier.check,
      _declarationReferences(target),
    );
  }

  /// Auto-done (plan 3.6): the new API or named argument is already used.
  /// Never persisted, so it follows the code if the use is removed again.
  bool _inUse(ApiChange change, ChangeTarget target) {
    final parameter = target.parameter;
    if (change.kind == ApiChangeKind.parameterAdded) {
      // Positional use cannot be told apart from older calls.
      return parameter != null &&
          target.named &&
          _index.passes(target.libraries, target.name, parameter);
    }
    return change.kind == ApiChangeKind.added &&
        _index.references(target.libraries, target.name) > 0;
  }

  /// Changelog bullets no change claimed: behavior and breaking bullets of
  /// a used package are tier 1, fixes are collapsed, the rest are dropped.
  void _addBullets() {
    final known = usage;
    // Unknown or partial usage is treated as used: hiding a breaking note
    // is worse than showing one for an unused package.
    final used =
        known == null ||
        !known.complete ||
        known.references > 0 ||
        known.importingFiles > 0 ||
        known.apisUsed > 0;
    for (final bullet in diff.unmatchedChangelog) {
      if (_predatesReview(bullet.version)) continue;
      _replacements.addBullet(bullet.text);
      final category = bullet.category;
      final breaking = category == ChangelogCategory.breaking;
      if (used && (breaking || category == ChangelogCategory.behavior)) {
        final item = _bulletItem(bullet, AdviceTier.check, breaking);
        _check[item.itemId] = item;
      } else if (category == ChangelogCategory.fixed) {
        final item = _bulletItem(bullet, AdviceTier.other, false);
        _fixes[item.itemId] = item;
      }
    }
  }

  /// Places new APIs in tier 2, 3 or 4, or drops them: an unused addition to
  /// a type the project does not use is never listed.
  void _addAdditions(List<(ApiChange, ChangeTarget)> additions) {
    final newNames = {
      for (final (change, target) in additions)
        if (change.kind == ApiChangeKind.added) target.name,
    };
    for (final (change, _) in additions) {
      change.changelog.forEach(_replacements.addBullet);
    }
    for (final (change, target) in additions) {
      // Members of a brand-new type are represented by the type itself;
      // listing each would turn one new class into a flood.
      if (target.owner != null && newNames.contains(target.owner)) continue;
      final tied = _tieReferences(target);
      final isTopLevel = target.parameter == null && target.owner == null;
      if (!isTopLevel && tied > 0) {
        _place(_capped, change, target, AdviceTier.newOnUsed, tied);
      } else if (_replacements.isReplacement(target)) {
        _place(_capped, change, target, AdviceTier.replacement, tied);
      } else if (isTopLevel) {
        _place(_alsoNew, change, target, AdviceTier.alsoNew, tied);
      }
    }
  }

  /// References to the class (or function) a new member or parameter hangs
  /// on; zero means the project has no tie to it.
  int _tieReferences(ChangeTarget target) {
    final owner = target.owner;
    if (owner != null) return _index.typeReferences(target.libraries, owner);
    return target.parameter == null
        ? 0
        : _index.references(target.libraries, target.name);
  }

  /// Adds the item for [change] to the tier bucket [into].
  void _place(
    Map<String, AdviceItem> into,
    ApiChange change,
    ChangeTarget target,
    AdviceTier tier,
    int references,
  ) {
    final itemId = changeItemId(change.kind.wire, change.id);
    into[itemId] = AdviceItem(
      itemId: itemId,
      tier: tier,
      state: _stateOf(itemId, _inUse(change, target)),
      apiId: change.id,
      changeKind: change.kind,
      group: _groupOf(change, target),
      references: references,
      breaking: change.breaking,
      changelog: change.changelog,
      since: change.since ?? change.deprecatedSince,
    );
  }

  /// Owning class id, or the function id for a top-level function's new
  /// parameter, so related items group together.
  String? _groupOf(ApiChange change, ChangeTarget target) {
    final library = parseApiId(change.id)?.library;
    if (library == null) return null;
    final owner = target.owner;
    if (owner != null) return apiId(library, owner);
    return target.parameter == null ? null : apiId(library, target.name);
  }

  AdviceItem _bulletItem(
    ChangelogBullet bullet,
    AdviceTier tier,
    bool breaking,
  ) {
    final itemId = changelogItemId(diff.package, bullet.version, bullet.text);
    return AdviceItem(
      itemId: itemId,
      tier: tier,
      state: _stateOf(itemId, false),
      breaking: breaking,
      text: bullet.text,
    );
  }

  /// Stored state, upgraded to done by usage; a dismissal still wins.
  ItemState _stateOf(String itemId, bool inUse) {
    final stored = review.stateOf(itemId);
    return stored == ItemState.open && inUse ? ItemState.done : stored;
  }

  /// Orders the buckets and applies the budget to open tier 2 and 3 items.
  ({RangeAdvice? advice, int used}) _assemble(ReleaseRange range, int budget) {
    final capped = _capped.values.toList()..sort(_byRelevance);
    final open = capped.where((i) => i.state == ItemState.open).toList();
    final shown = open.take(budget).toList();
    final items = [
      ...(_check.values.toList()..sort(_byRelevance)),
      ...shown,
      // Dismissed and done items keep their state visible but never take a
      // slot from an open item.
      ...capped.where((i) => i.state != ItemState.open),
    ];
    final moreCount = open.length - shown.length;
    if (items.isEmpty && moreCount == 0 && _alsoNew.isEmpty && _fixes.isEmpty) {
      return (advice: null, used: 0);
    }
    final advice = RangeAdvice(
      range: range,
      from: diff.from,
      to: diff.to,
      items: items,
      moreCount: moreCount,
      alsoNew: _alsoNew.values.toList()..sort(_byRelevance),
      fixes: _fixes.values.toList(),
    );
    return (advice: advice, used: shown.length);
  }

  /// Tier, then most referenced, then group (keeps a class together), then
  /// id so output is deterministic.
  static int _byRelevance(AdviceItem a, AdviceItem b) {
    var order = a.tier.index.compareTo(b.tier.index);
    if (order == 0) order = b.references.compareTo(a.references);
    if (order == 0) order = (a.group ?? '').compareTo(b.group ?? '');
    return order != 0 ? order : a.itemId.compareTo(b.itemId);
  }
}
