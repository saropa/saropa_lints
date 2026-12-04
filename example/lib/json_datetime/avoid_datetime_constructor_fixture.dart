// ignore_for_file: unused_local_variable, unused_element
// ignore_for_file: undefined_function, undefined_identifier

/// Fixture for `avoid_datetime_constructor` lint rule.

void badVariableArgs(int year, int month, int day) {
  // expect_lint: avoid_datetime_constructor
  final bad1 = DateTime(year, month, day);

  // expect_lint: avoid_datetime_constructor
  final bad2 = DateTime.utc(year, month, day);

  // expect_lint: avoid_datetime_constructor
  final lastDay = DateTime(year, month + 1, 0);

  // expect_lint: avoid_datetime_constructor
  final mixed = DateTime(2026, month, 15);
}

void badOutOfRangeLiterals() {
  // expect_lint: avoid_datetime_constructor
  final bad3 = DateTime(2026, 13, 1);

  // expect_lint: avoid_datetime_constructor
  final bad4 = DateTime(2026, 0, 1);

  // expect_lint: avoid_datetime_constructor
  final bad5 = DateTime(2026, 1, 1, 25, 0, 0);

  // expect_lint: avoid_datetime_constructor
  final bad6 = DateTime(2026, 1, 32);

  // expect_lint: avoid_datetime_constructor
  final bad7 = DateTime(2026, -1, 1);

  // expect_lint: avoid_datetime_constructor
  final bad8 = DateTime(2026, 1, 1, 0, 60);
}

void badMixedSources(DateTime dt, int month) {
  // Mixed: year from DateTime, month from raw int — not fully sourced.
  // expect_lint: avoid_datetime_constructor
  final mixed1 = DateTime(dt.year, month, dt.day);

  // OK — day 15 exists in every month, so nothing can roll over.
  final constDay = DateTime(dt.year, dt.month, 15);

  // Month arithmetic with a carried-over day: Jan 31 + 1 month is Mar 3.
  // expect_lint: avoid_datetime_constructor
  final mixed3 = DateTime(dt.year, dt.month + 1, dt.day);
}

void goodComponentsFromDateTime(DateTime dt) {
  // OK — all date components sourced from a valid DateTime.
  final dateOnly1 = DateTime(dt.year, dt.month, dt.day);

  // OK — same pattern with UTC constructor.
  final dateOnly2 = DateTime.utc(dt.year, dt.month, dt.day);

  // OK — strip-time with explicit zero time components.
  final dateOnly3 = DateTime(dt.year, dt.month, dt.day, 0, 0, 0);

  // OK — day arithmetic uses Dart's documented rollover behavior.
  final prevDay = DateTime.utc(dt.year, dt.month, dt.day - 1);

  // OK — day addition for rollover arithmetic.
  final nextDay = DateTime(dt.year, dt.month, dt.day + 7);

  // OK — components from DateTime with non-zero time args.
  final withTime = DateTime(dt.year, dt.month, dt.day, 12, 30);
}

void goodComponentsFromDateTimeNullable(DateTime? dt) {
  // OK — nullable DateTime with consistent bang on all three accesses.
  // The receiver source "dt!" matches across all three args.
  final dateOnly = DateTime(dt!.year, dt!.month, dt!.day);
}

void goodExamples(String dateString) {
  // OK — all literals, all in range
  final literal1 = DateTime(2026, 6, 15);

  // OK — all literals, all in range (utc)
  final literal2 = DateTime.utc(2026, 1, 1, 10, 30, 0);

  // OK — year-only (month/day default to 1)
  final yearOnly = DateTime(2026);

  // OK — day 0 idiom for "last day of previous month" (all literals)
  final lastDayFeb = DateTime(2026, 3, 0);

  // OK — tryParse returns null on invalid input
  final safe1 = DateTime.tryParse(dateString);

  // OK — parse throws on invalid input (detectable)
  final safe2 = DateTime.parse(dateString);

  // OK — DateTime.now() is a static method, not a constructor
  final now = DateTime.now();

  // OK — DateTime.fromMillisecondsSinceEpoch is a named constructor
  final epoch = DateTime.fromMillisecondsSinceEpoch(1000000);

  // OK — DateTime.fromMicrosecondsSinceEpoch
  final micro = DateTime.fromMicrosecondsSinceEpoch(1000000);
}

const int _twentyEight = 28;

// OK — omitted day, int day offset, month arithmetic onto day 1, year only,
// in-range consts, and the days-in-month idiom.
void goodCalendarArithmetic(DateTime d, int y, int m, int n) {
  final firstOfMonth = DateTime(d.year, d.month);
  final stepped = DateTime(d.year, d.month, d.day + n);
  final nextMonthStart = DateTime(d.year, d.month + 1);
  final yearOnly = DateTime(y);
  final jan4 = DateTime(y, 1, 4);
  final lastOfYear = DateTime(d.year, DateTime.december, 31);
  final daysInMonth = DateTime(y, m + 1, 0).day;
}

void badOverflowUsedAsDate(DateTime d, int y, int m) {
  // expect_lint: avoid_datetime_constructor
  final lastDay = DateTime(y, m + 1, 0);

  // A leap day carried into another year rolls over to Mar 1.
  // expect_lint: avoid_datetime_constructor
  final otherYear = DateTime(y, d.month, d.day);

  // Feb 29 does not exist in most years.
  // expect_lint: avoid_datetime_constructor
  final leapDay = DateTime(y, 2, 29);
}

// OK — month range-checked by an exiting guard before the call.
DateTime? goodRangeGuarded(int year, int month) {
  if (month < 1 || month > 12) return null;
  final first = DateTime(year, month);
  final next = DateTime(year, month + 1);
  return DateTime(year, month, _twentyEight);
}

DateTime? badUnguarded(int year, int month) {
  // expect_lint: avoid_datetime_constructor
  return DateTime(year, month);
}

DateTime badGuardDoesNotExit(int year, int month) {
  if (month < 1 || month > 12) print('out of range');
  // expect_lint: avoid_datetime_constructor
  return DateTime(year, month);
}

// OK — implicit-this getters are the components of a valid DateTime.
extension _Bounds on DateTime {
  DateTime get dayStart => DateTime(year, month, day);
  DateTime get monthStart => DateTime(year, month);
}

// OK — result stored in a local, then components round-trip checked.
DateTime? roundTripValidated(int? year, int? month, int? day) {
  if (year == null || month == null || day == null) return null;
  final DateTime date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) return null;
  return date;
}

// OK — trailing ignore with a reason, far along the line in an expression
// body. The suppression walk used to give up 10 tokens after the node, before
// reaching the comment. Reduced from a downstream report.
class _HolidayRange {
  _HolidayRange(this.year, this.month, this.day, this.length, this.isRange);
  final int year;
  final int month;
  final int day;
  final int? length;
  final bool isRange;

  DateTime? endDate() =>
      isRange ? DateTime(year, month, day).add(Duration(days: (length ?? 1) - 1)) : null; // ignore: saropa_lints/avoid_datetime_constructor -- curated dataset
}
