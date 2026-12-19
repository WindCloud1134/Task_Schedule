import 'package:flutter/widgets.dart';

import 'model/task_node.dart' show kMaxChildren, kMaxDepth, kMaxTitleLength;

enum AppLanguage {
  english(Locale('en'), 'English'),
  simplifiedChinese(Locale('zh', 'CN'), '简体中文');

  const AppLanguage(this.locale, this.nameInLanguage);

  final Locale locale;
  final String nameInLanguage;

  String translate(String text) =>
      this == simplifiedChinese ? _simplifiedChinese[text] ?? text : text;

  String subtaskCount(int count) => this == simplifiedChinese
      ? '$count 个子任务'
      : '$count ${count == 1 ? 'subtask' : 'subtasks'}';

  // Keep file names, task titles and system diagnostics verbatim.
  String errorMessage(String message) {
    if (this == english) return message;
    final row = RegExp(r'^Row (\d+): (.+)$').firstMatch(message);
    if (row != null) return '第 ${row[1]} 行：${errorMessage(row[2]!)}';
    final file = RegExp(
      r'^Could not (open|save) "([^"]+)": (.+)$',
      dotAll: true,
    ).firstMatch(message);
    if (file != null) {
      final action = file[1] == 'open' ? '打开' : '保存';
      final detail = file[3]!.replaceFirst(
        '"${file[2]}" is not a valid Task Schedule file: ',
        '',
      );
      return '无法$action“${file[2]}”：${errorMessage(detail)}';
    }
    for (final entry in _errorPrefixes.entries) {
      if (message.startsWith(entry.key)) {
        return entry.value + errorMessage(message.substring(entry.key.length));
      }
    }
    return translate(message);
  }
}

const _errorPrefixes = {
  'Auto-save failed. ': '自动保存失败。',
  'A recovery draft could not be opened: ': '无法打开恢复草稿：',
  'Could not open the file picker: ': '无法打开文件选择器：',
  'Unsupported task file container version: ': '不支持的任务文件版本：',
  'Missing workbook part: ': '工作簿缺少组件：',
  'Missing column: ': '缺少列：',
  'Duplicate column: ': '重复的列：',
  'Unknown status ': '未知状态：',
  'Invalid time ': '无效时间：',
  'The time range must fit within ': '任务时间必须在以下范围内：',
  'The time range must include the scheduled time for ': '任务时间必须覆盖以下任务的计划时间：',
};

extension AppStrings on BuildContext {
  AppLanguage get language => Localizations.localeOf(this).languageCode == 'zh'
      ? AppLanguage.simplifiedChinese
      : AppLanguage.english;

  bool get isChinese => language == AppLanguage.simplifiedChinese;
  String tr(String text) => language.translate(text);
}

