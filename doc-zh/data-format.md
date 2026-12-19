# 数据模型

## 保存和打开 `.tasks` 文件

- **二进制保存。** 手动保存和自动保存都将 UTF-8 JSON 用 zlib 压缩后写入。新版文件可直接复制到另一台电脑，无需密码或原 Windows 账户。压缩内容可用标准工具解码。
- **文件结构与完整性。** 容器依次包含 8 字节文件头（`TSCHED`、NUL、版本字节 `2`）、32 字节 SHA-256 摘要和 zlib 数据。摘要覆盖文件头与压缩数据。打开时先校验，再解压和解析。校验失败会报错。SHA-256 可检测损坏，能修改文件的人也能重算摘要，因此这项校验无法证明文件来源。
- **旧文件迁移。** 容器版本 `1` 使用 Windows DPAPI。请先在原电脑上用原 Windows 账户打开，再保存一次以生成可迁移的版本 `2`。对于可信的旧版明文 JSON，请使用 **File → Import → Legacy Task File…** 导入，再保存为 `.tasks`。
- **恢复草稿。** 本机的崩溃恢复草稿仍由 Windows DPAPI 加密和校验。工作区设置中的最近文件路径和标签页位置作为元数据保存。

## 解码后的任务数据

- JSON 的 `formatVersion` 当前为 1，与容器版本独立。没有 `formatVersion` 的旧数据按版本 1 读取。未知版本或非整数版本会提示错误。
- 节点 id 使用 UUID（v4）
- 节点顺序由其所在 `children` 数组的顺序决定，不额外存储排序字段

- 阶段一的 JSON 结构只包含一个 MainTask，`formatVersion` 用于后续格式升级

```json
{
  "formatVersion": 1,
  "id": "3f2b0c1e-...",
  "mainTask": {
    "id": "9a1c7d2f-...",
    "title": "My Main Task",
    "collapsed": false,
    "children": [
      {
        "id": "c4e8a1b3-...",
        "title": "SubTask 1",
        "collapsed": false,
        "children": []
      }
    ]
  }
}
```

- 当 MainTask 有 RelTask 时，在与 `mainTask` 同一级添加 `dependencies` 数组，按左侧框图的顺序保存。数组中的每一项包含自己的 `mainTask`，也可包含自己的 `dependencies`。文件只在最外层记录 `formatVersion`，没有 RelTask 时省略 `dependencies`

- 时间（`start` / `end`）规则：
  - 两个字段都是可选的 ISO-8601 字符串，分别表示该任务的开始与结束时间
  - 日期为必需部分，小时和分钟可逐级省略。写入时年份统一为 2000，秒和省略的时间分量归零
  - `startPrecision` / `endPrecision` 可分别记录 `date`（仅日期）或 `hour`（只选到小时）。没有该字段时按分钟精度读取，兼容已有文件
  - 未设置时**不写这两个键**，因此未使用时间功能的文件与旧版本格式完全一致
  - 读取时无法解析的值会被忽略（视为未设置），不会导致整个文件打开失败

- 每个任务可用 `status` 记录 `notStarted`、`inProgress`、`completed` 或 `failed`。省略或未知值按未设置读取，未设置时省略该字段。
- 可选的 `statusScope` 记录状态显示范围，值为 `taskOnly`、`directChildren` 或 `allDescendants`。新增子任务沿用最近的显式范围。范围为 `allDescendants` 时，继承该范围任务的状态。
- `statusFollowsTime: true` 表示按任务时间计算显示状态。手动保存的 `completed` 和 `failed` 优先于时间计算。

- 每个任务可选的 `details` 对象保存浮动工具栏中的内容
  - `note` 为多行文本。列表标记（`• ` 或 `1. ` 等）保存在文本中
  - 可选的 `noteSpans` 数组保存内联格式。每项是 `{ "start": 0, "end": 4, "marks": 1 }` 这样的对象，范围使用 UTF-16 半开索引 `[start, end)`。`marks` 按位记录加粗（1）、斜体（2）和下划线（4）
  - `websites` 为按添加顺序排列的网站地址数组
  - `fileLinks` 为本地文件或文件夹的绝对路径数组，任务文件保存路径
  - 可选规划字段 `owner`、`priority`、`deliverable` 保存负责人、优先级和交付物。priority 的值为 `high`、`medium` 或 `low`。
  - `style` 为可选配色名，支持 `indigo`、`ocean`、`forest`、`terracotta`、`orchid`，省略时采用当前应用主题
  - 空字段省略。旧文件没有 `details` 时，任务使用空列表、空备注和默认配色

- 标题（`title`）规则：
  - 长度上限 **64 字符**（`kMaxTitleLength`）。编辑时由输入框限制，模型层 `rename` 会截断超长值，加载文件时也会对超长标题做归一化，因此手工编辑过的文件同样满足该约束
  - 标题在文件中**始终是单行文本**，不存储换行符。显示时每 **32 字符**（`kTitleWrapLength`）自动折行，优先在空格处断开，无空格时按字符硬切
