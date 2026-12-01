/// Component (d): turning diffs, usage and review state into tiered advice
/// (plan 3.6).
library;

import '../contract/diff_file.dart';
import '../contract/review_file.dart';
import '../contract/usage_file.dart';
import '../contract/whats_new_file.dart';
import '../contract/wire_enums.dart';
import 'range_advice_builder.dart';

/// Shared cap for tiers 2 and 3 per package (decision 3).
const int adviceCapPerPackage = 5;

/// Inputs for one package.
class PackageAdviceInput {
  /// Creates the input.
  const PackageAdviceInput({
    required this.package,
    required this.review,
    required this.installedVersion,
    this.latestVersion,
    this.justInstalled,
    this.available,
    this.usage,
  });

  /// Package name.
  final String package;

  /// Review state (reviewed version, dismissed and done ids).
  final PackageReviewState review;

  /// Installed version.
  final String installedVersion;

  /// Latest stable version, when known.
  final String? latestVersion;

  /// Diff reviewed -> installed; null when equal or not generated.
  final DiffFile? justInstalled;

  /// Diff installed -> latest; null when equal or not generated.
  final DiffFile? available;

  /// The package's usage; null when `usage.json` lacks it.
  final PackageUsage? usage;
}

/// Builds tiered advice.
class AdviceTierer {
  /// Creates a tierer.
  const AdviceTierer();

  /// Advice for one package.
  ///
  /// Contract: tier 1 (check) never capped; tiers 2 and 3 share
  /// [adviceCapPerPackage] with an exact `moreCount`; tier 4 listed in
  /// `alsoNew`; fixes in `fixes`; items keyed by `changeItemId` /
  /// `changelogItemId`; an item whose new API (or named argument) appears
  /// in [PackageAdviceInput.usage] is reported `done` without writing
  /// `review.json`; dismissed ids stay dismissed. Unused APIs that predate
  /// the reviewed version never appear.
  ///
  /// The cap counts open items only and is spent on the just-installed
  /// range first, since that is code the project can use today.
  PackageAdvice build(PackageAdviceInput input) {
    var budget = adviceCapPerPackage;
    final ranges = <RangeAdvice>[];
    final sources = [
      // Nothing is "just installed" once the installed version is reviewed.
      if (input.review.reviewedVersion != input.installedVersion)
        (ReleaseRange.justInstalled, input.justInstalled),
      (ReleaseRange.available, input.available),
    ];
    for (final (range, diff) in sources) {
      if (diff == null) continue;
      final result = RangeAdviceBuilder(
        diff: diff,
        review: input.review,
        usage: input.usage,
      ).build(range, budget: budget);
      budget -= result.used;
      final advice = result.advice;
      if (advice != null) ranges.add(advice);
    }
    return PackageAdvice(
      package: input.package,
      reviewedVersion: input.review.reviewedVersion,
      installedVersion: input.installedVersion,
      latestVersion: input.latestVersion,
      usageComplete: input.usage?.complete ?? false,
      ranges: ranges,
    );
  }
}
