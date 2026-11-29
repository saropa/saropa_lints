# Investigate: `avoid_expanded_outside_flex` reading a same-project wrapper's `build`

Further investigation only. No implementation has been decided.

## Current behavior (rule v8)

A flex child listed in the `children` of a custom widget is exempt when the
first Flutter SDK class on the widget's superclass chain is `Widget`,
`StatelessWidget`, `StatefulWidget`, `Row`, `Column` or `Flex`, or there is
none. The widget's `build` is not read.

Verified against the real Flutter SDK with a resolved scan:

| Shape | Result | Correct? |
|---|---|---|
| Wrapper whose `build` returns `Wrap(children: children)` | Not reported | No. Runtime `ParentDataWidget` error goes unreported. |
| Custom `MultiChildRenderObjectWidget` creating a vertical `RenderFlex` | Reported | No, though building flex behavior this way is unusual. |
| `Column(children: [Wrap(children: [Expanded()])])` | Not reported | No. Same result before v8: the walk accepts any flex ancestor. |

The third row is independent of wrappers and can be examined separately.

## Goal

For a wrapper declared in the same project, confirm that its `children` reach
a `Row`, `Column` or `Flex`, and report when they demonstrably reach a
non-flex widget.

## Possible approach

1. Resolve the constructed type to its element and keep the current SDK-base
   test as the first filter.
2. Locate the `build` method: on the class for a `StatelessWidget`, on the
   `State` class returned by `createState` for a `StatefulWidget`.
3. Get its AST. Same file: search the current `CompilationUnit`. Other file:
   parse the declaring source (`parseString`), cached by path and content.
4. Trace the constructor's `children` parameter to the field, then find every
   use of that field (`widget.children` in a `State`).
5. Classify three ways: reaches a flex (exempt), reaches only known non-flex
   widgets (report), anything else (exempt, as today).

The third class must stay the default. The rule's severity is ERROR, so an
unproven case must not report.

## Concerns

- **Stale diagnostics.** The analysis server re-analyzes dependents when an
  API changes. Whether a change confined to a wrapper's `build` body
  re-analyzes the files that use the wrapper needs to be tested; if it does
  not, the editor shows results from the old `build`.
- **Reading outside the unit.** Rules receive the current unit. Reading
  another file means synchronous I/O inside a visitor and a parse that has no
  element resolution, so `Column` is matched by name there.
- **Unsaved buffers.** A direct disk read misses editor overlays.
- **Performance and memory.** The cache needs a bound and invalidation. The
  plugin has a history of memory growth, so measure before adopting.
- **Scan CLI parity.** Parallel workers each build their own cache. The
  unresolved scan has no element to locate the wrapper by.
- **Tracing limits.** `children` may be mapped, spread, filtered, passed to a
  helper method, forwarded to another wrapper, or used differently per branch
  (`isWide ? Row(...) : Wrap(...)`). Forwarding chains need a depth limit and
  a cycle guard.

## Open questions

- How many real wrappers lay out their `children` in a non-flex widget? Without
  a count from real projects the missed case has unknown value.
- Does the analyzer plugin API offer access to another library's AST that
  respects overlays and dependency invalidation?
- Should a branch that reaches a flex on one path and a non-flex on another
  report?
- Are path and git dependencies "same project" (monorepos)?
- Would an opt-out or opt-in list of wrapper names in
  `analysis_options_custom.yaml` cover the need at lower cost?
- Does `avoid_flexible_outside_flex`, which still reports inside custom
  wrappers, share whatever is built?
