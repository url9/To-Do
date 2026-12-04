# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.0] - 2026-12-04

### Added

- Smart lists: My Day, Important, Planned, All Tasks and Completed, shown in a
  navigation drawer alongside custom lists.
- Custom lists with create / rename / duplicate / delete and monochrome accents;
  deleting a list moves its tasks to Inbox.
- Rich task fields: importance star, My Day flag, due date with time, reminder,
  recurrence rules (daily / weekdays / weekly / monthly / yearly / custom) and
  subtask steps. Recurring tasks spawn the next occurrence on completion.
- Task list search, sorting (importance / due date / title / created) and
  grouping (list / priority).
- Settings for confirm-before-delete, first day of week, empty smart-list
  visibility and task reminders.

## [0.1.2] - 2026-12-04

### Fixed

- Plugin goals now advance with logged time. A task created by a plugin quick
  action keeps the plugin's category, so the plugin tab reports real progress
  instead of always showing zero.
- The plugin tab gained a log-time button that records minutes straight into
  the owning plugin's category.

## [0.1.1] - 2026-12-03

### Fixed

- Align the Kotlin `MainActivity` package with the Gradle `namespace` and
  `applicationId` (`com.url9.todos`). The mismatch made the release build
  drop the launcher activity during R8 shrinking, so the app crashed on
  startup with `ActivityNotFoundException`.
- Declare the `INTERNET` permission in the main manifest so the plugin market
  can install plugins from the npm registry in release builds.

## [0.1.0] - 2026-12-03

### Added

- Monochrome general todo app with system, light and dark themes.
- Simplified Chinese and English localization.
- General todo list with priorities, due dates, search and time logging.
- Local persistence and data export / import.
- Plugin market with file import and npm-style install.
- Node-compatible in-app plugin runtime; plugins may contribute tabs, goals and quick actions.
- Android build configuration with Tencent Cloud Gradle mirrors.
- HarmonyOS NEXT placeholder and semantic versioning convention.
