---
description: Commit, Dart strictness and function-size rules for To Do. Always applied.
alwaysApply: true
---

# Engineering standards

## Commits

- Conventional Commits only. `feat:`, `fix:`, `docs:`, `refactor:`, `test:`,
  `chore:`, `build:`, `ci:`, `perf:`, `style:`, `revert:`.
- One logical change per commit. Do not mix refactors with features.
- Never amend or rewrite the historical root commit of the remote repository.

## Dart style

- `flutter analyze` must pass with zero warnings and zero infos.
- Avoid implicit `dynamic`; annotate map values and JSON casts explicitly.
- Prefer `switch` expressions for enum-to-key mappings.
- Keep a function under 50 lines; split parsing and UI building helpers.
- Use `context.watch` only in `build`, `context.read` in callbacks.

## Forbidden patterns

- Hard-coded UI strings outside `lib/l10n/*.arb`.
- `Colors.*` outside `lib/theme/app_theme.dart`.
- `flutter build apk --no-pub` (see `build-environment.md`).
- Publishing custom plugins to npm; they stay as files in the To-Do-plugins repository.
