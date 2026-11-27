# 日记 App · 页面与组件拆分 v1

> 配套：`diary-app-design.md`（框架）、`diary-app-schema.sql`（数据库）、`diary-app-prompt.md`（AI 契约）
> 技术假设：Flutter 3.x + Riverpod + go_router + drift

---

## 1. 路由表

| 路径 | 页面 | 入参 |
|---|---|---|
| `/` | HomePage | — |
| `/timeline` | TimelinePage | `?date=` 可选 |
| `/editor` | EditorPage | `?entryId=`（编辑）/ `?date=`（新建） |
| `/entry/:id` | DetailPage | — |
| `/entry/:id/raw` | RawEditPage | — |
| `/inbox` | InboxPage | — |
| `/settings` | SettingsPage | — |
| `/settings/ai` | AiConfigPage | — |
| `/stats` | StatsPage | — |
| `/search` | SearchPage | — |

抽屉不是路由，是 Scaffold 的 `drawer`。返回一律走 `pop`，保存后 `go('/')`。

---

## 2. 主题 token

```dart
// 暖纸 + 墨绿
light:
  bg        #F7F3EA     // 页面底
  surface   #FFFDF8     // 卡片
  text      #2B2A26
  textMuted #6B675E
  line      #E5DED0     // 分隔线 / 虚线
  primary   #3F5B4A     // 墨绿：按钮、已确认标记
  pending   #B08A4A     // 待确认：虚线边框 + 浅底
  danger    #A5453B

dark:
  bg        #171613
  surface   #1F1E1A
  text      #E8E2D6
  textMuted #9A948A
  line      #33312B
  primary   #8FB09A
  pending   #C9A66B

圆角: card 12 / chip 8 / button 10
间距: 4 / 8 / 12 / 16 / 24
字号: 正文 17 (行高 1.7) · 卡片标题 15 · chips 12 · 元信息 12 · 页面标题 20
字体: 系统默认（不打包字体）
```

---

## 3. 共享组件（先建这套，页面都拼它）

| 组件 | 职责 | 关键 props |
|---|---|---|
| `KeywordChips` | 关键词 chips 行，最多 3 个 | `keywords: List<String>`, `dense: bool` |
| `ScheduleRow` | 一条日程：时间 + 标题 + 状态 | `schedule`, `onConfirm`, `onIgnore`, `onTap`, `dense` |
| `ScheduleSection` | 「今天 / 未来三天 / 待确认 / 无日期」的区块容器 | `title`, `count`, `children`, `action` |
| `EntryCard` | 时间线卡片：chips + 概括 + 元信息 | `entry`, `onTap` |
| `ImageBlock` | 正文内联图 / 附件图，占位与失败态 | `attachment`, `onTap`, `onRemove` |
| `MarkdownBody` | 极简 Markdown 渲染（段落/加粗/列表/引用）+ `att:` 切块 | `text`, `attachments`, `onImageTap` |
| `EmptyState` | 空态：一句说明 + 一个动作 | `icon`, `text`, `action` |
| `ToastBanner` | 页面顶部非阻塞提示条（下滑入、3 秒后淡出） | `text`, `action`, `onAction` |
| `ConfirmChip` | 「待确认」角标 | — |
| `DateHeader` | 日期 + 星期 + 条数 | `date`, `count` |
| `DestructiveDialog` | 清空/删除的二次确认 | `title`, `hint`, `confirmWord` |

### 3.1 ScheduleRow 的两种形态

```
已确认： 09:30  ●  项目周会                    [✓ 完成]
待确认： 15:00  ┊  牙科复诊（市口腔）    [确认] [忽略]
```

- `●` 实心圆 + 实线左边线 → confirmed
- `┊` 虚线左边线 + `pending` 色 → suggested
- 点击整行进 `ScheduleEditSheet`（底部弹层，可改标题/日期/时间/地点/备注）

### 3.2 EntryCard 布局（两行固定高）

```
┌──────────────────────────────────┐
│ [牙科][复诊][智齿]         20:14 │   ← chips 左，时间右
│ 排队一小时，医生说下周三拔智齿。  │   ← 概括，单行省略
│ 2 图 · 2 日程                     │   ← 元信息，12sp，muted
└──────────────────────────────────┘
```

