# PLAN: shared bounded ancestor walker

**Status: Proposed, not implemented**

Created: 2026-11-30

## Evidence level

Every finding here comes from reading the source. None is reproduced, except `prefer_utc_for_storage`, which is being fixed separately and is not part of this work. Reproduce each site before changing it; drop any site that does not reproduce and record why here.

Line numbers are as of 2026-11-30. Search by rule class if they have moved.

## Problem

Rules walk `node.parent` and regex-match `toSource()` of each ancestor with no declaration boundary (or a partial one). The source of a high ancestor is the whole member, class or file, so an unrelated match elsewhere either causes a false positive or silently suppresses a report. Re-stringifying every ancestor is also quadratic.

## Existing helpers (checked)

None is a general bounded walker:

| Helper | What it does | Reuse |
| --- | --- | --- |
| `lib/src/early_exit_guard_utils.dart`, `hasDominatingEarlyExitGuard` | Looks for preceding guard clauses in ancestor blocks; private `_isClosureBoundary` stops at closures, methods, functions | Same closure concept. Not a general iterator; does not stop at constructors or field initializers |
| `lib/src/async_context_utils.dart`, `hasAncestorMountedCheck` | Mounted-check walk; stops at `FunctionExpression` / `MethodDeclaration` | Single purpose |
| `lib/src/widget_ancestor_utils.dart` | Widget-tree questions | No general walker |

## Prior art: the `prefer_utc_for_storage` fix (in progress, may change)

`_isInStorageContext` in `lib/src/rules/core/async_rules.dart` (about line 2196):

- stops at the first `Statement`;
- on `ReturnStatement`, decides by the enclosing method or function NAME (`_serializerName`), not its source, and treats a closure as a boundary.

Takeaways for the helper: decide by declaration name through the AST, and make the closure boundary explicit.

Seen by reading, unverified: the loop only ends at a `Statement`, so a `=>` body or a field / top-level initializer has no stop and can still reach the class or file source. Check this once that fix lands; if it holds, migrate it to the helper too.

## Step 1: the helper

New file `lib/src/ancestor_utils.dart`:

```dart
/// Ancestors of [node], nearest first, ending at the enclosing member.
Iterable<AstNode> ancestorsWithinMember(
  AstNode node, {
  required bool crossClosures,
});

/// The member that bounds the walk, for name checks.
AstNode? enclosingMember(AstNode node);
```

Contract:

- Boundaries: `MethodDeclaration`, `ConstructorDeclaration`, top-level `FunctionDeclaration`, `FieldDeclaration`, `TopLevelVariableDeclaration`.
- The boundary declaration is NOT yielded: its `toSource()` is the whole member. Callers that need it use `enclosingMember` and read its name, parameters or body deliberately.
- Never yields a class, mixin, enum, extension or `CompilationUnit`. Stop at any `ClassMember` or `CompilationUnitMember` as a catch-all (enum constant arguments, metadata, supertype clauses).
- A local function is not a member boundary: its `FunctionDeclaration` sits under a `FunctionDeclarationStatement`. Treat it like a closure.
- `crossClosures` is required, so every caller states its choice. `false` ends the walk at a `FunctionExpression` that is not the body of a top-level function.
- `=>` bodies, field initializers and top-level initializers contain no `Statement`, so the member boundary, not a statement, must end the walk.

Helper tests: block body, `=>` method / function / getter, constructor body and initializer list, field and top-level initializers, closure with both flag values, nested local function, enum constant argument, annotation.

## Step 2: prefer AST checks

Replace source matching where the intent is a name: method invocation name, constructor type name, named argument label, declaration name, identifier. Where text matching must remain, match only nodes yielded by the helper (or one deliberately chosen subtree), never an arbitrary ancestor. Comments and string literals must not count as evidence.

A bounded walk that still matches a whole `Block` is not enough on its own: sibling statements stay visible. Decide per rule which nodes count.

