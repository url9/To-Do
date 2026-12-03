---
description: Monochrome theme and bilingual localization rules. Applies to lib/** and l10n ARB files.
alwaysApply: false
paths: lib/**/*.dart,lib/l10n/*.arb
---

# Theme and i18n rules

## Monochrome only

- All colors are derived from `Theme.of(context).colorScheme` produced by
  `AppTheme.build`. Black, white and grey shades only.
- Never introduce a chromatic color, even for errors or success states. Use
  weight, borders, icons and opacity to convey state.
- Both `ThemeData.light` and `ThemeData.dark` variants must be verified.

## Localization

- Every user-facing string exists in both `lib/l10n/app_en.arb` and
  `lib/l10n/app_zh.arb` with identical keys.
- Use `AppLocalizations.of(context)` in widgets. Never concatenate English
  words into UI text.
- Plugin display names and hints use `LocalizedText` with both `en` and `zh`.
- When adding a key, update both ARB files in the same commit.
