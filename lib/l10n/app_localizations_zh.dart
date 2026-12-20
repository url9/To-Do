// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'To Do';

  @override
  String get navToday => '今日';

  @override
  String get navTodos => '待办';

  @override
  String get navPlugins => '插件';

  @override
  String get navSettings => '设置';

  @override
  String todayGreeting(String date) {
    return '你好，今天是 $date';
  }

  @override
  String get todaySubtitle => '每天一小步，稳步向前。';

  @override
  String get todayPlan => '今日计划';

  @override
  String get todayProgress => '今日专注';

  @override
  String get quickActions => '快捷操作';

  @override
  String get noTodos => '这里还空着';

  @override
  String get noTodosHint => '添加一条任务，开始今天的计划。';

  @override
  String get addTodo => '新建任务';

  @override
  String get editTodo => '编辑任务';

  @override
  String get deleteTodo => '删除任务';

  @override
  String get titleLabel => '标题';

  @override
  String get notesLabel => '备注';

  @override
  String get categoryLabel => '分类';

  @override
  String get priorityLabel => '优先级';

  @override
  String get dueLabel => '截止日期';

  @override
  String get estimateLabel => '预计分钟';

  @override
  String get save => '保存';

  @override
  String get cancel => '取消';

  @override
  String get delete => '删除';

  @override
  String get done => '完成';

  @override
  String get all => '全部';

  @override
  String get categoryGeneral => '日常';

  @override
  String get priorityLow => '低';

  @override
  String get priorityNormal => '普通';

  @override
  String get priorityHigh => '高';

  @override
  String get logTime => '记录时长';

  @override
  String get minutesShort => '分钟';

  @override
  String get hoursShort => '小时';

  @override
  String get weeklyGoal => '每周目标';

  @override
  String streakDays(int days) {
    return '连续 $days 天';
  }

  @override
  String get totalMinutes => '累计记录';

  @override
  String get pluginsTitle => '插件';

  @override
  String get installedTab => '已安装';

  @override
  String get marketTab => '市场';

  @override
  String get importPlugin => '导入文件';

  @override
  String get npmInstall => 'npm 风格安装';

  @override
  String get npmHint => '包名或 npm tarball 地址';

  @override
  String get install => '安装';

  @override
  String get installing => '安装中…';

  @override
  String get uninstall => '卸载';

  @override
  String get enable => '启用';

  @override
  String get disable => '停用';

  @override
  String get pluginVersion => '版本';

  @override
  String get pluginEnabled => '已启用';

  @override
  String get pluginDisabled => '已停用';

  @override
  String get noInstalledPlugins => '尚未安装插件';

  @override
  String get installSuccess => '插件安装成功';

  @override
  String get installFailure => '插件安装失败';

  @override
  String get importHint => '导入 .js、.zip 或 .tgz 插件文件。';

  @override
  String get settingsTitle => '设置';

  @override
  String get appearance => '外观';

  @override
  String get themeSystem => '跟随系统';

  @override
  String get themeLight => '浅色';

  @override
  String get themeDark => '深色';

  @override
  String get language => '语言';

  @override
  String get data => '数据';

  @override
  String get exportData => '导出数据';

  @override
  String get importData => '导入数据';

  @override
  String get about => '关于';

  @override
  String get aboutText => 'To Do 是一款开源黑白主题待办应用，支持插件市场。安装插件即可扩展功能与页签。';

  @override
  String get clearData => '清除所有数据';

  @override
  String get clearConfirm => '确定删除所有任务与设置吗？';

  @override
  String get version => '版本';

  @override
  String get repository => '项目地址';

  @override
  String get ok => '好的';

  @override
  String get today => '今天';

  @override
  String get tomorrow => '明天';

  @override
  String get filter => '筛选';

  @override
  String get search => '搜索任务';

  @override
  String get completed => '已完成';

  @override
  String get active => '进行中';

  @override
  String get pluginCategory => '插件';

  @override
  String get contributionGoals => '新增目标';

  @override
  String get contributionActions => '快捷操作';

  @override
  String get ohosPlaceholder => '鸿蒙 NEXT：预留';

  @override
  String get ohosPlaceholderHint => '当前以安卓构建为目标，鸿蒙 NEXT 支持预留。';

  @override
  String get sessionLogged => '已记录时长';

  @override
  String get selectCategory => '选择分类';

  @override
  String get noRecipe => '无需额外配置';

  @override
  String get reset => '重置';

  @override
  String get noGoals => '该插件暂无目标';

  @override
  String get noGoalsHint => '启用一个提供目标的插件后，会在这里显示。';

  @override
  String get enabledOnly => '安装并启用插件后，这里会显示快捷操作。';

  @override
  String get smartMyDay => '我的一天';

  @override
  String get smartImportant => '重要';

  @override
  String get smartPlanned => '计划内';

  @override
  String get smartTasks => '任务';

  @override
  String get smartLists => '智能列表';

  @override
  String get myDayEmptyHint => '在此添加的任务同时也属于「任务」，明天会从我的一天清空。';

  @override
  String get importantEmptyHint => '为任务加星标，即可在此处查看。';

  @override
  String get plannedEmptyHint => '带有截止日期或提醒的任务会在此处显示。';

  @override
  String get tasksEmptyHint => '未包含在你所创建的任何列表中的任务会在此处显示。';

  @override
  String get myLists => '我的清单';

  @override
  String get newList => '新建清单';

  @override
  String get editList => '编辑清单';

  @override
  String get listNameLabel => '清单名称';

  @override
  String get create => '创建';

  @override
  String get rename => '重命名';

  @override
  String get duplicate => '复制清单';

  @override
  String get deleteList => '删除清单';

  @override
  String get deleteListConfirm => '删除该清单？其中的任务将移至「任务」。';

  @override
  String get inbox => '收件箱';

  @override
  String get listColor => '标记';

  @override
  String tasksCount(int count) {
    return '$count 项任务';
  }

  @override
  String get markImportant => '标记为重要';

  @override
  String get unmarkImportant => '取消重要';

  @override
  String get addToMyDay => '添加到我的一天';

  @override
  String get removeFromMyDay => '从我的一天移除';

  @override
  String get reminderLabel => '提醒';

  @override
  String get setReminder => '设置提醒';

  @override
  String get repeatLabel => '重复';

  @override
  String get repeatNever => '不重复';

  @override
  String get repeatDaily => '每天';

  @override
  String get repeatWeekdays => '每个工作日';

  @override
  String get repeatWeekly => '每周';

  @override
  String get repeatMonthly => '每月';

  @override
  String get repeatYearly => '每年';

  @override
  String get repeatCustom => '自定义';

  @override
  String get repeatCustomDays => '重复于';

  @override
  String everyN(int n) {
    return '每 $n';
  }

  @override
  String get stepLabel => '步骤';

  @override
  String get addStep => '添加步骤';

  @override
  String get stepHint => '新步骤';

  @override
  String get listLabel => '清单';

  @override
  String get dueDateTime => '截止日期与时间';

  @override
  String get noDue => '无截止日期';

  @override
  String get overdue => '已逾期';

  @override
  String get todayShort => '今天';

  @override
  String get tomorrowShort => '明天';

  @override
  String get nextWeek => '下周';

  @override
  String get pickDate => '选择日期';

  @override
  String get pickTime => '选择时间';

  @override
  String get clearDate => '清除日期';

  @override
  String get sortBy => '排序';

  @override
  String get sortImportance => '重要性';

  @override
  String get sortDueDate => '截止日期';

  @override
  String get sortTitle => '标题';

  @override
  String get sortCreated => '创建时间';

  @override
  String get groupBy => '分组';

  @override
  String get groupNone => '不分组';

  @override
  String get showCompleted => '显示已完成';

  @override
  String get hideCompleted => '隐藏已完成';

  @override
  String get settingsGeneral => '常规';

  @override
  String get settingsSmartLists => '智能列表';

  @override
  String get settingsNotifications => '通知';

  @override
  String get confirmBeforeDelete => '删除前确认';

  @override
  String get weekStartsOn => '每周开始于';

  @override
  String get weekMonday => '周一';

  @override
  String get weekSunday => '周日';

  @override
  String get showEmptySmartLists => '显示空的智能列表';

  @override
  String get notificationsEnabled => '任务提醒';

  @override
  String get allDone => '全部完成';

  @override
  String get allDoneHint => '这里已经清空了，享受片刻宁静。';

  @override
  String stepProgress(int done, int total) {
    return '$done/$total 步骤';
  }

  @override
  String get navHome => '首页';

  @override
  String get builtin => '内置';

  @override
  String get builtinNoUninstall => '内置插件不可卸载';

  @override
  String get contributionCards => '首页卡片';

  @override
  String get newGroup => '创建组';

  @override
  String get createGroupSoon => '分组功能即将推出';

  @override
  String get back => '返回';

  @override
  String get searchHint => '搜索任务';

  @override
  String get cardFocus => '今日专注';

  @override
  String cardStreak(int days) {
    return '连续 $days 天';
  }

  @override
  String get cardLoadFailure => '统计暂不可用';

  @override
  String get boardTitle => '看板';

  @override
  String get boardToday => '今日';

  @override
  String get boardUpcoming => '进行中';

  @override
  String get boardDone => '已完成';

  @override
  String get boardEmpty => '空空如也';

  @override
  String streakShort(int days) {
    return '$days天';
  }

  @override
  String goalTasksDone(int done, int total) {
    return '完成 $done/$total';
  }

  @override
  String get noQuickActions => '暂无快捷操作';

  @override
  String get timelineTitle => '今日时间线';

  @override
  String get timelineEmpty => '今日还没有时间记录';

  @override
  String get timelineNow => '现在';

  @override
  String get timelineNext => '接下来';

  @override
  String get timelineTasks => '任务';

  @override
  String get calendarTitle => '成就日历';

  @override
  String achievedSummary(int achieved, int tracked) {
    return '达成 $achieved/$tracked 天';
  }

  @override
  String get logSpan => '记录一段时间';

  @override
  String get spanStart => '开始时间';

  @override
  String get spanEnd => '结束时间';

  @override
  String get spanNote => '在做什么（可选）';

  @override
  String get spanEndBeforeStart => '结束时间需要晚于开始时间';

  @override
  String get spanSaved => '已记录';

  @override
  String get deleteSpan => '删除这条记录';

  @override
  String get monthJanuary => '1月';

  @override
  String get monthFebruary => '2月';

  @override
  String get monthMarch => '3月';

  @override
  String get monthApril => '4月';

  @override
  String get monthMay => '5月';

  @override
  String get monthJune => '6月';

  @override
  String get monthJuly => '7月';

  @override
  String get monthAugust => '8月';

  @override
  String get monthSeptember => '9月';

  @override
  String get monthOctober => '10月';

  @override
  String get monthNovember => '11月';

  @override
  String get monthDecember => '12月';

  @override
  String get networkModule => '网络模块';

  @override
  String get networkAllowList => '域名白名单';

  @override
  String get networkAllowListHint => '留空则允许所有 HTTPS 域名；填写后仅允许列表中的域名及其子域名。';

  @override
  String get networkAddHost => '添加域名';

  @override
  String get networkHostHint => '例如 api.example.com';

  @override
  String get networkNoHosts => '未设置白名单（允许所有 HTTPS 域名）';

  @override
  String get networkInvalidHost => '域名格式无效';

  @override
  String get networkRemoveHost => '移除该域名';

  @override
  String get networkHostAdded => '已添加域名';

  @override
  String get networkHostDuplicate => '该域名已在白名单中';

  @override
  String get edit => '编辑';

  @override
  String get addItem => '新增';

  @override
  String get habitsTitle => '每日任务';

  @override
  String get habitsEmpty => '今天还没有每日任务';

  @override
  String get scheduleTitle => '日程';

  @override
  String get scheduleEmpty => '还没有日程';

  @override
  String get fieldRequired => '必填';

  @override
  String get formInvalid => '请检查表单';

  @override
  String get storageTitle => '存储';

  @override
  String get storageSubtitle => '已安装插件共享的额度';

  @override
  String storageUsedOf(String used, String total) {
    return '已用 $used / $total MB';
  }

  @override
  String get storageFree => '可用';

  @override
  String get storageSegmentHint => '每一段代表一个插件';

  @override
  String get storageSortBy => '排序方式';

  @override
  String get storageSortSize => '大小';

  @override
  String get storageSortLastUsed => '上次使用';

  @override
  String get storageLastUsed => '上次使用';

  @override
  String get storageNeverUsed => '从未使用';

  @override
  String get storageNoPlugins => '没有已安装的插件';

  @override
  String get storageNoPluginsHint => '安装插件后会为其分配 500MB 额度中的一份。';

  @override
  String get storageDetailTotal => '总计';

  @override
  String get storageDetailPlugin => '插件';

  @override
  String get storageDetailData => '数据';

  @override
  String get storageDetailCache => '缓存';

  @override
  String get storageClearCache => '清空缓存';

  @override
  String get storageCacheCleared => '缓存已清空';

  @override
  String get storageQuota => '配额';

  @override
  String get storageQuotaAdjust => '调整配额';

  @override
  String storageQuotaHint(String share) {
    return '平均份额为 $share MB。所有插件的配额总和不能超过 500 MB。';
  }

  @override
  String get storageQuotaSaved => '配额已保存';

  @override
  String get storageQuotaRejected => '不能超过 500 MB 总额';

  @override
  String get storageTotalLimit => '总上限';

  @override
  String get storageDefaultQuota => '每插件默认';

  @override
  String get storagePluginDisabled => '已关闭';

  @override
  String get storageMB => 'MB';

  @override
  String get jobCompleteTitle => '任务完成';

  @override
  String get jobFailedTitle => '任务失败';

  @override
  String jobStepsProgress(String done, String total) {
    return '已完成 $done/$total 步';
  }

  @override
  String get secretStoreUnavailableTitle => '安全存储不可用';

  @override
  String get secretStoreUnavailableBody => '当前平台没有密钥库，凭证未保存。';

  @override
  String get storageLastUsedNow => '上次使用：刚刚';

  @override
  String storageLastUsedMinutes(String minutes) {
    return '上次使用：$minutes 分钟前';
  }

  @override
  String storageLastUsedHours(String hours) {
    return '上次使用：$hours 小时前';
  }

  @override
  String storageLastUsedDays(String days) {
    return '上次使用：$days 天前';
  }

  @override
  String get tabSidebarOpen => '打开分区菜单';

  @override
  String get badgesTitle => '我的勋章';

  @override
  String badgesCount(int count) {
    return '已解锁 $count';
  }
}
