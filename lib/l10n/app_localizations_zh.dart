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
  String get pluginTabIntro => '由该插件提供的目标与进度。';

  @override
  String get noGoals => '该插件暂无目标';

  @override
  String get noGoalsHint => '启用一个提供目标的插件后，会在这里显示。';

  @override
  String get enabledOnly => '安装并启用插件后，这里会显示快捷操作。';
}
