# Me · 语音日记

一个 Android 单机日记 App：**说话 → 自动整理成文章 → 顺手把所有日程抽出来**。

打开就能记，输入框直接用手机输入法的语音键说话，省掉一个字一个字打。存下之后 AI 在后台把口语整理成能读的文章（去掉语气词、合并碎句、补标点），同时把「下周三去洗牙」「明天下午三点开会」这类安排抽成日程，进入首页的「今天 / 未来三天 / 待确认」。

界面是暖纸底色 + 墨绿，两页（首页 / 时间线）加一个抽屉，正文 17sp、行高 1.7。

## 特点

- **记录**：正文 + 可选图片（最多 9 张，按插入位置内联显示，可全屏缩放左右翻）、归属日可改、2 秒自动草稿
- **AI 整理**：Markdown 整理稿与原文并存；原文随时可改可看，改过会标「整理稿已过期」；整理稿也能手改，改完再重跑会先问一句
- **日程**：AI 抽出来的一律先进「待确认」，手动添加的直接生效；支持今天 / 明天 / 选日期 / 无日期、起止时间、地点、备注；可确认、忽略、完成、删除（带撤销）
- **时间线**：按日分组；长按任意一条进入多选，可全选后批量删除（进回收站，30 天可恢复）
- **回收站**：软删 30 天，可恢复、可彻底删除、可一键清空
- **备份与导出**：一个 zip 带走 `diary.json` + 每天一份 Markdown（丢进 Obsidian 就能用）+ 原图；可选 AES-256 密码；导入是「只补不覆盖」
- **天气**：首页右上角只放一个线性天气图标，可在设置里搜城市
- **深色模式**：跟随系统

## 数据与隐私

- **没有后端**。所有记录、图片、日程都存在手机本机的 SQLite 与私有目录里，App 不做账号、不做云同步、不接统计 SDK
- **唯一的外发点**：点「AI 整理」时，**这一条记录**的正文（图片替换成 `[图片]` 占位）会发送到**你自己配置的** OpenAI 兼容接口（默认阿里云百炼）。API Key 以明文存在本机设置表里，不会被导出
- 因此本仓库**不含任何密钥、签名证书或密钥库**（`key.properties`、`*.jks` 都已在 `.gitignore` 中）

## 技术栈

Flutter 3.50 / Dart 3.14，Material 3，手写 SQLite DDL（无代码生成）：

| 用途 | 依赖 |
| --- | --- |
| 路由 | `go_router` |
| 本地库 | `sqflite` + `path_provider` |
| 图片 | `image_picker` + `image`（长边 2048、JPEG 85、去 EXIF） |
| 网络 | `http` |
| 备份 | `archive` + `pointycastle` + `crypto`（纯 Dart zip 与 AES） |
| 其它 | `intl` `share_plus` `file_picker` |

数据库当前是 **version 2**，`onUpgrade` 按 `if (oldVersion < N)` 顺序追加迁移。

## 目录

```
lib/
  app/        router、shell、theme、version、notice（全局提示条）
  data/       store（SQLite）、ai（客户端/队列）、ai_models、weather、
              backup、backup_codec、media、prompt
  pages/      home / timeline / detail / editor / article_edit / raw_edit /
              schedule_edit / inbox / trash / backup / settings / ai_config /
              weather_config / stats / search
  widgets/    common（卡片、日程行）、rich_body（Markdown-lite + 内联图片）
  util/       fmt（日期/时间）、ulid
tool/         backup_roundtrip.dart（备份往返测试）、bench_models.dart（模型测速）
tools/icons/  生成自适应图标与线稿图标的 Python 脚本
docs/         可行性、设计、数据表、提示词、组件、构建与真机验收记录
```

## 自己构建

需要 Flutter 3.50+、JDK 17、Android SDK（platform 34/35/36、NDK 27+）。

```bash
flutter pub get
flutter build apk --release --target-platform android-arm64
```

签名：在 `android/key.properties` 里填自己的 keystore 信息（本仓库不提供），格式：

```properties
storePassword=...
keyPassword=...
keyAlias=...
storeFile=...jks
```

`build.ps1` / `build.cmd` 是作者本机的一键构建脚本，里面写死了本机的工具链路径，**换机器要把路径改掉**，或者直接用上面的 `flutter build apk`。

## 文档

- [可行性](docs/diary-app-feasibility.md) · [需求问答](docs/diary-app-questions.md) · [界面与交互设计](docs/diary-app-design.md)
- [数据表](docs/diary-app-schema.sql) · [AI 提示词](docs/diary-app-prompt.md) · [组件拆分](docs/diary-app-components.md)
- [构建与真机验收记录](docs/diary-app-build.md)

## 说明

个人项目，按自己需要长出来的东西：不做多人协作、不做云同步、不做编辑历史。AI 整理依赖上游模型，内容由上游生成，可能不符合预期。

仓库里不放 APK（不想让二进制进版本库），装包在 [Releases](https://github.com/rzy1007/me-diary/releases) 里下载；想自己构建也行，见上一节。

## 下载安装

- **Releases** 里有编译好的 `Me-v0.5.6-arm64.apk`（约 23.5 MB），只支持 **arm64 手机（Android 8.0 以上）**，近几年的小米 / 华为 / OPPO / vivo / 三星都行。
- 装完先去 **设置 → AI 配置** 填自己的 API Key（阿里云百炼的 `sk-...`，OpenAI 兼容模式），填完点「测试」。不填也能记录，只是没有 AI 整理和日程抽取。
- 仓库不含签名证书，所以**自己重新打包的 APK 不能覆盖安装**官方包（签名不同），要先卸载；自己长期用建议换成你自己的 keystore。

## 许可证

[MIT](LICENSE)：代码随便用、随便改，作者不承担任何责任。

仓库里**不含任何 API Key、签名证书或备份文件**；你在 App 里填的 Key 只以明文存在自己手机的本地设置表里，不会上传。

