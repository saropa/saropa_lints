# BUG: `avoid_unsafe_collection_methods` — several proofs of non-emptiness are not recognized

**Status: Closed: partly fixed, remainder declined**

Created: 2026-12-04
Rule: `avoid_unsafe_collection_methods`
File: `lib/src/rules/data/collection_rules.dart` (line ~436)
Severity: False positive
Rule version: avoid_unsafe_collection_methods v10

---

## Summary

Six accesses are on lists that cannot be empty.

---

## Attribution Evidence

```bash
grep -rn "'avoid_unsafe_collection_methods'" lib/src/rules/
# lib/src/rules/data/collection_rules.dart:436
```

---

## Reproducer

```dart
void a(List<int> l) { l.add(1); print(l.last); } // OK
int? b(List<int>? s) => s == null || s.isEmpty ? null : s.first; // OK
```

Reduced from source reading. Not run.

**Frequency:** Always, for these patterns.

---

## Expected vs Actual

| | Behavior |
|---|---|
| **Expected** | No diagnostic |
| **Actual** | Diagnostic reported |

---

## Root Cause

A preceding add (also inside a helper), the compound null-or-empty ternary, fixed literal sources, one-in one-out results and caller length checks are missed.

---

## Suggested Fix

Recognize the compound ternary and a preceding unconditional add.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/group_hub/group_hub_chat_links_dialog.dart:267
- lib/components/primitive/view_switch/view_switch.dart:44
- lib/components/youtube/youtube_video_list_widget.dart:193
- lib/database/drift_middleware/static_data/emergency/trade_body_drift_io.dart:37
- lib/database/drift_middleware/user_data/group_hub_facts_io.dart:101
- lib/models/social_wall/social_wall_rss_item.dart:109

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Progress

Fixed (rule v11): preceding unconditional `add`, compound null-or-empty ternary, `.first`/`.last` on a fixed literal (including through `.map`). Still reported: an `add` made inside a helper method, one-in one-out results (`decodeChunk([x]).single`) and caller-side length checks; each needs interprocedural analysis.

---

## Closing note (2026-12-04)

Fixed: an add inside a private same-file helper that always ends with that add, and caller-side length checks for `.first`/`.last` on a parameter of a private same-file function when every call passes a guarded value. Public, torn-off, part-file, async and closure forms still report. Tests: `test/rules/data/guard_proof_false_positive_test.dart`.

Declined: one-in one-out results (`decodeChunk([x]).single`). A one-element input does not prove a one-element result without analyzing the callee body and everything it calls, so the case keeps reporting. Public or cross-file helpers and callers keep reporting for the same reason.
