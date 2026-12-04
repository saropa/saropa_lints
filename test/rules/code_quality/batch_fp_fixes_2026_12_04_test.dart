// Resolved-analyzer regressions for a batch of false-positive reports filed
// 2026-12-04. Every rule is pinned twice: the reported shape must stay silent
// and a near-miss real violation must still be reported.
library;

import 'dart:io';

import 'package:saropa_lints/saropa_lints.dart' show SaropaLintRule;
import 'package:saropa_lints/src/rules/architecture/lifecycle_rules.dart';
import 'package:saropa_lints/src/rules/architecture/structure_rules.dart';
import 'package:saropa_lints/src/rules/core/compound_performance_rules.dart';
import 'package:saropa_lints/src/rules/core/state_management_rules.dart';
import 'package:saropa_lints/src/rules/platforms/android_rules.dart';
import 'package:saropa_lints/src/rules/platforms/windows_rules.dart';
import 'package:saropa_lints/src/rules/security/security_network_input_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';
import '../../support/safe_delete.dart';

/// Number of diagnostics [rule] reports on [code].
Future<int> _count(SaropaLintRule rule, String code) async =>
    (await runRuleResolved(rule, code)).length;

void main() {
  group('avoid_case_sensitive_path_comparison', () {
    final rule = AvoidCaseSensitivePathComparisonRule();

    test('silent: didUpdateWidget change detection', () async {
      expect(
        await _count(rule, '''
class W { String filePath = ''; }
class S {
  W widget = W();
  void didUpdateWidget(W oldWidget) {
    if (oldWidget.filePath != widget.filePath) {}
  }
}
'''),
        0,
      );
    });

    test('reports: two different objects outside didUpdateWidget', () async {
      expect(
        await _count(rule, '''
class W { String filePath = ''; }
bool same(W a, W b) => a.filePath == b.filePath;
'''),
        1,
      );
    });

    test('silent: value compared with the field that then caches it', () async {
      expect(
        await _count(rule, '''
class S {
  String? _lastAttemptedPath;
  void load(String assetPath) {
    if (assetPath == _lastAttemptedPath) return;
    _lastAttemptedPath = assetPath;
  }
}
'''),
        0,
      );
    });

    test('reports: field comparison with no cache write', () async {
      expect(
        await _count(rule, '''
class S {
  String _rootPath = '';
  bool isRoot(String filePath) => filePath == _rootPath;
}
'''),
        1,
      );
    });

    test('silent: identity within one collection', () async {
      expect(
        await _count(rule, '''
List<bool> f(List<String> fileList) {
  final String chosen = fileList.firstWhere((String n) => n.isNotEmpty);
  return fileList
      .map((String fileName) => fileName == fileList.first || fileName == chosen)
      .toList();
}
'''),
        0,
      );
    });

    test('reports: item compared with another collection', () async {
      expect(
        await _count(rule, '''
List<bool> f(List<String> fileList, List<String> others) =>
    fileList.map((String fileName) => fileName == others.first).toList();
'''),
        1,
      );
    });

    test('silent: URL path against slash, and web Uri paths', () async {
      expect(
        await _count(rule, '''
bool root(Uri u) => u.path == '/';
bool route(Uri probe, Uri uri) =>
    probe.host == uri.host && probe.path == uri.path;
'''),
        0,
      );
    });

    test('reports: Uri paths with no host involved', () async {
      expect(
        await _count(rule, 'bool f(Uri a, Uri b) => a.path == b.path;'),
        1,
      );
    });
  });

  group('avoid_screenshot_sensitive', () {
    final rule = AvoidScreenshotSensitiveRule();

    test('silent: account/profile/settings names alone', () async {
      expect(
        await _count(rule, '''
class ConnectedAccountsScreen {}
class UserProfileCountryWidget {}
class UserSettingsImportOptionsWidget {}
'''),
        0,
      );
    });

    test(
      'reports: weak name with sensitive content, and strong name',
      () async {
        expect(
          await _count(rule, '''
class AccountScreen { String? apiToken; }
class SettingsPage { Object build() => Field(obscureText: true); }
class Field { Field({bool? obscureText}); }
class PaymentScreen {}
'''),
          3,
        );
      },
    );
  });

  group('require_android_12_splash', () {
    final rule = RequireAndroid12SplashRule();
    const String source = '''
class StatelessWidget {}
class SpinSplash extends StatelessWidget {}
''';

    /// Runs the rule in a throwaway project whose `values-v31/styles.xml`
    /// holds [styles] (no resource folder when null).
    Future<int> inProject(String? styles) async {
      final Directory root = Directory.systemTemp.createTempSync('splash_');
      try {
        File('${root.path}/pubspec.yaml').writeAsStringSync('name: x\n');
        if (styles != null) {
          final Directory res = Directory(
            '${root.path}/android/app/src/main/res/values-v31',
          )..createSync(recursive: true);
          File('${res.path}/styles.xml').writeAsStringSync(styles);
        }
        return (await runRuleResolved(rule, source, projectRoot: root)).length;
      } finally {
        safeDeleteDir(root);
      }
    }

    const String item =
        '<item name="android:windowSplashScreenBackground">#fff</item>';

    test('silent when values-v31 styles configure the splash', () async {
      expect(await inProject('<resources>$item</resources>'), 0);
    });

    test('reports without resources, or with a commented-out item', () async {
      expect(await inProject(null), 1);
      expect(await inProject('<resources><!-- $item --></resources>'), 1);
    });
  });

  group('require_app_lifecycle_handling', () {
    final rule = RequireAppLifecycleHandlingRule();

    /// A State class whose outer subscription is canceled in dispose() and
    /// whose inner ones run [onCancel] when the controller is canceled.
    String state(String onCancel) =>
        '''
import 'dart:async';
class State<T> { void dispose() {} }
class _S extends State<int> {
  StreamSubscription<int>? _outer;
  void init(List<Stream<int>> sources) {
    _outer = merge(sources).listen((_) {});
  }
  Stream<int> merge(List<Stream<int>> sources) => Stream<int>.multi((c) {
    final subs = <StreamSubscription<int>>[];
    for (final s in sources) {
      subs.add(s.listen(c.add));
    }
    c.onCancel = () {
      $onCancel
    };
  });
  @override
  void dispose() {
    _outer?.cancel();
    super.dispose();
  }
}
''';

    test('silent: inner subscriptions canceled in onCancel', () async {
      expect(
        await _count(rule, state('for (final x in subs) { x.cancel(); }')),
        0,
      );
      expect(await _count(rule, state('subs.forEach((x) => x.cancel());')), 0);
    });

    test('silent: single inner subscription canceled in onCancel', () async {
      expect(
        await _count(rule, '''
import 'dart:async';
class State<T> {}
class _S extends State<int> {
  void wire(StreamController<int> c, Stream<int> source) {
    StreamSubscription<int>? inner;
    c.onListen = () => inner = source.listen(c.add);
    c.onCancel = () => inner?.cancel();
  }
  void dispose() {}
}
'''),
        0,
      );
    });

    test('reports: onCancel that cancels nothing', () async {
      expect(await _count(rule, state('subs.clear();')), 1);
    });
  });

  group('require_did_update_widget_check', () {
    final rule = RequireDidUpdateWidgetCheckRule();

    /// A State whose didUpdateWidget runs [body].
    String state(String body) =>
        '''
class State<T> {}
class W { int value = 0; List<int> units = []; }
class S extends State<W> {
  W widget = W();
  int? _cached;
  List<int>? _units;
  static const int limit = 3;
  void didUpdateWidget(W old) {
    $body
  }
}
''';

    test('silent: widget property compared with a cached field', () async {
      expect(await _count(rule, state('if (widget.value != _cached) {}')), 0);
      expect(
        await _count(rule, state('if (!identical(widget.units, _units)) {}')),
        0,
      );
    });

    test('reports: unconditional work or constant comparison', () async {
      for (final String body in <String>[
        '_cached = widget.value;',
        'if (widget.value > limit) {}',
        'if (widget.value != limit) {}',
      ]) {
        expect(await _count(rule, state(body)), 1, reason: body);
      }
    });
  });

  group('require_notify_listeners', () {
    final rule = RequireNotifyListenersRule();

    /// A ChangeNotifier subclass with [members].
    String notifier(String members) =>
        '''
import 'dart:async';
class ChangeNotifier { void notifyListeners() {} void dispose() {} }
class C extends ChangeNotifier {
  $members
}
''';

    test('silent: dispose, memoization, handles, private-only state', () async {
      expect(
        await _count(
          rule,
          notifier('''
  Future<int>? _load;
  Timer? _timer;
  int _base = 0;
  Future<int> load() => _load ??= Future<int>.value(1);
  void stop() { _timer = null; }
  void rebase() { _base = 1; }
  @override
  void dispose() { _load = null; super.dispose(); }
'''),
        ),
        0,
      );
    });

    test('silent: delegates to a method that notifies', () async {
      expect(
        await _count(
          rule,
          notifier('''
  int _n = 0;
  int get n => _n;
  void start() { _n = 1; _flush(); }
  void _flush() { notifyListeners(); }
'''),
        ),
        0,
      );
    });

    test('reports: observable field changed without notifying', () async {
      expect(
        await _count(
          rule,
          notifier('''
  int _n = 0;
  int? _m;
  int get _double => _n * 2;
  int get shown => _double;
  int? get m => _m;
  void bump() { _n = 1; }
  void fill() { _m ??= 2; }
'''),
        ),
        2,
      );
    });
  });

  group('prefer_static_method', () {
    final rule = PreferStaticMethodRule();

    test('silent: Enum.name and extension members on this', () async {
      expect(
        await _count(rule, '''
enum Kind {
  one;
  String label() => name;
}
class Contact {
  String letters() => avatarLetters();
}
extension ContactX on Contact {
  String avatarLetters() => 'A';
}
'''),
        0,
      );
    });

    test('reports: extension member called on another object', () async {
      expect(
        await _count(rule, '''
class Contact {
  String letters(Contact other) => other.avatarLetters();
}
extension ContactX on Contact {
  String avatarLetters() => 'A';
}
'''),
        1,
      );
    });
  });

  group('avoid_clip_path_in_animated_builder', () {
    final rule = AvoidClipPathInAnimatedBuilderRule();

    /// An AnimatedBuilder over `a` whose builder body is [body].
    String builder(String body) =>
        '''
enum Clip { none, antiAlias }
enum AnimationStatus { completed, forward }
class Anim {
  bool isCompleted = false;
  double value = 0;
  AnimationStatus status = AnimationStatus.forward;
}
class AnimatedBuilder { AnimatedBuilder({Object? animation, Object? builder}); }
class ClipPath {
  ClipPath({Object? clipper, Object? clipBehavior, Object? child});
}
class Reveal { Reveal(double v); }
Object f(Anim a, Object c, Reveal fixed) => AnimatedBuilder(
  animation: a,
  builder: () $body,
);
''';

    test('silent: reveal dropped on completion', () async {
      expect(
        await _count(
          rule,
          builder('=> a.isCompleted ? c : ClipPath(clipper: Reveal(a.value))'),
        ),
        0,
      );
      expect(
        await _count(
          rule,
          builder('''{
    final bool done = a.status == AnimationStatus.completed;
    return ClipPath(
      clipper: done ? null : Reveal(a.value),
      clipBehavior: done ? Clip.none : Clip.antiAlias,
    );
  }'''),
        ),
        0,
      );
      expect(
        await _count(
          rule,
          builder('''{
    if (a.isCompleted) return c;
    return ClipPath(clipper: Reveal(a.value));
  }'''),
        ),
        0,
      );
    });

    test('reports: never dropped, fixed clipper, or inverted guard', () async {
      for (final String body in <String>[
        '=> ClipPath(clipper: Reveal(a.value))',
        '=> a.isCompleted ? c : ClipPath(clipper: fixed)',
        '=> a.isCompleted ? ClipPath(clipper: Reveal(a.value)) : c',
      ]) {
        expect(await _count(rule, builder(body)), 1, reason: body);
      }
    });
  });
}