未整理时：chips 位置显示 `未整理`，概括位置显示原文首行。

---

## 4. 页面拆分

### 4.1 HomePage

```
Scaffold
├─ AppBar（日期 + 搜索 + 抽屉按钮）
├─ body: CustomScrollView
│   ├─ SliverToBoxAdapter  TodayHeader（"今天" + 日期）
│   ├─ SliverList          ScheduleRow × n（confirmed, status=pending）
│   ├─ SliverToBoxAdapter  CompletedSection（折叠"已完成 N 项"）
│   ├─ SliverToBoxAdapter  UpcomingSection（未来三天，按日分组，空则整块隐藏）
│   ├─ SliverToBoxAdapter  PendingSection（待确认 + 计数 + "批量确认"入口）
│   ├─ SliverToBoxAdapter  DatelessSection（无日期，默认折叠）
│   └─ SliverPadding       ← 底部留出记录条高度
├─ bottomNavigationBar: TabBar（首页 / 时间线）
└─ 叠加：RecordBar（底部常驻长条，浮在 tab 之上）
```

- 下拉刷新不做（本地数据无意义）。
- 待确认区默认只展开「今天」，其余分组折叠一行「还有 N 条（本周 / 以后）」。
- `RecordBar`：整宽圆角卡片，`✎ 记一笔`，`onTap → /editor`。

### 4.2 TimelinePage

```
Scaffold
├─ AppBar（"时间线" + 搜索图标）
├─ 顶部：日期选择条（可点，弹日期选择器，跳转到该日并高亮）
├─ ListView
│   ├─ DateHeader（11-27 周四 · 3 条）
│   ├─ EntryCard × n
│   └─ …（分页加载，每页 30 条）
└─ 空态：EmptyState("还没有记录", "记一笔")
```

### 4.3 EditorPage

```
Scaffold
├─ AppBar：返回 · 日期（可改）· ⋯（放弃编辑）
├─ Column
│   ├─ Expanded: TextField(maxLines: null, autofocus: true)
│   │   └─ 正文：纯文本；插入图片后显示 "[图片]" 占位行（用 TextSpan 高亮）
│   ├─ 附件缩略图横条（可删）
│   └─ BottomBar：🖼 插图 · 字数 · 「已存草稿」 · 保存
```

- 草稿：`onChanged` 防抖 2s → `DraftRepo.upsert`；`dispose` 时再写一次。
- 保存：`EditorController.save()` → 事务 → `pop` 回首页。
- 图片：`image_picker`（gallery only）→ `ImagePipeline.process` → 立即写临时文件 + 插入占位。

### 4.4 DetailPage

```
Scaffold
├─ AppBar：返回 · 日期时间 · ⋯（重新整理 / 删除）
├─ body: ListView
│   ├─关键词 KeywordChips
│   ├─ 概括（16sp，一至两行）
│   ├─ 分隔线
│   ├─ MarkdownBody（整理稿；无整理稿时显示原文）
│   ├─ 过期/失败提示条（仅 stale / failed 时出现）
│   ├─ ScheduleSection（该记录抽出的日程，带确认/忽略）
│   └─ 底部动作：「查看原文」「重新整理」
└─ ToastBanner（AI 刚完成时）
```

### 4.5 RawEditPage

```
Scaffold
├─ AppBar：返回 · "原文" · 保存
├─ TextField（可编辑）+ 图片占位渲染
└─ 底部：⚠「修改后整理稿会过期」 [仅保存] [保存并重新整理]
```

### 4.6 InboxPage

```
Scaffold
├─ AppBar：返回 · "待确认" · 批量确认
├─ 分组：今天 / 明天 / 本周 / 以后 / 无日期
├─ 每行：Checkbox + ScheduleRow（左滑忽略）
└─ 底部：已选 N 条 →「确认」
```

### 4.7 SettingsPage / AiConfigPage

