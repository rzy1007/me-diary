# 日记 App · 构建与安装说明

> 工程：`E:\dsh-productwork\diary-app`（Flutter 3.50.1 / Dart 3.14）
> 产物：`build\app\outputs\flutter-apk\app-release.apk`（约 20MB，arm64）

---

## 1. 一键构建

**双击 `build.cmd`** 即可（内部用 `-ExecutionPolicy Bypass` 调 `build.ps1`，并 `pause` 停住看结果）。

或在终端里：

```powershell
cd E:\dsh-productwork\diary-app
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

直接 `.\build.ps1` 会被系统执行策略拦住（未签名脚本），所以用 `.cmd` 包一层。

脚本里已经把下面这些环境变量都设好了，**不要**在别的 shell 里直接跑 `flutter build`（会缺 SDK 路径或写到沙箱外）。

## 2. 工具链位置

| 组件 | 路径 | 版本 |
|---|---|---|
| Flutter SDK | `E:\dsh-productwork\.tools\flutter` | 3.50.1 stable |
| JDK | `E:\dsh-productwork\.tools\android\jdk_tmp\jdk17.0.21_1` | Corretto 17.0.21 |
| Android SDK | `E:\dsh-productwork\.tools\android\sdk` | platforms 34/35/36，build-tools 34/36 |
| NDK | `...\sdk\ndk\28.2.13676358` | r28c |
| CMake | `...\sdk\cmake\3.22.1` | 3.22.1 |
| Gradle 用户目录 | `E:\dsh-productwork\.gradle` | Gradle 9.5.0 |
| Pub 缓存 | `E:\dsh-productwork\.pub-cache` | — |

**这些目录里的任何东西都不要删**：Flutter SDK、JDK、Android SDK、Gradle 缓存、Pub 缓存。删了要重新下 4GB+。

## 3. 环境变量（build.ps1 已内置）

```powershell
JAVA_HOME            = E:\dsh-productwork\.tools\android\jdk_tmp\jdk17.0.21_1
ANDROID_HOME         = E:\dsh-productwork\.tools\android\sdk
ANDROID_SDK_ROOT     = 同上
ANDROID_USER_HOME    = E:\dsh-productwork\.android   # 避免写 C:\Users\xxx\.android
GRADLE_USER_HOME     = E:\dsh-productwork\.gradle
PUB_CACHE            = E:\dsh-productwork\.pub-cache
TEMP / TMP           = E:\dsh-productwork\.tmp       # 关键
PUB_HOSTED_URL       = https://pub.flutter-io.cn
FLUTTER_STORAGE_BASE_URL = https://storage.flutter-io.cn
```

## 4. 这台机器上的坑（都已绕过，改动前先看）

1. **子进程（java.exe）只能写工作区内**：沙箱限制。所以 Flutter、Gradle home、Pub 缓存、TEMP 全部放在 `E:\dsh-productwork` 下；放在 `E:\` 根或 `C:\Users\...` 会报 `AccessDeniedException` / `FileNotFoundException`。
2. **Flutter SDK 必须"在本地解压"而不是从别处移动过来**：移动进来的目录带上了外部安全标签，java 写不进去。要重装就 `tar -xf flutter.zip -C 目标 --strip-components 1`。
3. **Maven 直连 google() 会超时**：`android/settings.gradle.kts` 与 `android/build.gradle.kts` 里已把阿里云镜像放在前面。
4. **NDK**：Flutter 默认要求 NDK 28.2.13676358，已安装；如果删了，`app/build.gradle.kts` 里注释掉 `ndkVersion` 也可以，但部分插件仍会要。
5. **lint 崩溃**：`image_picker_android` 的 Java 21 语法会让 `lintVitalRelease` 崩，`app/build.gradle.kts` 已关掉 `checkReleaseBuilds`。
6. **adb 用不了**：adb 会往 `C:\Users\...\Temp` 写日志被拒。需要连手机时先 `$env:TEMP='E:\dsh-productwork\.tmp'`，但当前 adb 仍不稳定，装 APK 建议直接拷文件到手机安装。

## 5. 签名

- keystore：`android\app\diary-release.jks`（别名 `diary`，密码见 `android\key.properties`）
- debug 与 release 共用这一个签名，所以 debug 装的包也能被 release 覆盖升级。
- **这个 jks 和密码必须单独备份**：丢了就无法覆盖升级，只能卸载重装、数据全丢。
- 密码是明文写在 `android/key.properties`（已加 `.gitignore`）。

## 6. 安装到手机

1. 把 `app-release.apk` 拷到手机（USB / LocalSend / 网盘）。
2. 手机上点开安装，允许「安装未知来源应用」。
3. 首次打开：`设置 → AI 整理` 填 API Key（地址与模型已预填默认值）。
4. 升级：直接把新 APK 覆盖安装，数据保留。

## 7. 当前实现进度

已完成（S1 + 部分 S2/S5/S6/S7）：

- 主题（暖纸 + 墨绿，跟随系统深色）、底部两 tab + 抽屉、7 个页面骨架
- SQLite 建库（entry / schedule / attachment / draft / setting）
- 记录：新建、2 秒自动草稿、归属日可改、保存回首页
- 时间线：按日分组、关键词 chips、概括、图/日程计数
- 详情：关键词、概括、正文（Markdown 渲染 + 内联图片）、日程列表、查看原文、删除
- 原文编辑：改完标「整理稿已过期」
- 首页：今天 / 未来三天 / 待确认 / 无日期 / 底部「记一笔」/ AI 完成提示条
- 日程：确认、忽略、完成、批量确认（收件箱）、手动新建与编辑
- 设置：AI 配置（地址/Key/模型 + 测试连接）、统计、图片占用与清理、隐私说明、清空数据
- 搜索：原文/整理稿/日程标题 LIKE 查询

v0.2 新增（S3 + S4 + 回收站）：

- 图片链路：相册选图（仅相册）→ 长边 2048 / JPEG 85 / 去 EXIF → 存 `media/entries/<entry_id>/` → 写 `attachment` 表 → 编辑器底部缩略条 → 详情页按 `![](att:<id>)` 位置内联渲染 → 点击全屏可缩放左右翻
- 编辑器用 `[图N]` 可读占位，存库时换回 `![](att:<id>)`；单条上限 9 张；删除图片同时删文件
- AI 整理流水线：保存后自动入队（无 Key 静默跳过）→ 串行队列 → JSON 校验 + 一次修复 → 落 `entry.ai_*` 与 `schedule`（强制 `suggested`）→ 失败标 `failed`
- AI 重跑：只替换「AI 生成且仍待确认」的日程，用户已确认/忽略/手建的不动；整理稿被用户改过时先询问
- 整理稿可编辑（详情页菜单 → 编辑整理稿），存下标 `ai_edited_by_user`
- 首页「N 条记录整理好了」提示条，点击跳时间线并清零
- 回收站：软删 30 天、恢复、彻底删除、清空；启动自检清理超期记录与孤儿图片

v0.3 新增（UI 优化）：

- AI 设置：模型不再只有 3 个写死选项。分层为「推荐 8 个（显示人话名）」「在线列表（从 {base}/models 拉，过滤掉 embedding/tts/asr/图像/视频等非聊天模型）」「手动填 id」；显示名走 `lib/data/ai_models.dart` 的 id→中文映射，带日期后缀的 id 自动拆成「通义千问 Plus · 2025-09-11」
- AI 设置：接口地址加了服务商快捷 chip（阿里云百炼 / DeepSeek / Moonshot）
- 首页右上角新增天气图标（纯图标、无文字），来源 open-meteo.com，30 分钟缓存，只画一个 WMO 天气码对应的线性图标（白天/夜间区分）
- 设置 → 天气：开关、按 IP 自动定位（ipwho.is，无定位权限）、39 个预置城市、自定义经纬度

v0.4 新增（定位修复 + 备份）：

- 天气定位**去掉 IP 猜测**（运营商出口常在外省，必错）：改成输入城市名 → open-meteo 官方地理编码（`geocoding-api.open-meteo.com`）返回候选 → 点选确认；预置城市扩到 53 个；支持手动经纬度；可清除地点
- 没设置城市时首页不显示任何天气，只显示一个「加地点」图标（点了进设置），绝不显示猜出来的天气
- 备份与导出（设置 → 备份与导出）：一个 zip 带走 `diary.json`（结构化全量，**不含 API Key**）+ `markdown/<日期>.md`（一天一份，Obsidian 可直接放 vault）+ `media/`（原图）；可选 AES-256 密码（PBKDF2-SHA256 6 万次派生，随机 salt/IV，`DEXP1` 头），导完可直接调系统分享
- 导入：选 `.diaryx`/`.zip` → 自动识别是否加密 → 只补不覆盖（同 id 跳过），回填图片计数
- 编解码是纯 Dart（`lib/data/backup_codec.dart`），本机有往返测试：`dart run tool/backup_roundtrip.dart` → 13 项全过（含错密码、空密码、篡改检测、随机性）

v0.5 新增（改名 + 图标 + 迁移）：

- App 名称改为 **Me**（`android:label`、`MaterialApp.title`、抽屉标题、设置页脚）；包名仍是 `com.tuan.diary_app`，**可覆盖安装**，数据不动
- 新图标：`tools/strip_checker.py` 抠掉源图里「烘焙进像素的假透明棋盘」（按 20px 格子 + 238/255 双色识别，逐格判断后从边缘生长），`tools/make_icons.py` 生成自适应图标（前景 108dp×5 密度 + `mipmap-anydpi-v26` XML + 暖纸底色）与传统方形/圆形图标
- 数据库升到 version 2，第一次带上真正的迁移：`entry.ai_questions`（AI 的疑问，详情页灰字显示）。`onUpgrade` 里按 `if (oldVersion < N)` 顺序追加，老段不许回头改
- 保存后提示「已保存」（Q3.7 应用内提示）

v0.5.5 新增（时间线批量删除）：

- 时间线**长按任意一条**进入多选：顶部换成多选工具条（关闭 / 已选 N 条 / 全选·取消全选 / 删除），卡片左侧出现选择圈，选中态描边换主色、底色淡染
- 多选删除一次走 `softDeleteEntry` 逐条软删，确认框写清条数与「移入回收站 30 天」；删完弹 snackbar「已删除 N 条」并给**撤销**（逐条 `restoreEntry`）
- 多选态下按系统返回键先退出多选，不退到首页（`PopScope`）
- 修掉「删一条就跳回首页」：详情页删除后由 `go('/')` 改成 `router.canPop() ? pop() : go('/')`，从时间线进去就回时间线，并补「已移入回收站 / 撤销」提示

v0.5.6 新增（日程删除 + 提示条不再挂着）：

- 日程能删了：编辑页底部新增「删除这条日程」（软删 + 删除后可「撤销」）；顺手修掉根因——首页点日程原来只在 `entryId != null` 时才跳转，抽屉里「添加日程」建的无来源日程点了没反应，等于进不去编辑页、也就删不掉。现在**点任意日程都进日程编辑页**，要跳回来源记录用编辑页里的「来自哪条记录」；「待确认」收件箱里的行也这样。
- 「已删除 N 条 / 撤销」这种提示条不再挂着不走：**Flutter 3.50 起 `SnackBar.persist` 默认等于 `action != null`，带按钮的 SnackBar 永不超时**，之前那条带「撤销」的提示会一直压在所有页面最上层，直到杀进程。新增 `lib/app/notice.dart`：MaterialApp 级 `scaffoldMessengerKey` + 一律 `persist: false` + 明确时长（普通 4s、撤销 6s）+ `NoticeObserver` 换页即收。全部页面原先的 `ScaffoldMessenger...showSnackBar` 都换成了 `Notice.show / Notice.undo`。
- 注意顺序：换页会清提示条，所以「保存后弹已保存」这类必须先 `go`/`pop` 再 `Notice.show`。

未做：

- 日程的批量操作（只做了记录）

## 8. 常用命令

```powershell
.\build.ps1                      # 出 release APK
flutter analyze                  # 静态检查（需先按第 3 节设好环境变量）
flutter test                     # 单元测试
```

## 9. 已知提示

- **SnackBar 带 action 就不会自动消失**（Flutter 3.50 的 `persist` 默认值 = `action != null`）。别直接用 `ScaffoldMessenger`，走 `lib/app/notice.dart` 的 `Notice.show / Notice.undo`。
- **别用 PowerShell 批量读改写源码**：`Get-Content`/`Set-Content` 会按系统 GBK 解码 UTF-8，中文全毁且不可逆（本项目 2026-11-27 踩过一次，9 个页面重写修复）。要批量改就用 Python 显式 `encoding='utf-8'`。

- `flutter analyze` 会报 16 条 `material.dart` 已废弃的 info（Flutter 3.50 把 Material 迁到 `material_ui` 包）。不影响构建，暂时保留。
- debug APK 有 154MB（含全部 ABI 与调试信息），**不要用 debug 包测体积**，只发 release。
- 需要看私有目录（SQLite / exports / media）时：`adb install` 同签名的 debug 包（`flutter build apk --debug --target-platform android-arm64`），
  然后 `adb exec-out run-as com.tuan.diary_app cat <path> > out`（**必须走 cmd 重定向**，PowerShell 的 `>` 会把二进制改坏）。

## 10. 真机验收记录（v0.5.2，2026-11-27）

测试机：vivo V2057A（Android 10 / API 29 / arm64-v8a / 1080×2408 / 480dpi），无 SIM，Wi-Fi 断续。
操作方式：`adb shell input tap/swipe/text` + `screencap` 逐屏截图 + ADBKeyboard 注入中文 + `run-as` 读私有目录。
截图存 `E:\dsh-productwork\.device-shots\`（01–55）。

已通过：

| 项目 | 结果 |
|---|---|
| 启动 / 抽屉 / 设置 / 各页 | 全部正常渲染（深色模式） |
| 记录 | 中文输入 → 相册选图 → `[图1]` 占位 + 缩略条 → 保存回首页（「已保存」提示） |
| 图片 | 长边 2048 / JPEG 85 落盘，两张各 87KB，详情页按位置内联，点击全屏翻页（1/2 正常） |
| AI 整理 | 真实 Key 打百炼：关键词「牙科/智齿/猫粮」、概括、整理稿（去掉「那个」「呃」）、2 条日程；「下周三」正确算成 **2026-12-02** |
| 日程 | 确认后进「更远还有 N 项」，左列显示 `12/2`；确认/忽略/完成切换正常 |
| 天气 | 城市搜索与预置城市可用；夜间月亮图标；IP 定位已移除 |
| 导出 | zip 含 diary.json / markdown/2026-11-27.md / media(2 张) / README.txt，settings 无 api_key |
| 导入 | 导出的 zip 推回手机再导入 → 「新增 1 条记录、2 条日程、2 张图片」，与导出一致 |
| 回收站 | 软删 → 剩 30 天 → 恢复 → 数据回来 |
| 名称 / 图标 | 桌面显示 **Me** + 角色图标，自适应图标圆形遮罩正常 |
| 升级迁移 | v0.4.0（DB v1）写记录 → 覆盖装 v0.5.2（DB v2）→ 记录完好，`ai_questions` 迁移无异常 |
| 覆盖安装 | v0.5.0 → v0.5.1 → v0.5.2 数据全程不丢 |

现场发现并修掉：

1. 无日期日程在「待确认」和「无日期」重复出现 → `dateless()` 只取已确认
2. 确认 12-02 的日程后首页看不到（超出未来三天）→ 新增「更远还有 N 项」折叠区（修完后头重复显示 `12月2日 · 12月2日` 也一并修）
3. 非今天的日程行看不出是哪天 → 左列显示 `12/2`，有时刻则日期进副标题
4. 统计页三张卡片被撑满整屏 → `Column(mainAxisSize.min)` + `crossAxisAlignment.start`
5. Markdown「原文」区重复贴同一批图片 → 原文里改为 `[图片]`
6. 版本号多处写死 → 收敛到 `lib/app/version.dart`

环境坑（与 App 无关）：

- 手机无 SIM；首次「测试连接」报 `Failed host lookup` 是当时手机没网，Wi-Fi 自动连上后同一操作成功
- 中文输入：`input text` 只支持 ASCII，用 ADBKeyboard（`settings put secure enabled_input_methods` 强制启用），验完已恢复搜狗并卸载
- 键盘弹出状态下 `screencap` 会写 0 字节，`am force-stop` 重启 App 后恢复，截图脚本需判空重试

