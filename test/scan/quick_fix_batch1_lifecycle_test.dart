// Applies the State lifecycle quick fixes to resolved source and checks the
// rewritten text, including the cases where no fix may be offered.
library;

import 'package:saropa_lints/saropa_lints.dart';
import 'package:test/test.dart';

import '../support/quick_fix_apply_batch1.dart';

/// A stand-in for Flutter's State: the example package has no Flutter.
const String _state = '''
class State<T> {
  void initState() {}
  void dispose() {}
  void didChangeDependencies() {}
  void didUpdateWidget(T old) {}
  void setState(void Function() fn) {}
}
''';

/// A State subclass whose body is [members].
String _widget(String members) =>
    '${_state}class W extends State<int> {\n'
    '  int x = 0;\n'
    '$members\n'
    '}\n';

/// Asserts the fix turns [before] into [after], or declines when equal.
void _case(
  String name,
  SaropaLintRule Function() rule,
  String before, [
  String? after,
]) {
  test(name, () async {
    final result = await applyRuleFix(rule, _widget(before));
    expect(result, _widget(after ?? before));
  });
}

void main() {
  group('require_super_dispose_call fix', () {
    SaropaLintRule rule() => RequireSuperDisposeCallRule();
    _case(
      'appends the call',
      rule,
      '  void dispose() {\n    x = 1;\n  }',
      '  void dispose() {\n    x = 1;\n    super.dispose();\n  }',
    );
    _case(
      'expands an empty body',
      rule,
      '  void dispose() {}',
      '  void dispose() {\n    super.dispose();\n  }',
    );
    _case(
      'no fix with an early return',
      rule,
      '  void dispose() {\n    if (x == 0) return;\n    x = 1;\n  }',
    );
    _case('no fix for an expression body', rule, '  void dispose() => x = 1;');
    _case('no fix for an async body', rule, '  void dispose() async {}');

    test('no fix when the superclass cannot be resolved', () async {
      const source = 'class W extends State<int> {\n  void dispose() {}\n}\n';
      expect(await applyRuleFix(rule, source), source);
    });
  });

  group('require_super_init_state_call fix', () {
    SaropaLintRule rule() => RequireSuperInitStateCallRule();
    _case(
      'inserts the call first',
      rule,
      '  void initState() {\n    x = 1;\n  }',
      '  void initState() {\n    super.initState();\n    x = 1;\n  }',
    );
    _case(
      'expands an empty body',
      rule,
      '  void initState() {}',
      '  void initState() {\n    super.initState();\n  }',
    );
    _case(
      'no fix for an expression body',
      rule,
      '  void initState() => x = 1;',
    );
  });

  group('avoid_unnecessary_overrides_in_state fix', () {
    SaropaLintRule rule() => AvoidUnnecessaryOverridesInStateRule();
    _case(
      'comments out a pure forward',
      rule,
      '  @override\n  void dispose() {\n    super.dispose();\n  }',
      '  // @override\n  // void dispose() {\n    // super.dispose();\n  // }',
    );
    _case(
      'no fix when super receives something else',
      rule,
      '  @override\n  void didUpdateWidget(int old) {\n'
          '    super.didUpdateWidget(x);\n  }',
    );
    _case(
      'no fix when code shares the line',
      rule,
      '  void dispose() { super.dispose(); } int y = 0;',
    );
    _case(
      'no fix with another annotation',
      rule,
      '  @deprecated\n  void dispose() {\n    super.dispose();\n  }',
    );
  });

  group('avoid_set_state_in_dispose fix', () {
    SaropaLintRule rule() => AvoidSetStateInDisposeRule();
    _case(
      'inlines a block callback',
      rule,
      '  void dispose() {\n    setState(() {\n      x = 1;\n      x = 2;\n'
          '    });\n    super.dispose();\n  }',
      '  void dispose() {\n    x = 1;\n    x = 2;\n    super.dispose();\n  }',
    );
    _case(
      'inlines an expression callback',
      rule,
      '  void dispose() {\n    setState(() => x = 1);\n  }',
      '  void dispose() {\n    x = 1;\n  }',
    );
    _case(
      'comments out an empty callback',
      rule,
      '  void dispose() {\n    setState(() {});\n  }',
      '  void dispose() {\n    // setState(() {});\n  }',
    );
    _case(
      'keeps braces around local declarations',
      rule,
      '  void dispose() {\n    setState(() {\n      final y = 1;\n'
          '      x = y;\n    });\n  }',
      '  void dispose() {\n    {\n      final y = 1;\n      x = y;\n    }\n'
          '  }',
    );
    _case(
      'no fix for a callback with return',
      rule,
      '  void dispose() {\n    setState(() {\n      if (x == 0) return;\n'
          '      x = 1;\n    });\n  }',
    );
    _case(
      'no fix inside a closure',
      rule,
      '  void dispose() {\n    void later() {\n      setState(() => x = 1);\n'
          '    }\n    later();\n  }',
    );
    _case(
      'no fix without a statement list',
      rule,
      '  void dispose() {\n    if (x == 0) setState(() => x = 1);\n  }',
    );
    _case(
      'no fix for a tear-off argument',
      rule,
      '  void _u() {}\n  void dispose() {\n    setState(_u);\n  }',
    );
    _case(
      'no fix for a multi-line string',
      rule,
      "  String s = '';\n  void dispose() {\n    setState(() {\n"
          "      s = '''a\n  b''';\n    });\n  }",
    );
  });

  group('avoid_unnecessary_setstate fix', () {
    SaropaLintRule rule() => AvoidUnnecessarySetStateRule();
    _case(
      'inlines in initState',
      rule,
      '  void initState() {\n    super.initState();\n'
          '    setState(() { x = 1; });\n  }',
      '  void initState() {\n    super.initState();\n    x = 1;\n  }',
    );
    _case(
      'no fix in an async method',
      rule,
      '  void didChangeDependencies() async {\n    await null;\n'
          '    setState(() => x = 1);\n  }',
    );
    _case(
      "no fix for another object's setState",
      rule,
      '  void initState() {\n    W().setState(() => x = 1);\n  }',
    );
  });
}