## Step 3: migrate, security first

Seven sites, under `lib/src/rules/` (`prefer_utc_for_storage` excluded). They do not all reach the same distance:

| Order | Site (walk line) | Rule | Current boundary | Effect of a stray match |
| --- | --- | --- | --- | --- |
| 1 | `security/security_network_input_rules.dart:2598` | `avoid_path_traversal` | Breaks after matching the `MethodDeclaration` / `FunctionDeclaration`. Member-wide, NOT file-reaching: the rule returns early without a method or function | Suppresses: security false negative (any `startsWith`, `validate`, etc. in the member) |
| 2 | `packages/supabase_rules.dart:162` | `avoid_supabase_anon_key_in_code` | Breaks after matching a `FunctionBody` or `ClassDeclaration`; field initializers reach the class, top-level ones the file | Reports (false positive) |
| 3 | `platforms/ios_capabilities_permissions_rules.dart:2749` | `require_ios_accessibility_large_text` | None | Suppresses |
| 4 | `packages/firebase_rules.dart:743` | `require_database_index` | `MethodDeclaration` only (matched first); functions, constructors, initializers reach class / file | Treats a call as a database query (false positive) |
| 5 | `widget/ui_ux_rules.dart:1109` | `require_empty_results_state` | `MethodDeclaration` only, same gaps | Suppresses |
| 6 | `ui/accessibility_rules.dart:2426` | `require_error_identification` | `depth < 10` | Suppresses |
| 7 | `network/api_network_rules.dart:1311` | `prefer_streaming_response` (the `get` / `download` visitor) | `depth < 5` | Reports |

For each site:

1. Write a failing test first, using `test/support/resolved_rule_harness.dart` where types matter. Put the stray evidence outside the intended scope.
2. Cover: `=>` body, field initializer, top-level initializer, `return`, closure (evidence inside and outside it). Skip a shape only when the rule cannot fire there, and say so in the test.
3. Choose and document `crossClosures`.
4. Migrate to the helper and AST checks. Keep the true-positive and existing suppression tests passing.
5. Bump the rule version (`{vN}`) and add a CHANGELOG entry under the existing Unreleased section.

Per-rule cautions:

- `avoid_path_traversal`: validation is often a sibling guard statement (`if (!isWithin(...)) throw ...;`), so dropping member-level matching without a replacement creates false positives. Require the validation call to involve the tainted parameter or a value derived from it. `isFromPlatformPathApi` (`lib/src/platform_path_utils.dart`) also string-matches whole bodies; note it, do not widen this task without approval.
- Depth-limited sites: removing the depth cap changes behavior within a member too. Add a deeply nested case.
- `require_ios_accessibility_large_text`: theme definitions are legitimately top-level variables, fields or getters. Check the declaration name and type (`ThemeData`, `TextTheme`) through `enclosingMember`.

## Later / out of scope

Not part of this plan; triage separately. Also unreproduced.

Whole-scope or whole-file source scans:

- `widget/forms_rules.dart:1616`
- `widget/widget_patterns_require_rules.dart:1892`
- `widget/ui_ux_rules.dart:1613` (`_scopeSource`)

Walks that over-reach:

- `resources/file_handling_rules.dart:1734`
- `widget/dialog_snackbar_rules.dart:427`
- `network/api_network_rules.dart:3210`
- `security/security_network_input_rules.dart:1040`
- `packages/drift_rules.dart:410`

16 unbounded guard walks that match only a condition (lower risk), for example `config/platform_rules.dart:119` and `:224`, `data/collection_rules.dart:1065` and `:1095`, `data/type_safety_rules.dart:1472` (this one has `depth < 5`). The remaining entries are not listed here; re-survey before working on them.

## Done when

- Helper and its tests exist.
- Each of the seven sites has a reproducing test that failed before and passes after, or a recorded reason it does not reproduce.
- No migrated site matches `toSource()` of an ancestor at or above the member declaration without a documented reason.
