/// Behavior tests for `avoid_money_arithmetic_on_double`, run against a fully
/// resolved unit because the rule reports only when an operand is `double`.
library;

import 'package:saropa_lints/src/rules/core/performance_rules.dart';
import 'package:test/test.dart';

import '../../support/resolved_rule_harness.dart';

/// Number of diagnostics the rule reports for [code].
Future<int> _count(String code) async =>
    (await runRuleResolved(AvoidMoneyArithmeticOnDoubleRule(), code)).length;

void main() {
  group('avoid_money_arithmetic_on_double bare amount', () {
    // Regression: color/animation helpers name a magnitude `amount`.
    test('does not report generic magnitude math', () async {
      expect(
        await _count('''
double darken(double lightness, double amount) =>
    (lightness - amount).clamp(0.0, 1.0);
double lighten(double lightness, double amount) =>
    (lightness + amount).clamp(0.0, 1.0);
double lerp(double a, double b, double amount) => a + (b - a) * amount;
double scale(double amount) => amount / 100;
double shade(double widthTotal, double amount) => widthTotal - amount;
double private(double v, double _amount) {
  final result = v * _amount;
  return result;
}
// An outer money name must not vouch for an argument of another call.
double tint(double v) => v;
double budget(double l, double amount) => tint(l - amount);
'''),
        0,
      );
    });

    // One case per source so each corroboration path is proven on its own.
    const Map<String, String> stillReported = <String, String>{
      'money word on the other operand':
          'double f(double amount, double fee) => amount + fee;',
      'money word inside a compound other operand':
          'double f(double amount, double taxRate) => amount * taxRate;',
      'money word nested in the other operand':
          'double f(double amount, double taxRate) => amount * (1 + taxRate);',
      'money word reached through a property':
          'class O { double fee = 1; }\n'
          'double f(double amount, O o) => amount + o.fee;',
      'financial variable receiving the result':
          'void f(double amount) { final discount = amount * 0.15; }',
      'financial assignment target':
          'void f(double amount, double tax) { tax = amount * 0.15; }',
      'financial function returning the result':
          'double fee(double amount) => (amount * 0.029).roundToDouble();',
      'compound amount identifier':
          'double f(double paymentAmount, double k) => paymentAmount - k;',
      'other money identifier alone':
          'double f(double price, double rate) => price * rate;',
    };

    stillReported.forEach((String name, String code) {
      test('still reports: $name', () async {
        expect(await _count(code), 1);
      });
    });
  });
}
