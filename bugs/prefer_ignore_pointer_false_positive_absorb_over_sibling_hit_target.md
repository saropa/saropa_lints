# prefer_ignore_pointer false positive: AbsorbPointer stacked above a sibling hit target

Rule: prefer_ignore_pointer
Project file: lib/components/main_layout/grid_menu/grid_menu_pinned_tile.dart (`_editModeIcon`)

Code: a Stack paints, bottom to top, a 48x48 unpin hit box (a tappable sibling), then
`AbsorbPointer(child: iconStack)`, then the visible unpin badge.

Why AbsorbPointer is required: the icon sits over the hit box. AbsorbPointer makes the icon area a
hit-test target that ends the tap, so a stray tap on the icon never reaches the hit box below and
never unpins. IgnorePointer would let the tap fall through to the hit box and unpin the item.

Expected: no report when the AbsorbPointer is stacked above a sibling that handles taps and the
absorbing is the purpose. Suggested heuristic: skip when the AbsorbPointer is a Stack child that
has an earlier Stack sibling with a gesture/tap handler.