```
SettingsPage（ListView）
├─ AI 整理 → AiConfigPage
├─ 外观（跟随系统 / 浅色 / 深色）
├─ 存储（DB 大小 / 图片大小 / 清理已删图片）
├─ 导出 / 导入
├─ 隐私说明
└─ 清空全部数据（DestructiveDialog）

AiConfigPage
├─ API 地址（TextField，默认 compatible-mode/v1）
├─ API Key（obscure + 清除按钮）
├─ 模型（下拉：qwen-plus / qwen-flash / 自定义输入）
├─ 本月用量（次数 / tokens，本地累计）
└─ [测试连接]
```

### 4.8 StatsPage

只做三个数字：写作天数、记录条数、图片张数（+ 最近 30 天热力条，可选）。

---

## 5. 状态与数据流

| Provider | 类型 | 读什么 | 谁写 |
|---|---|---|---|
| `dbProvider` | Singleton | drift 实例 | 启动初始化 |
| `entriesByDateProvider(date)` | Stream | entry join attachment 计数 | Editor / Detail |
| `todaySchedulesProvider` | Stream | schedule confirmed+pending+today | Home / Detail |
| `upcomingProvider` | Stream | 未来三天 | Home |
| `pendingProvider` | Stream | suggested 分组 | Home / Inbox |
| `datelessProvider` | Stream | local_date IS NULL | Home |
| `draftProvider` | Stream | draft 最新一条 | Editor |
| `aiConfigProvider` | State | 私有配置文件 | Settings |
| `aiJobProvider` | Stream | ai_job 到期任务 | AiPipeline |
| `noticeProvider` | State | notice 未读 | 启动时消费 |
| `statsProvider` | Future | 聚合查询 | Stats |

**写入口只有三个**：`EditorController`（记录）、`ScheduleController`（日程）、`AiPipeline`（AI 产物）。其余页面只读，避免状态打架。

---

## 6. 关键交互规格

| 交互 | 规格 |
|---|---|
| 确认日程 | 点 `✓` → 立即变实线；顶部 ToastBanner「已确认 · 撤销」3 秒 |
| 忽略日程 | 点 `✕` → 行淡出；ToastBanner「已忽略 · 撤销」 |
| 批量确认 | 收件箱勾选 → 确认 → 一次性事务 → 返回首页 |
| 删除记录 | `⋯` → 二次确认 → 软删 → Toast「已移入回收站」 |
| 插图 | 底部 🖼 → 相册多选（≤9）→ 压缩 → 光标处插入占位 |
| 长按图片 | 全屏预览（可缩放）→ 右上删除 / 保存到相册 |
| 编辑原文 | 详情「查看原文」→ 改 → 保存 → 详情顶部出现「整理稿已过期」 |
| 编辑整理稿 | 详情正文长按 → 进入编辑态 → 保存 → 标记 `ai_edited_by_user` |
| AI 完成提示 | App 在前台：ToastBanner；不在前台：写 notice，下次启动弹一次 |
| 离开编辑页 | 有未保存内容 → 自动存草稿，不弹窗询问（草稿可恢复） |

---

## 7. 开发顺序（S1–S8，14 人日）

| 阶段 | 交付 | 关键文件 |
|---|---|---|
| S1 | 工程 + 主题 + 路由 + 抽屉 + 空页面 | `app/theme`, `app/router`, `pages/*_page.dart` |
| S2 | 数据库 + Repo + 记录保存 + 草稿 | `data/db`, `data/repo/*`, `editor_controller` |
| S3 | 图片管线 + 内联渲染 | `image_pipeline`, `attachment_repo`, `ImageBlock` |
| S4 | AI 配置 + 调用 + JSON 校验 + 状态机 + 提示 | `ai/ai_pipeline`, `ai/json_guard`, `ai_config_page` |
| S5 | 详情页 + 原文页 + 过期态 | `detail_page`, `raw_edit_page` |
| S6 | 首页四区 + 确认交互 | `home_page`, `schedule_controller`, `ScheduleRow` |
| S7 | 时间线 + 搜索 + 统计 + 收件箱 | `timeline_page`, `search_page`, `stats_page`, `inbox_page` |
| S8 | 导出导入 + 回收站 + 异常 + 打包 | `export_service`, `purge_service` |

每阶段结束都能装到 Redmi K70 上跑，不留"最后一起联调"的坑。
