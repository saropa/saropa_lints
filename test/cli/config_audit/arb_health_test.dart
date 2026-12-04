/// Tests for the per-message `arb_icu_and_encoding_health` checks. ICU
/// parsing is in `icu_parser_test.dart`, file reading in `arb_files_test.dart`.
///
/// ARB fixtures are synthetic in-memory documents; each case asserts
/// both that a defect is found at the right place and that the clean form of
/// the same message produces nothing.
library;

import 'package:saropa_lints/src/cli/config_audit/arb_files.dart';
import 'package:saropa_lints/src/cli/config_audit/audit_finding.dart';
import 'package:saropa_lints/src/cli/config_audit/check_arb_health.dart';
import 'package:saropa_lints/src/cli/config_audit/jsonc_document.dart';
import 'package:test/test.dart';

import 'audit_test_support.dart';

/// Run context with [template] placeholder sets (used by the template text,
/// nothing declared in metadata) and default options.
ArbRunContext _run([Map<String, Set<String>>? template]) => (
  options: const L10nOptions(),
  templatePath: 'app_en.arb',
  template: template?.map(
    (String k, Set<String> used) => MapEntry<String, TemplateMessage>(k, (
      used: used,
      declared: <String>{},
    )),
  ),
);

/// Message keys of the issues found in an ARB document with [text].
List<String> _keys(String text, [Map<String, Set<String>>? template]) =>
    checkArbMessages(
      jsoncDoc(text, path: 'app_fr.arb'),
      _run(template),
    ).map((AuditIssue i) => i.messageKey.split('.').last).toList();

void main() {
  group('relax-syntax per-message checks', () {
    const L10nOptions relax = L10nOptions(relaxSyntax: true);

    /// Run context whose template is [templateText] read with relax-syntax.
    ArbRunContext relaxedRun(String templateText) {
      final JsoncDocument tmpl = jsoncDoc(templateText, path: 'app_en.arb');
      return (
        options: relax,
        templatePath: 'app_en.arb',
        template: templatePlaceholders(tmpl, relax),
      );
    }

    /// Issue keys for translation [text] under [run].
    List<String> keysIn(String text, ArbRunContext run) => checkArbMessages(
      jsoncDoc(text, path: 'app_fr.arb'),
      run,
    ).map((AuditIssue i) => i.messageKey.split('.').last).toList();

    // Regression: relax-syntax was ignored, so literal braces were read as
    // placeholders and reported as unknown/missing against the template.
    test('literal braces are not placeholder mismatches', () {
      final ArbRunContext run = relaxedRun('{"a": "Use {braces} here"}');
      expect(run.template!['a']!.used, isEmpty);
      expect(keysIn('{"a": "Utilisez {accolades} ici"}', run), isEmpty);
      // Without relax-syntax the same pair is a mismatch.
      expect(
        _keys('{"a": "{accolades}"}', <String, Set<String>>{
          'a': <String>{'braces'},
        }),
        <String>['placeholderUnknown', 'placeholderMissing'],
      );
    });

    test('declared placeholders are still compared', () {
      final ArbRunContext run = relaxedRun(
        '{"a": "Hi {name}", "@a": {"placeholders": {"name": {}}}}',
      );
      expect(keysIn('{"a": "Salut {name}"}', run), isEmpty);
      expect(keysIn('{"a": "Salut {nom}"}', run), <String>[
        'placeholderMissing',
      ]);
    });

    test('translation without a template message is skipped, not guessed', () {
      final ArbRunContext run = relaxedRun('{}');
      expect(keysIn('{"b": "{n, plural, one{x}}"}', run), isEmpty);
      // The template file itself uses its own declared names.
      final JsoncDocument tmpl = jsoncDoc(
        '{"b": "{n, plural, one{x}}", "@b": {"placeholders": {"n": {}}}}',
        path: 'app_en.arb',
      );
      final List<AuditIssue> own = checkArbMessages(tmpl, run);
      expect(own.single.messageKey, endsWith('missingOther'));
    });
  });

  group('per-message checks', () {
    test('missing other in plural and select', () {
      expect(_keys('{"a": "{n, plural, one{x}}"}'), <String>['missingOther']);
      expect(_keys('{"a": "{g, select, male{x}}"}'), <String>['missingOther']);
      expect(_keys('{"a": "{n, plural, one{x} other{y}}"}'), isEmpty);
    });

    test('=1 before one is reported on the earlier part', () {
      const String text = '{"a": "{n, plural, =1{one} one{1} other{many}}"}';
      final AuditIssue issue = checkArbMessages(
        jsoncDoc(text, path: 'app_fr.arb'),
        _run(),
      ).single;
      expect(issue.args, <String, String>{
        'key': 'a',
        'part': '=1',
        'laterPart': 'one',
      });
      expect(text.substring(issue.start, issue.end), '=1');
      expect(_keys('{"a": "{n, plural, =0{z} one{1} other{m}}"}'), isEmpty);
      expect(_keys('{"a": "{g, select, one{1} one{2} other{m}}"}'), isEmpty);
    });

    test('U+FFFD is located in source even after escapes', () {
      final String text = '{"a": "x\\n${String.fromCharCode(0xFFFD)}y"}';
      final AuditIssue issue = checkArbMessages(
        jsoncDoc(text, path: 'app_fr.arb'),
        _run(),
      ).single;
      expect(issue.start, text.indexOf(String.fromCharCode(0xFFFD)));
      expect(_keys('{"a": "clean"}'), isEmpty);
    });

    test('placeholder mismatch against the template', () {
      final Map<String, Set<String>> template = <String, Set<String>>{
        'a': <String>{'name'},
      };
      expect(_keys('{"a": "{other_name}"}', template), <String>[
        'placeholderUnknown',
        'placeholderMissing',
      ]);
      expect(_keys('{"a": "Bonjour {name}"}', template), isEmpty);
      // The template itself is never compared with itself.
      final JsoncDocument tmpl = jsoncDoc('{"a": "{x}"}', path: 'app_en.arb');
      expect(checkArbMessages(tmpl, _run(template)), isEmpty);
    });

    // Regression: names declared only in the template's @key.placeholders
    // metadata were reported as unknown, though gen-l10n makes them method
    // parameters. They are allowed but never expected (not "missing").
    test('placeholders declared in template metadata are allowed', () {
      final JsoncDocument tmpl = jsoncDoc(
        '{"a": "Hi {name}", "@a": {"placeholders": '
        '{"name": {}, "count": {"type": "int"}}}}',
        path: 'app_en.arb',
      );
      final ArbRunContext run = (
        options: const L10nOptions(),
        templatePath: 'app_en.arb',
        template: templatePlaceholders(tmpl, const L10nOptions()),
      );
      expect(run.template!['a']!.declared, <String>{'name', 'count'});
      List<String> keysFor(String text) => checkArbMessages(
        jsoncDoc(text, path: 'app_fr.arb'),
        run,
      ).map((AuditIssue i) => i.messageKey.split('.').last).toList();
      expect(keysFor('{"a": "Salut {name}, {count}"}'), isEmpty);
      // Declared-only `count` is not expected; template-used `name` is.
      expect(keysFor('{"a": "Salut"}'), <String>['placeholderMissing']);
      expect(keysFor('{"a": "Salut {name} {nom}"}'), <String>[
        'placeholderUnknown',
      ]);
    });

    test('metadata keys and non-string values are skipped', () {
      expect(_keys('{"@@locale": "fr", "@a": {"x": "{"}, "n": 1}'), isEmpty);
    });
  });
}
