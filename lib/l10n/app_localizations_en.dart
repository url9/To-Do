// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'To Do';

  @override
  String get navToday => 'Today';

  @override
  String get navTodos => 'Todos';

  @override
  String get navPlugins => 'Plugins';

  @override
  String get navSettings => 'Settings';

  @override
  String todayGreeting(String date) {
    return 'Hello, today is $date';
  }

  @override
  String get todaySubtitle => 'Small steps, every single day.';

  @override
  String get todayPlan => 'Today\'s plan';

  @override
  String get todayProgress => 'Today\'s focus';

  @override
  String get quickActions => 'Quick actions';

  @override
  String get noTodos => 'Nothing here yet';

  @override
  String get noTodosHint => 'Add a task to get started.';

  @override
  String get addTodo => 'New task';

  @override
  String get editTodo => 'Edit task';

  @override
  String get deleteTodo => 'Delete task';

  @override
  String get titleLabel => 'Title';

  @override
  String get notesLabel => 'Notes';

  @override
  String get categoryLabel => 'Category';

  @override
  String get priorityLabel => 'Priority';

  @override
  String get dueLabel => 'Due date';

  @override
  String get estimateLabel => 'Estimated minutes';

  @override
  String get save => 'Save';

  @override
  String get cancel => 'Cancel';

  @override
  String get delete => 'Delete';

  @override
  String get done => 'Done';

  @override
  String get all => 'All';

  @override
  String get categoryGeneral => 'General';

  @override
  String get priorityLow => 'Low';

  @override
  String get priorityNormal => 'Normal';

  @override
  String get priorityHigh => 'High';

  @override
  String get logTime => 'Log time';

  @override
  String get minutesShort => 'min';

  @override
  String get hoursShort => 'h';

  @override
  String get weeklyGoal => 'Weekly goal';

  @override
  String streakDays(int days) {
    return '$days day streak';
  }

  @override
  String get totalMinutes => 'Total logged';

  @override
  String get pluginsTitle => 'Plugins';

  @override
  String get installedTab => 'Installed';

  @override
  String get marketTab => 'Market';

  @override
  String get importPlugin => 'Import file';

  @override
  String get npmInstall => 'npm-style install';

  @override
  String get npmHint => 'Package name or npm tarball URL';

  @override
  String get install => 'Install';

  @override
  String get installing => 'Installing…';

  @override
  String get uninstall => 'Uninstall';

  @override
  String get enable => 'Enable';

  @override
  String get disable => 'Disable';

  @override
  String get pluginVersion => 'Version';

  @override
  String get pluginEnabled => 'Enabled';

  @override
  String get pluginDisabled => 'Disabled';

  @override
  String get noInstalledPlugins => 'No plugins installed';

  @override
  String get installSuccess => 'Plugin installed';

  @override
  String get installFailure => 'Could not install plugin';

  @override
  String get importHint => 'Import a .js, .zip or .tgz plugin file.';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get appearance => 'Appearance';

  @override
  String get themeSystem => 'System';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get language => 'Language';

  @override
  String get data => 'Data';

  @override
  String get exportData => 'Export data';

  @override
  String get importData => 'Import data';

  @override
  String get about => 'About';

  @override
  String get aboutText =>
      'To Do is an open-source, monochrome todo app with a plugin market. Install plugins to add features and tabs.';

  @override
  String get clearData => 'Clear all data';

  @override
  String get clearConfirm => 'Delete all tasks and settings?';

  @override
  String get version => 'Version';

  @override
  String get repository => 'Repository';

  @override
  String get ok => 'OK';

  @override
  String get today => 'Today';

  @override
  String get tomorrow => 'Tomorrow';

  @override
  String get filter => 'Filter';

  @override
  String get search => 'Search tasks';

  @override
  String get completed => 'Completed';

  @override
  String get active => 'Active';

  @override
  String get pluginCategory => 'Plugin';

  @override
  String get contributionGoals => 'Goals added';

  @override
  String get contributionActions => 'Quick actions';

  @override
  String get ohosPlaceholder => 'HarmonyOS NEXT: reserved';

  @override
  String get ohosPlaceholderHint =>
      'The Android build is the active target; HarmonyOS NEXT support is reserved.';

  @override
  String get sessionLogged => 'Time logged';

  @override
  String get selectCategory => 'Select category';

  @override
  String get noRecipe => 'No extra configuration';

  @override
  String get reset => 'Reset';

  @override
  String get noGoals => 'No goals from this plugin';

  @override
  String get noGoalsHint =>
      'Enable a plugin that contributes goals to see them here.';

  @override
  String get enabledOnly =>
      'Actions appear when a plugin is installed and enabled.';

  @override
  String get smartMyDay => 'My Day';

  @override
  String get smartImportant => 'Important';

  @override
  String get smartPlanned => 'Planned';

  @override
  String get smartTasks => 'Tasks';

  @override
  String get smartLists => 'Smart Lists';

  @override
  String get myDayEmptyHint =>
      'Tasks added here also live in Tasks, so they leave My Day tomorrow.';

  @override
  String get importantEmptyHint => 'Star a task to see it here.';

  @override
  String get plannedEmptyHint =>
      'Tasks with a due date or reminder appear here.';

  @override
  String get tasksEmptyHint =>
      'Tasks that aren\'t in any of your lists appear here.';

  @override
  String get myLists => 'My Lists';

  @override
  String get newList => 'New list';

  @override
  String get editList => 'Edit list';

  @override
  String get listNameLabel => 'List name';

  @override
  String get create => 'Create';

  @override
  String get rename => 'Rename';

  @override
  String get duplicate => 'Duplicate';

  @override
  String get deleteList => 'Delete list';

  @override
  String get deleteListConfirm =>
      'Delete this list? Its tasks will be moved to Tasks.';

  @override
  String get inbox => 'Inbox';

  @override
  String get listColor => 'Accent';

  @override
  String tasksCount(int count) {
    return '$count tasks';
  }

  @override
  String get markImportant => 'Mark important';

  @override
  String get unmarkImportant => 'Remove importance';

  @override
  String get addToMyDay => 'Add to My Day';

  @override
  String get removeFromMyDay => 'Remove from My Day';

  @override
  String get reminderLabel => 'Reminder';

  @override
  String get setReminder => 'Set reminder';

  @override
  String get repeatLabel => 'Repeat';

  @override
  String get repeatNever => 'Does not repeat';

  @override
  String get repeatDaily => 'Every day';

  @override
  String get repeatWeekdays => 'Every weekday';

  @override
  String get repeatWeekly => 'Every week';

  @override
  String get repeatMonthly => 'Every month';

  @override
  String get repeatYearly => 'Every year';

  @override
  String get repeatCustom => 'Custom';

  @override
  String get repeatCustomDays => 'Repeat on days';

  @override
  String everyN(int n) {
    return 'Every $n';
  }

  @override
  String get stepLabel => 'Steps';

  @override
  String get addStep => 'Add step';

  @override
  String get stepHint => 'New step';

  @override
  String get listLabel => 'List';

  @override
  String get dueDateTime => 'Due date & time';

  @override
  String get noDue => 'No due date';

  @override
  String get overdue => 'Overdue';

  @override
  String get todayShort => 'Today';

  @override
  String get tomorrowShort => 'Tomorrow';

  @override
  String get nextWeek => 'Next week';

  @override
  String get pickDate => 'Pick date';

  @override
  String get pickTime => 'Pick time';

  @override
  String get clearDate => 'Clear date';

  @override
  String get sortBy => 'Sort by';

  @override
  String get sortImportance => 'Importance';

  @override
  String get sortDueDate => 'Due date';

  @override
  String get sortTitle => 'Title';

  @override
  String get sortCreated => 'Created';

  @override
  String get groupBy => 'Group by';

  @override
  String get groupNone => 'No grouping';

  @override
  String get showCompleted => 'Show completed';

  @override
  String get hideCompleted => 'Hide completed';

  @override
  String get settingsGeneral => 'General';

  @override
  String get settingsSmartLists => 'Smart lists';

  @override
  String get settingsNotifications => 'Notifications';

  @override
  String get confirmBeforeDelete => 'Confirm before deleting';

  @override
  String get weekStartsOn => 'First day of week';

  @override
  String get weekMonday => 'Monday';

  @override
  String get weekSunday => 'Sunday';

  @override
  String get showEmptySmartLists => 'Show empty smart lists';

  @override
  String get notificationsEnabled => 'Task reminders';

  @override
  String get allDone => 'All done';

  @override
  String get allDoneHint => 'Nothing left here. Enjoy the calm.';

  @override
  String stepProgress(int done, int total) {
    return '$done/$total steps';
  }

  @override
  String get navHome => 'Home';

  @override
  String get builtin => 'Built-in';

  @override
  String get builtinNoUninstall => 'Built-in plugins cannot be uninstalled';

  @override
  String get contributionCards => 'home cards';

  @override
  String get newGroup => 'New group';

  @override
  String get createGroupSoon => 'Groups are coming soon';

  @override
  String get back => 'Back';

  @override
  String get searchHint => 'Search tasks';

  @override
  String get cardFocus => 'Today\'s focus';

  @override
  String cardStreak(int days) {
    return '$days day streak';
  }

  @override
  String get cardLoadFailure => 'Statistics unavailable';

  @override
  String get boardTitle => 'Board';

  @override
  String get boardToday => 'Today';

  @override
  String get boardUpcoming => 'Upcoming';

  @override
  String get boardDone => 'Done';

  @override
  String get boardEmpty => 'Nothing here';

  @override
  String streakShort(int days) {
    return '${days}d';
  }

  @override
  String goalTasksDone(int done, int total) {
    return '$done/$total done';
  }

  @override
  String get noQuickActions => 'No quick actions available';

  @override
  String get timelineTitle => 'Today\'s timeline';

  @override
  String get timelineEmpty => 'No time logged yet today';

  @override
  String get timelineNow => 'Now';

  @override
  String get timelineNext => 'Next';

  @override
  String get timelineTasks => 'Tasks';

  @override
  String get calendarTitle => 'Achievement calendar';

  @override
  String achievedSummary(int achieved, int tracked) {
    return '$achieved/$tracked days achieved';
  }

  @override
  String get logSpan => 'Log a time span';

  @override
  String get spanStart => 'Start';

  @override
  String get spanEnd => 'End';

  @override
  String get spanNote => 'What was done (optional)';

  @override
  String get spanEndBeforeStart => 'End must be after start';

  @override
  String get spanSaved => 'Logged';

  @override
  String get deleteSpan => 'Delete this entry';

  @override
  String get monthJanuary => 'January';

  @override
  String get monthFebruary => 'February';

  @override
  String get monthMarch => 'March';

  @override
  String get monthApril => 'April';

  @override
  String get monthMay => 'May';

  @override
  String get monthJune => 'June';

  @override
  String get monthJuly => 'July';

  @override
  String get monthAugust => 'August';

  @override
  String get monthSeptember => 'September';

  @override
  String get monthOctober => 'October';

  @override
  String get monthNovember => 'November';

  @override
  String get monthDecember => 'December';

  @override
  String get networkModule => 'Network Module';

  @override
  String get networkAllowList => 'Domain allow-list';

  @override
  String get networkAllowListHint =>
      'Leave empty to allow all HTTPS hosts; once set, only the listed hosts and their subdomains are allowed.';

  @override
  String get networkAddHost => 'Add host';

  @override
  String get networkHostHint => 'e.g. api.example.com';

  @override
  String get networkNoHosts => 'No allow-list (all HTTPS hosts allowed)';

  @override
  String get networkInvalidHost => 'Invalid host';

  @override
  String get networkRemoveHost => 'Remove host';

  @override
  String get networkHostAdded => 'Host added';

  @override
  String get networkHostDuplicate => 'Host is already in the allow-list';

  @override
  String get edit => 'Edit';

  @override
  String get addItem => 'New';

  @override
  String get habitsTitle => 'Daily habits';

  @override
  String get habitsEmpty => 'No habits scheduled today';

  @override
  String get scheduleTitle => 'Schedule';

  @override
  String get scheduleEmpty => 'No upcoming events';

  @override
  String get fieldRequired => 'Required';

  @override
  String get formInvalid => 'Check the form';

  @override
  String get storageTitle => 'Storage';

  @override
  String get storageSubtitle => 'Budget shared by installed plugins';

  @override
  String storageUsedOf(String used, String total) {
    return 'Used $used / $total MB';
  }

  @override
  String get storageFree => 'Available';

  @override
  String get storageSegmentHint => 'Each segment is a plugin';

  @override
  String get storageSortBy => 'Sort by';

  @override
  String get storageSortSize => 'Size';

  @override
  String get storageSortLastUsed => 'Last used';

  @override
  String get storageLastUsed => 'Last used';

  @override
  String get storageNeverUsed => 'Never used';

  @override
  String get storageNoPlugins => 'No installed plugins';

  @override
  String get storageNoPluginsHint =>
      'Install a plugin to allocate part of the 500MB budget.';

  @override
  String get storageDetailTotal => 'Total';

  @override
  String get storageDetailPlugin => 'Plugin';

  @override
  String get storageDetailData => 'Data';

  @override
  String get storageDetailCache => 'Cache';

  @override
  String get storageClearCache => 'Clear cache';

  @override
  String get storageCacheCleared => 'Cache cleared';

  @override
  String get storageQuota => 'Quota';

  @override
  String get storageQuotaAdjust => 'Adjust quota';

  @override
  String storageQuotaHint(String share) {
    return 'Equal share is $share MB. The sum across all plugins cannot exceed 500 MB.';
  }

  @override
  String get storageQuotaSaved => 'Quota saved';

  @override
  String get storageQuotaRejected => 'Cannot exceed 500 MB total';

  @override
  String get storageTotalLimit => 'Total limit';

  @override
  String get storageDefaultQuota => 'Default per plugin';

  @override
  String get storagePluginDisabled => 'Disabled';

  @override
  String get storageMB => 'MB';

  @override
  String get jobCompleteTitle => 'Job complete';

  @override
  String get jobFailedTitle => 'Job failed';

  @override
  String jobStepsProgress(String done, String total) {
    return '$done/$total steps';
  }

  @override
  String get secretStoreUnavailableTitle => 'Secure storage unavailable';

  @override
  String get secretStoreUnavailableBody =>
      'This platform has no keystore, so the credential was not saved.';

  @override
  String get storageLastUsedNow => 'Last used: now';

  @override
  String storageLastUsedMinutes(String minutes) {
    return 'Last used: ${minutes}m ago';
  }

  @override
  String storageLastUsedHours(String hours) {
    return 'Last used: ${hours}h ago';
  }

  @override
  String storageLastUsedDays(String days) {
    return 'Last used: ${days}d ago';
  }

  @override
  String get tabSidebarOpen => 'Open section menu';

  @override
  String get badgesTitle => 'My badges';

  @override
  String badgesCount(int count) {
    return 'Unlocked $count';
  }
}
