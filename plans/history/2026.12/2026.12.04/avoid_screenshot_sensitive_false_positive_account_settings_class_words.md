# BUG: `avoid_screenshot_sensitive` — whole words account, profile and settings match non-sensitive screens

**Status: Fixed**

Created: 2026-12-04
Rule: `avoid_screenshot_sensitive`
File: `lib/src/rules/security/security_network_input_rules.dart` (line ~2164)
Severity: False positive
Rule version: avoid_screenshot_sensitive v6

---

## Summary

Pickers and settings screens with no financial or credential content are reported.

---

## Attribution Evidence

```bash
grep -rn "'avoid_screenshot_sensitive'" lib/src/rules/
# lib/src/rules/security/security_network_input_rules.dart:2164
```

---

## Reproducer

```dart
class ConnectedAccountsScreen extends StatelessWidget {} // OK, reported
class UserProfileCountryWidget extends StatelessWidget {} // OK, reported
class UserSettingsImportOptionsWidget extends StatelessWidget {} // OK, reported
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

`_sensitiveScreenNames` holds `settings`, `account` and `profile`. The class name alone decides.

---

## Suggested Fix

Report these three words only when the class also shows a sensitive signal, such as an obscured field or token display, or drop them.

---

## Fixture Gap

Add each reproducer case to the rule fixture.

---

## Triggering Sites (downstream app)

- lib/components/user/connected_accounts/connected_account_detail_screen.dart:22
- lib/components/user/connected_accounts/connected_accounts_screen.dart:31
- lib/components/user/user_profile/user_profile_assign_contact_widget.dart:23
- lib/components/user/user_profile/user_profile_country_widget.dart:20
- lib/components/user/user_settings_section/contact/user_settings_contact_view.dart:21
- lib/components/user/user_settings_section/contact/user_settings_import_options_widget.dart:21

---

## Environment

- saropa_lints version: 17.15.0
- Triggering project: a downstream Flutter app

---

## Resolution

Rule v7. A class matching only `settings`, `account` or `profile` is reported only when it or its paired State references sensitive content (obscure, password, token, card number and similar). All six triggering files checked syntactically: no diagnostic. Content built by child widgets in other files is not seen. Regression tests: `test/rules/code_quality/batch_fp_fixes_2026_12_04_test.dart`.
