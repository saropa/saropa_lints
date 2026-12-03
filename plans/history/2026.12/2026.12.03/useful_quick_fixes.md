

![Problems panel and reported code](useful_quick_fixes.png)

``` dart
  Widget _buildList(BuildContext context) {
    final double inset = ThemeCommonSpace.Medium.size;
    return CompositedTransformFollower(
      link: _link,
      showWhenUnlinked: false,
      targetAnchor: Alignment.bottomLeft,
      followerAnchor: Alignment.topLeft,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: SizedBox(
          width: _width > inset * 2 ? _width - inset * 2 : _width,
          // Keeps the list inside the pill's tap region, so a tap on a line never closes the
          // keyboard first, and a tap on a line never moves focus away from the box.
          child: TextFieldTapRegion(
            child: ExcludeFocus(
              child: CommonCard(
                options: const CommonCardOptions(margin: EdgeInsets.zero, padding: EdgeInsets.zero),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final RecentSearchEntry entry in _lines)
                      _SearchRecentLine(
                        key: ValueKey<String>(entry.text),
                        entry: entry,
                        onTap: () => _pick(entry.text),
                        onRemove: () => unawaited(_remove(entry)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
```

[{
	"resource": "/d:/src/contacts/lib/components/main_layout/search/search_recent_dropdown.dart",
	"owner": "saropaLintsLsp",
	"code": "require_field_dispose",
	"severity": 4,
	"message": "[require_field_dispose] Disposable field may not be properly disposed. {v3}",
	"source": "saropa_lints",
	"startLineNumber": 58,
	"startColumn": 3,
	"endLineNumber": 58,
	"endColumn": 68,
	"origin": "extHost1"
},{
	"resource": "/d:/src/contacts/lib/components/main_layout/search/search_recent_dropdown.dart",
	"owner": "saropaLintsLsp",
	"code": "require_rtl_layout_support",
	"severity": 4,
	"message": "[require_rtl_layout_support] Hardcoded left/right directional value detected. This layout will render incorrectly for RTL (right-to-left) languages such as Arabic, Hebrew, Persian, and Urdu, affecting over 500 million users worldwide. Use directional equivalents (start/end) that automatically adapt to the text direction, ensuring your layout works correctly in both LTR and RTL contexts. {v1}",
	"source": "saropa_lints",
	"startLineNumber": 180,
	"startColumn": 21,
	"endLineNumber": 180,
	"endColumn": 41,
	"origin": "extHost1"
},{
	"resource": "/d:/src/contacts/lib/components/main_layout/search/search_recent_dropdown.dart",
	"owner": "saropaLintsLsp",
	"code": "require_rtl_layout_support",
	"severity": 4,
	"message": "[require_rtl_layout_support] Hardcoded left/right directional value detected. This layout will render incorrectly for RTL (right-to-left) languages such as Arabic, Hebrew, Persian, and Urdu, affecting over 500 million users worldwide. Use directional equivalents (start/end) that automatically adapt to the text direction, ensuring your layout works correctly in both LTR and RTL contexts. {v1}",
	"source": "saropa_lints",
	"startLineNumber": 181,
	"startColumn": 23,
	"endLineNumber": 181,
	"endColumn": 40,
	"origin": "extHost1"
},{
	"resource": "/d:/src/contacts/lib/components/main_layout/search/search_recent_dropdown.dart",
	"owner": "saropaLintsLsp",
	"code": "prefer_single_container",
	"severity": 2,
	"message": "[prefer_single_container] Nested decoration widgets could be a single Container. Using nested Padding, DecoratedBox, etc. is verbose when Container provides all these features in one widget. {v2}",
	"source": "saropa_lints",
	"startLineNumber": 182,
	"startColumn": 14,
	"endLineNumber": 208,
	"endColumn": 8,
	"origin": "extHost1"
}]

## Resolution

- `require_field_dispose`: `MenuController` and `OverlayPortalController` are no longer tracked; neither declares `dispose()`.
- `prefer_single_container`: reports only parent/child pairs one `Container` reproduces exactly (`Align` > `SizedBox` is not one); highlights the outer constructor name.
- `require_rtl_layout_support`: new quick fix for `TextAlign` and `Alignment` values, with `.resolve(Directionality.of(context))` where the slot requires `Alignment`; none for `EdgeInsets.fromLTRB`.
- Language server: added "Ignore rule for this line/file" actions; fixed missing quick fixes on Windows after the startup scan (URI spelling); no actions on unsaved buffers.

Checked: scoped tests, scan CLI on the `prefer_single_container` fixture, and a `textDocument/codeAction` request against `bin/lsp_server.dart` on a temporary project with a Flutter stub.

Unverified in a real editor: the quick-fix menu in VS Code, applying each fix on the reported file, behavior against the real Flutter SDK, and the unsaved-buffer behavior (including a buffer restored unsaved at window reload, which is not detected).
