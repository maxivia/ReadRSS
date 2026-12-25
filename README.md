# ReadRSS

面向 KOReader 与电子墨水屏的中文 RSS 阅读器，基于 [QuickRSS](https://github.com/qewer33/quickrss.koplugin) 的 MIT 开源代码独立优化。非原项目、KOReader 或 RSSHub 官方产品。

> **正文兼容性修复测试版：** [v1.0.3-test.2（预发行）](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.3-test.2)，修复旧版 KOReader 缺少 `TextWidget.getTextWidth` 导致点击正文闪退的问题，已通过兼容性模拟回归；[安装和诊断说明](https://github.com/maxivia/ReadRSS/blob/v1.0.3-test.2/README.md)。待真机复测，Storefront 正式版仍为 v1.0.2。

## v1.0.2 独立数据与内存优化

- 程序目录 `plugins/readrss.koplugin`，数据目录 `koreader/readrss/`，不会自动读取、移动或覆盖 `quickrss/`。
- 新闻全文按篇保存到磁盘 `bodies/`；列表仅加载小型索引，阅读时加载当前正文。保留原来的订阅数量、文章保留设置和收藏。
- 封面只解码一次、只渲染当前页；图片先检查尺寸、格式与当前 RAM，超预算时用原图链接/单图预览替代，不删除正文。
- 内存充足时最多三并发，内存紧张时自动降为两或一；封面和正文下载等较重任务不叠加。
- 重新排版前释放旧 HTML 控件和原生图像缓冲；关闭阅读器后释放正文及界面内存。Lua 报错记录到 `readrss/readrss-startup.log`，关于页显示可用内存和进程 RSS。
- 独立 ReadRSS 快捷操作，同时在原 QuickRSS 未启用时兼容旧 SimpleUI 快捷操作。
- 保留今日/全部新闻、RSSHub 官方目录、音量键切换、单行导航、中文界面和 16:9 卡片样式。

## 安装与旧数据迁移

1. 完全退出 KOReader，备份旧程序目录。
2. 如已有 ReadRSS v1.0.0 / v1.0.1，需要复制旧 `koreader/quickrss/` 文件夹中的 `feeds.opml`、`settings.lua` 到新建的 `koreader/readrss/`。如需保留旧收藏和历史，也复制 `cache.lua`（可含 `cache.lua.old`）与 `images/`；不要移动或删除旧文件夹。
3. 下载 Release ZIP，解压，将 `readrss.koplugin` 放入 `plugins/`，替换旧 ReadRSS 的程序目录。旧改版 `quickrss.koplugin` 可移出插件目录。原版 QuickRSS 可以继续独立存在，但旧快捷动作会对应原版。
4. 重启，从 ReadRSS 或 SimpleUI 的 ReadRSS 新闻/今日新闻进入。复制了旧 cache.lua 时首次打开会将正文转换为独立磁盘文件，可能较慢；以后仅载入索引。若旧 cache 很大，建议先只复制订阅和设置，在内存充足时再复制缓存。旧数据不会被自动修改。
5. 如出现崩溃，请提供 `koreader/readrss/readrss-startup.log`；Lua 保护不能捕捉 Android 系统强杀或所有原生异常，需要真实设备验证。

## English

ReadRSS is an independent MIT-licensed fork of QuickRSS for KOReader and e-ink devices. The v1.0.2 plugin uses its own `readrss/` data directory, disk-backed article bodies, adaptive concurrency, bounded image decoding, and independent actions. Manually copy your own OPML, settings and optional cache from `quickrss/` to `readrss/` while KOReader is closed. The original data directory is never changed.

## 技术参考

- [KOReader ImageWidget](https://github.com/koreader/koreader/blob/master/frontend/ui/widget/imagewidget.lua) — native crop-to-fit and explicit buffer release.
- [KOReader HtmlBoxWidget](https://github.com/koreader/koreader/blob/master/frontend/ui/widget/htmlboxwidget.lua) — release previous widgets before rebuilding.
- [Android memory management](https://developer.android.com/topic/performance/memory) — adaptive resource limits and low-memory kills.
- [KOReader OOM report](https://github.com/koreader/koreader/issues/13998) — low-RAM cache pressure.

## 数据与许可

[RSSHub 官方路由目录](https://docs.rsshub.app/routes.json)，由 [RSSHub](https://github.com/DIYgod/RSSHub) 生成。内置目录快照仅含公开路由元数据，不含正文、用户设置或私人订阅。原项目 Copyright (c) 2026 qewer33，MIT License。保留原始 LICENSE；RSSHub 元数据来源和 AGPLv3 许可文本随包包含于 `readrss.koplugin/readrss/data/RSSHub-LICENSE.txt`。
