/// Exit codes for `dart run saropa_lints package-api` (plan 3.7).
///
/// 1 is reserved and never returned: these commands report facts, not
/// findings, so there is no "found problems" outcome to signal. Keeping 1
/// unused lets a future findings mode adopt the usual meaning without
/// breaking scripts that treat 1 as an error today.
library;

/// The command did its work (including "nothing to report").
const int packageApiExitOk = 0;

/// Reserved; never returned (see library doc).
const int packageApiExitReserved = 1;

/// Any error: bad arguments, unreadable input, unsupported schema major,
/// failed download, or an unexpected failure inside a command.
const int packageApiExitError = 2;

/// Another `package-api` run holds this project's lock. Same value
/// `saropa_scan` uses for its own busy case (EX_TEMPFAIL), so scripts can
/// treat both tools alike.
const int packageApiExitBusy = 75;