// Only interface strings belong here. Document content, serialized enum names
// and the Excel interchange format are independent of the display language.
const _simplifiedChinese = <String, String>{
  'File': '文件',
  'Edit': '编辑',
  'View': '视图',
  'Theme': '主题',
  'Settings': '设置',
  'Language': '语言',
  'Help': '帮助',
  'About Task Schedule': '关于 Task Schedule',
  'Could not save the language setting. Try again.': '无法保存语言设置，请重试。',
  'Import': '导入',
  'Export': '导出',
  'Legacy Task File…': '旧版任务文件…',
  'New': '新建',
  'Open…': '打开…',
  'Save': '保存',
  'Close Tab': '关闭标签页',
  'Previous Tab': '上一个标签页',
  'Next Tab': '下一个标签页',
  'Exit': '退出',
  'Find Task…': '查找任务…',
  'Fit to Canvas': '适应画布',
  'Toggle Empty Subtask Counts': '显示或隐藏零子任务计数',
  'Import Excel…': '导入 Excel…',
  'Import Legacy Task File…': '导入旧版任务文件…',
  'Export Excel…': '导出 Excel…',
  'Export SVG…': '导出 SVG…',
  'Recent Files…': '最近打开的文件…',
  'Restore Last Session': '恢复上次会话',
  'Recover Unsaved Drafts': '恢复未保存的草稿',
  'Undo': '撤销',
  'Redo': '重做',
  'Rename Task': '重命名任务',
  'Copy Task Only': '仅复制任务',
  'Copy with Subtasks': '连同子任务一起复制',
  'Paste as Subtask': '粘贴为子任务',
  'Quick Status…': '快速设置状态…',
  'Add Child': '添加子任务',
  'Add Child to Subtask Entry': '为条目添加下级任务',
  'Add RelTask': '添加关联任务',
  'Delete Task': '删除任务',
  'Focus Task': '定位到任务',
  'Focus Parent Task': '定位到上级任务',
  'Expand Task': '展开任务',
  'Collapse Task': '收起任务',
  'Focus Task Toolbar': '进入任务工具栏',
  'Zoom In': '放大',
  'Zoom Out': '缩小',
  'Actual Size': '实际大小',
  'Preferences…': '偏好设置…',
  'Theme…': '主题…',
  'Layout Preferences': '布局设置',
  'Zoom': '缩放',
  'Main Task': '主任务',
  'New Task': '新任务',
  'New RelTask': '新关联任务',
  'Untitled': '未命名',
  'No Status': '未设置状态',
  'Not Started': '未开始',
  'In Progress': '进行中',
  'Completed': '已完成',
  'Failed': '已失败',
  'Indigo': '靛蓝',
  'Ocean': '海洋',
  'Forest': '森林',
  'Terracotta': '陶土',
  'Orchid': '兰紫',
  'Black': '黑色',
  'Default': '默认',
  'Compact': '紧凑',
  'Spacious': '宽松',
  'Horizontal spacing': '水平间距',
  'Vertical spacing': '垂直间距',
  'Task box width': '任务框宽度',
  'Task entry width': '任务条目宽度',
  'Auto': '自动',
  'Could not save the layout settings. Try again.': '无法保存布局设置，请重试。',
  'Layout saved. Could not save keyboard shortcuts. Try again.':
      '布局已保存。快捷键保存失败，请重试。',
  'Could not save keyboard shortcuts. Try again.': '无法保存快捷键，请重试。',
  'Could not save the auto-save settings. Try again.': '无法保存自动保存设置，请重试。',
  'Preferences': '偏好设置',
  'Keyboard Shortcuts': '快捷键',
  'Layout': '布局',
  'Auto-save': '自动保存',
  'Auto-save changes': '自动保存修改',
  'Automatically save changes to files you have already saved.':
      '自动保存已指定文件路径的文档。',
  'Save interval': '保存间隔',
  'minutes': '分钟',
  'Reset': '重置',
  'Restore Defaults': '恢复默认设置',
  'Cancel': '取消',
  'Apply': '应用',
  'Unassigned': '未分配',
  'Add a child to a box or a sibling to an entry.': '选中任务框时添加子任务，选中条目时添加同级任务。',
  'Add a child under the selected entry.': '在选中的条目下添加子任务。',
  'Action': '操作',
  'Shortcut': '按键组合',
  'Left Click': '鼠标左键',
  'Right Click': '鼠标右键',
  'Clear': '清除',
  'Select a shortcut to record a key or mouse combination.':
      '选择一个快捷键，录入键盘或鼠标组合。',
  'Hold Ctrl or Alt while clicking.': '点击时请按住 Ctrl 或 Alt。',
  'Use Ctrl or Alt with a key, F1–F12, or Delete.':
      '请使用 Ctrl 或 Alt 组合键、F1–F12 或 Delete。',
  'Press a key combination, or hold Ctrl or Alt and click here. Press Esc to cancel.':
      '按下组合键，或按住 Ctrl 或 Alt 并点击此处。按 Esc 取消。',
  'Websites': '网站',
  'Note': '备注',
  'Style': '样式',
  'File Links': '文件链接',
  'Task Style': '任务样式',
  'Use Theme': '跟随主题',
  'Add Website': '添加网站',
  'Edit Website': '编辑网站',
  'Website URL': '网址',
  'Enter an HTTP or HTTPS address.': '请输入 HTTP 或 HTTPS 网址。',
  'Add': '添加',
  'Update': '更新',
  'Could not open the file picker.': '无法打开文件选择器。',
  'Could not open the folder picker.': '无法打开文件夹选择器。',
  'No websites added.': '尚未添加网站。',
  'No file links added.': '尚未添加文件链接。',
  'Open link': '打开链接',
  'Edit website': '编辑网站',
  'Remove link': '移除链接',
  'Add Files': '添加文件',
  'Add Folder': '添加文件夹',
  'Find Task': '查找任务',
  'Search task titles': '搜索任务标题',
  'No matching tasks': '未找到匹配的任务',
  'Close': '关闭',
  'Bold': '加粗',
  'Italic': '斜体',
  'Underline': '下划线',
  'Bulleted List': '项目符号列表',
  'Numbered List': '编号列表',
  'Task note': '任务备注',
  'Dismiss preview': '关闭预览',
  'Remove website?': '移除网站？',
  'Remove file link?': '移除文件链接？',
  'Only the link will be removed from the task. The file or folder will stay on disk.':
      '仅移除任务中的链接，磁盘上的文件或文件夹会保留。',
  'Remove': '移除',
  'Close preview': '关闭预览',
  'Open website': '打开网站',
  'Open file or folder': '打开文件或文件夹',
  'Remove website': '移除网站',
  'Remove file link': '移除文件链接',
  'Set Task Status': '设置任务状态',
  'Status': '状态',
  'Follow Task Time': '根据任务时间自动更新',
  'Apply To': '应用范围',
  'This Task Only': '仅当前任务',
  'This Task and Direct Subtasks': '当前任务及直属子任务',
  'This Task and All Descendants': '当前任务及所有下级任务',
  'Could not save the theme. Try again.': '无法保存主题，请重试。',
  'Start date': '开始日期',
  'End date': '结束日期',
  'Task time': '任务时间',
  'Pick a date for each end. Hours and minutes are optional.':
      '请选择开始和结束日期，小时和分钟可留空。',
  'Start': '开始',
  'End': '结束',
  'Pick date': '选择日期',
  'OK': '确定',
  'Cannot open file': '无法打开文件',
  'Recent Files': '最近打开的文件',
  'Open one file at a time': '一次只能打开一个文件',
  'Each window holds one file. Choose a single .tasks or .xlsx file.':
      '每个窗口只能打开一个文件。请选择一个 .tasks 或 .xlsx 文件。',
  'Unsupported file': '不支持的文件',
  'Choose a .tasks file or an Excel plan (.xlsx).':
      '请选择 .tasks 文件或 Excel 计划表 (.xlsx)。',
  'Import failed': '导入失败',
  'Export failed': '导出失败',
  'Task and subtasks copied.': '已复制任务及其子任务。',
  'Task copied.': '已复制任务。',
  'No document open': '尚未打开文档',
  'Open a .tasks file': '打开 .tasks 文件',
  'Drop one file here': '将一个文件拖到这里',
  'Replace the current document with a .tasks file or Excel plan (.xlsx)':
      '用 .tasks 文件或 Excel 计划表 (.xlsx) 替换当前文档',
  'Show all tabs': '显示所有标签页',
  'Focus': '定位',
  'Open RelTask': '打开关联任务',
  'Set Status…': '设置状态…',
  'Set Time…': '设置时间…',
  'Delete': '删除',
  'Zoom in': '放大',
  'Zoom out': '缩小',
  'Click to set zoom': '点击设置缩放比例',
  'Unsaved changes': '未保存的修改',
  'Select a destination task.': '请选择目标任务。',
  'A task can have at most $kMaxChildren direct subtasks.':
      '每个任务最多可有 $kMaxChildren 个直属子任务。',
  'This would exceed the limit of $kMaxDepth subtask levels.':
      '此操作将超出 $kMaxDepth 层子任务的限制。',
  'The task or one of its subtasks falls outside the destination time range.':
      '任务或其子任务超出了目标任务的时间范围。',
  'Task must be a single line of 1–$kMaxTitleLength characters.':
      '任务标题应为单行，长度为 1 至 $kMaxTitleLength 个字符。',
  'Depth must be an integer from 0 to $kMaxDepth.':
      'Depth 必须为 0 至 $kMaxDepth 之间的整数。',
  'Each task can have at most $kMaxChildren children.':
      '每个任务最多可有 $kMaxChildren 个子任务。',
  'File integrity check failed.': '文件完整性校验失败。',
  'File integrity check unavailable for plaintext. To migrate an old file, use File > Import > Legacy Task File.':
      '明文文件无法进行完整性校验。请通过“文件 → 导入 → 旧版任务文件”迁移。',
  'File integrity verification or decryption failed for the current Windows account.':
      '文件完整性校验失败，或当前 Windows 帐户无法解密文件。',
  'Choose an Excel (.xlsx) workbook.': '请选择 Excel 工作簿 (.xlsx)。',
  'The file is not a readable Excel workbook.': '无法将此文件读取为 Excel 工作簿。',
  'The Excel workbook contains invalid XML.': 'Excel 工作簿包含无效的 XML。',
  'The Excel workbook is damaged or incomplete.': 'Excel 工作簿已损坏或不完整。',
  'The workbook needs a Project Plan or Tasks sheet.':
      '工作簿必须包含 Project Plan 或 Tasks 工作表。',
  'The Tasks sheet could not be loaded.': '无法加载 Tasks 工作表。',
  'The Tasks sheet has no rows.': 'Tasks 工作表没有数据行。',
  'The Tasks sheet is empty.': 'Tasks 工作表为空。',
  'The Tasks sheet needs at least one task.': 'Tasks 工作表至少需要一个任务。',
  'Invalid cell reference.': '单元格引用无效。',
  'Replace formulas with values.': '请将公式替换为数值。',
  'Invalid shared text.': '共享文本无效。',
  'Replace error cells with values.': '请将错误单元格替换为有效值。',
  'Invalid Excel date.': 'Excel 日期无效。',
  'Include both Task ID and Parent ID columns.': '请同时保留 Task ID 和 Parent ID 列。',
  'Task ID must be present and unique.': 'Task ID 不能为空或重复。',
  'Choose High, Medium or Low for Priority.':
      '请将 Priority 设为 High、Medium 或 Low。',
  'The time range falls outside the parent task.': '时间范围超出了上级任务的时间范围。',
  'Keep the Project Plan column headers.': '请保留 Project Plan 工作表的列标题。',
  'Enter a unique Task ID.': '请输入唯一的 Task ID。',
  'Choose Project, Workstream or Task.': '请选择 Project、Workstream 或 Task。',
  'Use one Project row and leave its Parent ID blank.':
      '请只保留一行 Project，并将其 Parent ID 留空。',
  'Enter the parent task ID.': '请输入上级任务的 ID。',
  'Add a Project row.': '请添加一行 Project。',
  'A Workstream needs a Project or Workstream parent.':
      'Workstream 的上级必须是 Project 或 Workstream。',
  'The parent chain contains a cycle.': '上级任务关系中存在循环。',
  'Don\'t Save': '不保存',
};
