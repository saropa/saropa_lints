/// Changelog splitting, classification and matching (plan 3.3).
library;

import 'package:saropa_lints/src/package_api/contract/contract.dart';
import 'package:saropa_lints/src/package_api/diff/changelog_attacher.dart';
import 'package:test/test.dart';

import 'surface_builders.dart';

ApiChange _change(String name, [ApiChangeKind kind = ApiChangeKind.added]) =>
    ApiChange(
      id: '$mainLibrary#$name',
      kind: kind,
      libraries: const [mainLibrary],
      breaking: false,
    );

ChangelogAttachResult _attach(String text, [List<ApiChange>? changes]) =>
    const ChangelogAttacher().attach(
      changes: changes ?? [],
      changelogText: text,
      from: '1.0.0',
      to: '1.2.0',
    );

List<ChangelogBullet> _bullets(String text) => _attach(text).unmatched;

void main() {
  test('only versions in (from, to] are read', () {
    final bullets = _bullets('''
## NEXT
* Adds nothing yet.
## 1.3.0
* Future.
## [1.2.0] - 2026-01-01
* Two.
## v1.1.0
* One.
## 1.0.0
* Zero.
''');
    expect(bullets.map((b) => (b.version, b.text)), [
      ('1.2.0', 'Two.'),
      ('1.1.0', 'One.'),
    ]);
  });

  test('wrapped bullets keep every line', () {
    final bullet = _bullets('''
## 1.1.0
* Uses the scrim color
  of the color scheme
for the barrier.
''').single;
    expect(
      bullet.text,
      'Uses the scrim color of the color scheme for the barrier.',
    );
    expect(bullet.category, ChangelogCategory.behavior);
  });

  test('numbered lists count', () {
    expect(_bullets('## 1.1.0\n1. First\n2) Second\n'), hasLength(2));
  });

  test('categories: behavior, breaking, docs', () {
    final bullets = _bullets('''
## 1.2.0
* Makes the tooltip focusable.
* **BREAKING**: Removes the old flag.
* Moves the localization instructions.
### Breaking changes
* Renames a thing.
## 1.1.0
### Added
* A widget.
''');
    expect(bullets.map((b) => b.category), [
      ChangelogCategory.behavior,
      ChangelogCategory.breaking,
      ChangelogCategory.docs,
      ChangelogCategory.breaking,
      ChangelogCategory.added,
    ]);
  });

  test('a bullet attaches to every change it names', () {
    final result = _attach(
      '''
## 1.1.0
* Adds `Tooltip.showOnFocus` and `TooltipThemeData.showOnFocus`.
* Adds hoverDuration to TableRowInkWell.
* Fixes the color of a child widget.
''',
      [
        _change('Tooltip.new(showOnFocus:)', ApiChangeKind.parameterAdded),
        _change('TooltipThemeData.showOnFocus'),
        _change('TableRowInkWell.new(hoverDuration:)'),
        _change('Tooltip'),
        _change('Card.new(color:)', ApiChangeKind.parameterAdded),
        _change('child'),
      ],
    );
    expect(result.changes.map((c) => c.changelog.length), [1, 1, 1, 0, 0, 0]);
    expect(result.unmatched.single.text, 'Fixes the color of a child widget.');
  });

  test('no changelog leaves changes untouched', () {
    final result = const ChangelogAttacher().attach(
      changes: [_change('A')],
      changelogText: null,
      from: '1.0.0',
      to: '1.2.0',
    );
    expect(result.changes.single.changelog, isEmpty);
    expect(result.unmatched, isEmpty);
  });
}
