# ReadRSS

面向 KOReader 与电子墨水屏的中文 RSS 阅读器，基于 [QuickRSS](https://github.com/qewer33/quickrss.koplugin) 的 MIT 开源代码独立优化。

- 今日／全部新闻分页、原版 16:9 卡片，部分页正常间距。
- 三并发后台更新、限流保护、取消、离线缓存和按需图片。
- 过滤空新闻、单行上下篇按钮、Android 音量键切换文章。
- 官方 RSSHub 路由目录、按分类搜索、按天后台更新、订阅测试。
- SimpleUI 原有快捷动作兼容。

## 安装
从 v1.0.1 起，插件 ID 为 `readrss`，安装包根目录为 `readrss.koplugin`。
首次从 QuickRSS / ReadRSS v1.0.0 迁移：退出 KOReader，备份并将旧
`plugins/quickrss.koplugin` 移到 plugins 外（也可先在插件管理中禁用旧插件并重启）。
保留 `koreader/quickrss/` 数据目录，包含订阅、收藏、缓存、设置和图片。
安装 release 中的 `readrss.koplugin` 后重启，原 SimpleUI 快捷操作 ID 不变。
不要同时启用旧 QuickRSS 与 ReadRSS；ReadRSS 会检测并提示禁用旧插件。
此后使用 Storefront 或本仓库 Release 更新 ReadRSS，不要更新原版 QuickRSS。

## English
ReadRSS is an independent MIT-licensed fork of QuickRSS, optimized for KOReader and e-ink devices.
Install the `readrss.koplugin` folder from the release ZIP into KOReader's plugins directory.
When migrating from QuickRSS or ReadRSS 1.0.0, disable or move the old `quickrss.koplugin`
outside the plugin directory first. Keep the existing `quickrss/` data directory.
The legacy dispatcher actions (SimpleUI shortcuts) are retained. Do not run both plugins together.

## 数据来源
[RSSHub 官方路由目录](https://docs.rsshub.app/routes.json)，由
[RSSHub 项目](https://github.com/DIYgod/RSSHub) 生成。内置快照仅保存元数据，
不包含新闻正文、用户配置、用户订阅记录或可执行的第三方代码。

## 许可
原项目 Copyright (c) 2026 qewer33，MIT License，保留原始 LICENSE。
ReadRSS 独立增强版并非原作者的官方发行版。RSSHub 路由元数据来自上游项目，
保留其原始来源和许可声明；不包含上游 RSSHub 服务端实现。

上游 RSSHub 项目使用 GNU AGPLv3；目录快照的来源与上游许可文本随包包含于
`readrss.koplugin/readrss/data/RSSHub-LICENSE.txt`。
