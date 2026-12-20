import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh')
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'To Do'**
  String get appTitle;

  /// No description provided for @navToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get navToday;

  /// No description provided for @navTodos.
  ///
  /// In en, this message translates to:
  /// **'Todos'**
  String get navTodos;

  /// No description provided for @navPlugins.
  ///
  /// In en, this message translates to:
  /// **'Plugins'**
  String get navPlugins;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @todayGreeting.
  ///
  /// In en, this message translates to:
  /// **'Hello, today is {date}'**
  String todayGreeting(String date);

  /// No description provided for @todaySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Small steps, every single day.'**
  String get todaySubtitle;

  /// No description provided for @todayPlan.
  ///
  /// In en, this message translates to:
  /// **'Today\'s plan'**
  String get todayPlan;

  /// No description provided for @todayProgress.
  ///
  /// In en, this message translates to:
  /// **'Today\'s focus'**
  String get todayProgress;

  /// No description provided for @quickActions.
  ///
  /// In en, this message translates to:
  /// **'Quick actions'**
  String get quickActions;

  /// No description provided for @noTodos.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get noTodos;

  /// No description provided for @noTodosHint.
  ///
  /// In en, this message translates to:
  /// **'Add a task to get started.'**
  String get noTodosHint;

  /// No description provided for @addTodo.
  ///
  /// In en, this message translates to:
  /// **'New task'**
  String get addTodo;

  /// No description provided for @editTodo.
  ///
  /// In en, this message translates to:
  /// **'Edit task'**
  String get editTodo;

  /// No description provided for @deleteTodo.
  ///
  /// In en, this message translates to:
  /// **'Delete task'**
  String get deleteTodo;

  /// No description provided for @titleLabel.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get titleLabel;

  /// No description provided for @notesLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get notesLabel;

  /// No description provided for @categoryLabel.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get categoryLabel;

  /// No description provided for @priorityLabel.
  ///
  /// In en, this message translates to:
  /// **'Priority'**
  String get priorityLabel;

  /// No description provided for @dueLabel.
  ///
  /// In en, this message translates to:
  /// **'Due date'**
  String get dueLabel;

  /// No description provided for @estimateLabel.
  ///
  /// In en, this message translates to:
  /// **'Estimated minutes'**
  String get estimateLabel;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @all.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get all;

  /// No description provided for @categoryGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get categoryGeneral;

  /// No description provided for @priorityLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get priorityLow;

  /// No description provided for @priorityNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get priorityNormal;

  /// No description provided for @priorityHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get priorityHigh;

  /// No description provided for @logTime.
  ///
  /// In en, this message translates to:
  /// **'Log time'**
  String get logTime;

  /// No description provided for @minutesShort.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get minutesShort;

  /// No description provided for @hoursShort.
  ///
  /// In en, this message translates to:
  /// **'h'**
  String get hoursShort;

  /// No description provided for @weeklyGoal.
  ///
  /// In en, this message translates to:
  /// **'Weekly goal'**
  String get weeklyGoal;

  /// No description provided for @streakDays.
  ///
  /// In en, this message translates to:
  /// **'{days} day streak'**
  String streakDays(int days);

  /// No description provided for @totalMinutes.
  ///
  /// In en, this message translates to:
  /// **'Total logged'**
  String get totalMinutes;

  /// No description provided for @pluginsTitle.
  ///
  /// In en, this message translates to:
  /// **'Plugins'**
  String get pluginsTitle;

  /// No description provided for @installedTab.
  ///
  /// In en, this message translates to:
  /// **'Installed'**
  String get installedTab;

  /// No description provided for @marketTab.
  ///
  /// In en, this message translates to:
  /// **'Market'**
  String get marketTab;

  /// No description provided for @importPlugin.
  ///
  /// In en, this message translates to:
  /// **'Import file'**
  String get importPlugin;

  /// No description provided for @npmInstall.
  ///
  /// In en, this message translates to:
  /// **'npm-style install'**
  String get npmInstall;

  /// No description provided for @npmHint.
  ///
  /// In en, this message translates to:
  /// **'Package name or npm tarball URL'**
  String get npmHint;

  /// No description provided for @install.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get install;

  /// No description provided for @installing.
  ///
  /// In en, this message translates to:
  /// **'Installing…'**
  String get installing;

  /// No description provided for @uninstall.
  ///
  /// In en, this message translates to:
  /// **'Uninstall'**
  String get uninstall;

  /// No description provided for @enable.
  ///
  /// In en, this message translates to:
  /// **'Enable'**
  String get enable;

  /// No description provided for @disable.
  ///
  /// In en, this message translates to:
  /// **'Disable'**
  String get disable;

  /// No description provided for @pluginVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get pluginVersion;

  /// No description provided for @pluginEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get pluginEnabled;

  /// No description provided for @pluginDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get pluginDisabled;

  /// No description provided for @noInstalledPlugins.
  ///
  /// In en, this message translates to:
  /// **'No plugins installed'**
  String get noInstalledPlugins;

  /// No description provided for @installSuccess.
  ///
  /// In en, this message translates to:
  /// **'Plugin installed'**
  String get installSuccess;

  /// No description provided for @installFailure.
  ///
  /// In en, this message translates to:
  /// **'Could not install plugin'**
  String get installFailure;

  /// No description provided for @importHint.
  ///
  /// In en, this message translates to:
  /// **'Import a .js, .zip or .tgz plugin file.'**
  String get importHint;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @data.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get data;

  /// No description provided for @exportData.
  ///
  /// In en, this message translates to:
  /// **'Export data'**
  String get exportData;

  /// No description provided for @importData.
  ///
  /// In en, this message translates to:
  /// **'Import data'**
  String get importData;

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @aboutText.
  ///
  /// In en, this message translates to:
  /// **'To Do is an open-source, monochrome todo app with a plugin market. Install plugins to add features and tabs.'**
  String get aboutText;

  /// No description provided for @clearData.
  ///
  /// In en, this message translates to:
  /// **'Clear all data'**
  String get clearData;

  /// No description provided for @clearConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete all tasks and settings?'**
  String get clearConfirm;

  /// No description provided for @version.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get version;

  /// No description provided for @repository.
  ///
  /// In en, this message translates to:
  /// **'Repository'**
  String get repository;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get today;

  /// No description provided for @tomorrow.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get tomorrow;

  /// No description provided for @filter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get filter;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search tasks'**
  String get search;

  /// No description provided for @completed.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get completed;

  /// No description provided for @active.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get active;

  /// No description provided for @pluginCategory.
  ///
  /// In en, this message translates to:
  /// **'Plugin'**
  String get pluginCategory;

  /// No description provided for @contributionGoals.
  ///
  /// In en, this message translates to:
  /// **'Goals added'**
  String get contributionGoals;

  /// No description provided for @contributionActions.
  ///
  /// In en, this message translates to:
  /// **'Quick actions'**
  String get contributionActions;

  /// No description provided for @ohosPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'HarmonyOS NEXT: reserved'**
  String get ohosPlaceholder;

  /// No description provided for @ohosPlaceholderHint.
  ///
  /// In en, this message translates to:
  /// **'The Android build is the active target; HarmonyOS NEXT support is reserved.'**
  String get ohosPlaceholderHint;

  /// No description provided for @sessionLogged.
  ///
  /// In en, this message translates to:
  /// **'Time logged'**
  String get sessionLogged;

  /// No description provided for @selectCategory.
  ///
  /// In en, this message translates to:
  /// **'Select category'**
  String get selectCategory;

  /// No description provided for @noRecipe.
  ///
  /// In en, this message translates to:
  /// **'No extra configuration'**
  String get noRecipe;

  /// No description provided for @reset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get reset;

  /// No description provided for @noGoals.
  ///
  /// In en, this message translates to:
  /// **'No goals from this plugin'**
  String get noGoals;

  /// No description provided for @noGoalsHint.
  ///
  /// In en, this message translates to:
  /// **'Enable a plugin that contributes goals to see them here.'**
  String get noGoalsHint;

  /// No description provided for @enabledOnly.
  ///
  /// In en, this message translates to:
  /// **'Actions appear when a plugin is installed and enabled.'**
  String get enabledOnly;

  /// No description provided for @smartMyDay.
  ///
  /// In en, this message translates to:
  /// **'My Day'**
  String get smartMyDay;

  /// No description provided for @smartImportant.
  ///
  /// In en, this message translates to:
  /// **'Important'**
  String get smartImportant;

  /// No description provided for @smartPlanned.
  ///
  /// In en, this message translates to:
  /// **'Planned'**
  String get smartPlanned;

  /// No description provided for @smartTasks.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get smartTasks;

  /// No description provided for @smartLists.
  ///
  /// In en, this message translates to:
  /// **'Smart Lists'**
  String get smartLists;

  /// No description provided for @myDayEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Tasks added here also live in Tasks, so they leave My Day tomorrow.'**
  String get myDayEmptyHint;

  /// No description provided for @importantEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Star a task to see it here.'**
  String get importantEmptyHint;

  /// No description provided for @plannedEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Tasks with a due date or reminder appear here.'**
  String get plannedEmptyHint;

  /// No description provided for @tasksEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Tasks that aren\'t in any of your lists appear here.'**
  String get tasksEmptyHint;

  /// No description provided for @myLists.
  ///
  /// In en, this message translates to:
  /// **'My Lists'**
  String get myLists;

  /// No description provided for @newList.
  ///
  /// In en, this message translates to:
  /// **'New list'**
  String get newList;

  /// No description provided for @editList.
  ///
  /// In en, this message translates to:
  /// **'Edit list'**
  String get editList;

  /// No description provided for @listNameLabel.
  ///
  /// In en, this message translates to:
  /// **'List name'**
  String get listNameLabel;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @duplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get duplicate;

  /// No description provided for @deleteList.
  ///
  /// In en, this message translates to:
  /// **'Delete list'**
  String get deleteList;

  /// No description provided for @deleteListConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this list? Its tasks will be moved to Tasks.'**
  String get deleteListConfirm;

  /// No description provided for @inbox.
  ///
  /// In en, this message translates to:
  /// **'Inbox'**
  String get inbox;

  /// No description provided for @listColor.
  ///
  /// In en, this message translates to:
  /// **'Accent'**
  String get listColor;

  /// No description provided for @tasksCount.
  ///
  /// In en, this message translates to:
  /// **'{count} tasks'**
  String tasksCount(int count);

  /// No description provided for @markImportant.
  ///
  /// In en, this message translates to:
  /// **'Mark important'**
  String get markImportant;

  /// No description provided for @unmarkImportant.
  ///
  /// In en, this message translates to:
  /// **'Remove importance'**
  String get unmarkImportant;

  /// No description provided for @addToMyDay.
  ///
  /// In en, this message translates to:
  /// **'Add to My Day'**
  String get addToMyDay;

  /// No description provided for @removeFromMyDay.
  ///
  /// In en, this message translates to:
  /// **'Remove from My Day'**
  String get removeFromMyDay;

  /// No description provided for @reminderLabel.
  ///
  /// In en, this message translates to:
  /// **'Reminder'**
  String get reminderLabel;

  /// No description provided for @setReminder.
  ///
  /// In en, this message translates to:
  /// **'Set reminder'**
  String get setReminder;

  /// No description provided for @repeatLabel.
  ///
  /// In en, this message translates to:
  /// **'Repeat'**
  String get repeatLabel;

  /// No description provided for @repeatNever.
  ///
  /// In en, this message translates to:
  /// **'Does not repeat'**
  String get repeatNever;

  /// No description provided for @repeatDaily.
  ///
  /// In en, this message translates to:
  /// **'Every day'**
  String get repeatDaily;

  /// No description provided for @repeatWeekdays.
  ///
  /// In en, this message translates to:
  /// **'Every weekday'**
  String get repeatWeekdays;

  /// No description provided for @repeatWeekly.
  ///
  /// In en, this message translates to:
  /// **'Every week'**
  String get repeatWeekly;

  /// No description provided for @repeatMonthly.
  ///
  /// In en, this message translates to:
  /// **'Every month'**
  String get repeatMonthly;

  /// No description provided for @repeatYearly.
  ///
  /// In en, this message translates to:
  /// **'Every year'**
  String get repeatYearly;

  /// No description provided for @repeatCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get repeatCustom;

  /// No description provided for @repeatCustomDays.
  ///
  /// In en, this message translates to:
  /// **'Repeat on days'**
  String get repeatCustomDays;

  /// No description provided for @everyN.
  ///
  /// In en, this message translates to:
  /// **'Every {n}'**
  String everyN(int n);

  /// No description provided for @stepLabel.
  ///
  /// In en, this message translates to:
  /// **'Steps'**
  String get stepLabel;

  /// No description provided for @addStep.
  ///
  /// In en, this message translates to:
  /// **'Add step'**
  String get addStep;

  /// No description provided for @stepHint.
  ///
  /// In en, this message translates to:
  /// **'New step'**
  String get stepHint;

  /// No description provided for @listLabel.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get listLabel;

  /// No description provided for @dueDateTime.
  ///
  /// In en, this message translates to:
  /// **'Due date & time'**
  String get dueDateTime;

  /// No description provided for @noDue.
  ///
  /// In en, this message translates to:
  /// **'No due date'**
  String get noDue;

  /// No description provided for @overdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get overdue;

  /// No description provided for @todayShort.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get todayShort;

  /// No description provided for @tomorrowShort.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get tomorrowShort;

  /// No description provided for @nextWeek.
  ///
  /// In en, this message translates to:
  /// **'Next week'**
  String get nextWeek;

  /// No description provided for @pickDate.
  ///
  /// In en, this message translates to:
  /// **'Pick date'**
  String get pickDate;

  /// No description provided for @pickTime.
  ///
  /// In en, this message translates to:
  /// **'Pick time'**
  String get pickTime;

  /// No description provided for @clearDate.
  ///
  /// In en, this message translates to:
  /// **'Clear date'**
  String get clearDate;

  /// No description provided for @sortBy.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get sortBy;

  /// No description provided for @sortImportance.
  ///
  /// In en, this message translates to:
  /// **'Importance'**
  String get sortImportance;

  /// No description provided for @sortDueDate.
  ///
  /// In en, this message translates to:
  /// **'Due date'**
  String get sortDueDate;

  /// No description provided for @sortTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get sortTitle;

  /// No description provided for @sortCreated.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get sortCreated;

  /// No description provided for @groupBy.
  ///
  /// In en, this message translates to:
  /// **'Group by'**
  String get groupBy;

  /// No description provided for @groupNone.
  ///
  /// In en, this message translates to:
  /// **'No grouping'**
  String get groupNone;

  /// No description provided for @showCompleted.
  ///
  /// In en, this message translates to:
  /// **'Show completed'**
  String get showCompleted;

  /// No description provided for @hideCompleted.
  ///
  /// In en, this message translates to:
  /// **'Hide completed'**
  String get hideCompleted;

  /// No description provided for @settingsGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsGeneral;

  /// No description provided for @settingsSmartLists.
  ///
  /// In en, this message translates to:
  /// **'Smart lists'**
  String get settingsSmartLists;

  /// No description provided for @settingsNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get settingsNotifications;

  /// No description provided for @confirmBeforeDelete.
  ///
  /// In en, this message translates to:
  /// **'Confirm before deleting'**
  String get confirmBeforeDelete;

  /// No description provided for @weekStartsOn.
  ///
  /// In en, this message translates to:
  /// **'First day of week'**
  String get weekStartsOn;

  /// No description provided for @weekMonday.
  ///
  /// In en, this message translates to:
  /// **'Monday'**
  String get weekMonday;

  /// No description provided for @weekSunday.
  ///
  /// In en, this message translates to:
  /// **'Sunday'**
  String get weekSunday;

  /// No description provided for @showEmptySmartLists.
  ///
  /// In en, this message translates to:
  /// **'Show empty smart lists'**
  String get showEmptySmartLists;

  /// No description provided for @notificationsEnabled.
  ///
  /// In en, this message translates to:
  /// **'Task reminders'**
  String get notificationsEnabled;

  /// No description provided for @allDone.
  ///
  /// In en, this message translates to:
  /// **'All done'**
  String get allDone;

  /// No description provided for @allDoneHint.
  ///
  /// In en, this message translates to:
  /// **'Nothing left here. Enjoy the calm.'**
  String get allDoneHint;

  /// No description provided for @stepProgress.
  ///
  /// In en, this message translates to:
  /// **'{done}/{total} steps'**
  String stepProgress(int done, int total);

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @builtin.
  ///
  /// In en, this message translates to:
  /// **'Built-in'**
  String get builtin;

  /// No description provided for @builtinNoUninstall.
  ///
  /// In en, this message translates to:
  /// **'Built-in plugins cannot be uninstalled'**
  String get builtinNoUninstall;

  /// No description provided for @contributionCards.
  ///
  /// In en, this message translates to:
  /// **'home cards'**
  String get contributionCards;

  /// No description provided for @newGroup.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get newGroup;

  /// No description provided for @createGroupSoon.
  ///
  /// In en, this message translates to:
  /// **'Groups are coming soon'**
  String get createGroupSoon;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search tasks'**
  String get searchHint;

  /// No description provided for @cardFocus.
  ///
  /// In en, this message translates to:
  /// **'Today\'s focus'**
  String get cardFocus;

  /// No description provided for @cardStreak.
  ///
  /// In en, this message translates to:
  /// **'{days} day streak'**
  String cardStreak(int days);

  /// No description provided for @cardLoadFailure.
  ///
  /// In en, this message translates to:
  /// **'Statistics unavailable'**
  String get cardLoadFailure;

  /// No description provided for @boardTitle.
  ///
  /// In en, this message translates to:
  /// **'Board'**
  String get boardTitle;

  /// No description provided for @boardToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get boardToday;

  /// No description provided for @boardUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get boardUpcoming;

  /// No description provided for @boardDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get boardDone;

  /// No description provided for @boardEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing here'**
  String get boardEmpty;

  /// No description provided for @streakShort.
  ///
  /// In en, this message translates to:
  /// **'{days}d'**
  String streakShort(int days);

  /// No description provided for @goalTasksDone.
  ///
  /// In en, this message translates to:
  /// **'{done}/{total} done'**
  String goalTasksDone(int done, int total);

  /// No description provided for @noQuickActions.
  ///
  /// In en, this message translates to:
  /// **'No quick actions available'**
  String get noQuickActions;

  /// No description provided for @timelineTitle.
  ///
  /// In en, this message translates to:
  /// **'Today\'s timeline'**
  String get timelineTitle;

  /// No description provided for @timelineEmpty.
  ///
  /// In en, this message translates to:
  /// **'No time logged yet today'**
  String get timelineEmpty;

  /// No description provided for @timelineNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get timelineNow;

  /// No description provided for @timelineNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get timelineNext;

  /// No description provided for @timelineTasks.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get timelineTasks;

  /// No description provided for @calendarTitle.
  ///
  /// In en, this message translates to:
  /// **'Achievement calendar'**
  String get calendarTitle;

  /// No description provided for @achievedSummary.
  ///
  /// In en, this message translates to:
  /// **'{achieved}/{tracked} days achieved'**
  String achievedSummary(int achieved, int tracked);

  /// No description provided for @logSpan.
  ///
  /// In en, this message translates to:
  /// **'Log a time span'**
  String get logSpan;

  /// No description provided for @spanStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get spanStart;

  /// No description provided for @spanEnd.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get spanEnd;

  /// No description provided for @spanNote.
  ///
  /// In en, this message translates to:
  /// **'What was done (optional)'**
  String get spanNote;

  /// No description provided for @spanEndBeforeStart.
  ///
  /// In en, this message translates to:
  /// **'End must be after start'**
  String get spanEndBeforeStart;

  /// No description provided for @spanSaved.
  ///
  /// In en, this message translates to:
  /// **'Logged'**
  String get spanSaved;

  /// No description provided for @deleteSpan.
  ///
  /// In en, this message translates to:
  /// **'Delete this entry'**
  String get deleteSpan;

  /// No description provided for @monthJanuary.
  ///
  /// In en, this message translates to:
  /// **'January'**
  String get monthJanuary;

  /// No description provided for @monthFebruary.
  ///
  /// In en, this message translates to:
  /// **'February'**
  String get monthFebruary;

  /// No description provided for @monthMarch.
  ///
  /// In en, this message translates to:
  /// **'March'**
  String get monthMarch;

  /// No description provided for @monthApril.
  ///
  /// In en, this message translates to:
  /// **'April'**
  String get monthApril;

  /// No description provided for @monthMay.
  ///
  /// In en, this message translates to:
  /// **'May'**
  String get monthMay;

  /// No description provided for @monthJune.
  ///
  /// In en, this message translates to:
  /// **'June'**
  String get monthJune;

  /// No description provided for @monthJuly.
  ///
  /// In en, this message translates to:
  /// **'July'**
  String get monthJuly;

  /// No description provided for @monthAugust.
  ///
  /// In en, this message translates to:
  /// **'August'**
  String get monthAugust;

  /// No description provided for @monthSeptember.
  ///
  /// In en, this message translates to:
  /// **'September'**
  String get monthSeptember;

  /// No description provided for @monthOctober.
  ///
  /// In en, this message translates to:
  /// **'October'**
  String get monthOctober;

  /// No description provided for @monthNovember.
  ///
  /// In en, this message translates to:
  /// **'November'**
  String get monthNovember;

  /// No description provided for @monthDecember.
  ///
  /// In en, this message translates to:
  /// **'December'**
  String get monthDecember;

  /// No description provided for @networkModule.
  ///
  /// In en, this message translates to:
  /// **'Network Module'**
  String get networkModule;

  /// No description provided for @networkAllowList.
  ///
  /// In en, this message translates to:
  /// **'Domain allow-list'**
  String get networkAllowList;

  /// No description provided for @networkAllowListHint.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to allow all HTTPS hosts; once set, only the listed hosts and their subdomains are allowed.'**
  String get networkAllowListHint;

  /// No description provided for @networkAddHost.
  ///
  /// In en, this message translates to:
  /// **'Add host'**
  String get networkAddHost;

  /// No description provided for @networkHostHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. api.example.com'**
  String get networkHostHint;

  /// No description provided for @networkNoHosts.
  ///
  /// In en, this message translates to:
  /// **'No allow-list (all HTTPS hosts allowed)'**
  String get networkNoHosts;

  /// No description provided for @networkInvalidHost.
  ///
  /// In en, this message translates to:
  /// **'Invalid host'**
  String get networkInvalidHost;

  /// No description provided for @networkRemoveHost.
  ///
  /// In en, this message translates to:
  /// **'Remove host'**
  String get networkRemoveHost;

  /// No description provided for @networkHostAdded.
  ///
  /// In en, this message translates to:
  /// **'Host added'**
  String get networkHostAdded;

  /// No description provided for @networkHostDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Host is already in the allow-list'**
  String get networkHostDuplicate;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @addItem.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get addItem;

  /// No description provided for @habitsTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily habits'**
  String get habitsTitle;

  /// No description provided for @habitsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No habits scheduled today'**
  String get habitsEmpty;

  /// No description provided for @scheduleTitle.
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get scheduleTitle;

  /// No description provided for @scheduleEmpty.
  ///
  /// In en, this message translates to:
  /// **'No upcoming events'**
  String get scheduleEmpty;

  /// No description provided for @fieldRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get fieldRequired;

  /// No description provided for @formInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check the form'**
  String get formInvalid;

  /// No description provided for @storageTitle.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get storageTitle;

  /// No description provided for @storageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Budget shared by installed plugins'**
  String get storageSubtitle;

  /// No description provided for @storageUsedOf.
  ///
  /// In en, this message translates to:
  /// **'Used {used} / {total} MB'**
  String storageUsedOf(String used, String total);

  /// No description provided for @storageFree.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get storageFree;

  /// No description provided for @storageSegmentHint.
  ///
  /// In en, this message translates to:
  /// **'Each segment is a plugin'**
  String get storageSegmentHint;

  /// No description provided for @storageSortBy.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get storageSortBy;

  /// No description provided for @storageSortSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get storageSortSize;

  /// No description provided for @storageSortLastUsed.
  ///
  /// In en, this message translates to:
  /// **'Last used'**
  String get storageSortLastUsed;

  /// No description provided for @storageLastUsed.
  ///
  /// In en, this message translates to:
  /// **'Last used'**
  String get storageLastUsed;

  /// No description provided for @storageNeverUsed.
  ///
  /// In en, this message translates to:
  /// **'Never used'**
  String get storageNeverUsed;

  /// No description provided for @storageNoPlugins.
  ///
  /// In en, this message translates to:
  /// **'No installed plugins'**
  String get storageNoPlugins;

  /// No description provided for @storageNoPluginsHint.
  ///
  /// In en, this message translates to:
  /// **'Install a plugin to allocate part of the 500MB budget.'**
  String get storageNoPluginsHint;

  /// No description provided for @storageDetailTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get storageDetailTotal;

  /// No description provided for @storageDetailPlugin.
  ///
  /// In en, this message translates to:
  /// **'Plugin'**
  String get storageDetailPlugin;

  /// No description provided for @storageDetailData.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get storageDetailData;

  /// No description provided for @storageDetailCache.
  ///
  /// In en, this message translates to:
  /// **'Cache'**
  String get storageDetailCache;

  /// No description provided for @storageClearCache.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get storageClearCache;

  /// No description provided for @storageCacheCleared.
  ///
  /// In en, this message translates to:
  /// **'Cache cleared'**
  String get storageCacheCleared;

  /// No description provided for @storageQuota.
  ///
  /// In en, this message translates to:
  /// **'Quota'**
  String get storageQuota;

  /// No description provided for @storageQuotaAdjust.
  ///
  /// In en, this message translates to:
  /// **'Adjust quota'**
  String get storageQuotaAdjust;

  /// No description provided for @storageQuotaHint.
  ///
  /// In en, this message translates to:
  /// **'Equal share is {share} MB. The sum across all plugins cannot exceed 500 MB.'**
  String storageQuotaHint(String share);

  /// No description provided for @storageQuotaSaved.
  ///
  /// In en, this message translates to:
  /// **'Quota saved'**
  String get storageQuotaSaved;

  /// No description provided for @storageQuotaRejected.
  ///
  /// In en, this message translates to:
  /// **'Cannot exceed 500 MB total'**
  String get storageQuotaRejected;

  /// No description provided for @storageTotalLimit.
  ///
  /// In en, this message translates to:
  /// **'Total limit'**
  String get storageTotalLimit;

  /// No description provided for @storageDefaultQuota.
  ///
  /// In en, this message translates to:
  /// **'Default per plugin'**
  String get storageDefaultQuota;

  /// No description provided for @storagePluginDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get storagePluginDisabled;

  /// No description provided for @storageMB.
  ///
  /// In en, this message translates to:
  /// **'MB'**
  String get storageMB;

  /// No description provided for @jobCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Job complete'**
  String get jobCompleteTitle;

  /// No description provided for @jobFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Job failed'**
  String get jobFailedTitle;

  /// No description provided for @jobStepsProgress.
  ///
  /// In en, this message translates to:
  /// **'{done}/{total} steps'**
  String jobStepsProgress(String done, String total);

  /// No description provided for @secretStoreUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Secure storage unavailable'**
  String get secretStoreUnavailableTitle;

  /// No description provided for @secretStoreUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'This platform has no keystore, so the credential was not saved.'**
  String get secretStoreUnavailableBody;

  /// No description provided for @storageLastUsedNow.
  ///
  /// In en, this message translates to:
  /// **'Last used: now'**
  String get storageLastUsedNow;

  /// No description provided for @storageLastUsedMinutes.
  ///
  /// In en, this message translates to:
  /// **'Last used: {minutes}m ago'**
  String storageLastUsedMinutes(String minutes);

  /// No description provided for @storageLastUsedHours.
  ///
  /// In en, this message translates to:
  /// **'Last used: {hours}h ago'**
  String storageLastUsedHours(String hours);

  /// No description provided for @storageLastUsedDays.
  ///
  /// In en, this message translates to:
  /// **'Last used: {days}d ago'**
  String storageLastUsedDays(String days);

  /// Tooltip for the button that opens a plugin tab's own section sidebar
  ///
  /// In en, this message translates to:
  /// **'Open section menu'**
  String get tabSidebarOpen;

  /// Default header for a generic card badges block; a plugin may override it in its payload
  ///
  /// In en, this message translates to:
  /// **'My badges'**
  String get badgesTitle;

  /// No description provided for @badgesCount.
  ///
  /// In en, this message translates to:
  /// **'Unlocked {count}'**
  String badgesCount(int count);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
