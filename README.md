# ReadRSS

面向 KOReader 与电子墨水屏的中文 RSS 阅读器，基于 [QuickRSS](https://github.com/qewer33/quickrss.koplugin) 的 MIT 开源代码独立优化。

- 今日／全部新闻分页、原版 16:9 卡片，部分页正常间距。
- 三并发后台更新、限流保护、取消、离线缓存和按需图片。
- 过滤空新闻、单行上下篇按钮、Android 音量键切换文章。
- 官方 RSSHub 路由目录、按分类搜索、按天后台更新、订阅测试。
- SimpleUI 原有快捷动作兼容。

## 安装
将 release ZIP 内的 `quickrss.koplugin` 文件夹置于 KOReader 的 `plugins/`，
重启后在搜索菜单打开 ReadRSS。升级前退出 KOReader 并备份旧插件。
内部插件 ID 与数据目录保留 `quickrss` 以兼容现有用户的 OPML、收藏、缓存及快捷动作。
请勿把本项目与原 QuickRSS 的更新源混用。

## 数据来源
[RSSHub 官方路由目录](https://docs.rsshub.app/routes.json)，由
[RSSHub 项目](https://github.com/DIYgod/RSSHub) 生成。内置快照仅保存元数据，
不包含新闻正文、用户配置、用户订阅记录或可执行的第三方代码。

## 许可
原项目 Copyright (c) 2026 qewer33，MIT License，保留原始 LICENSE。
ReadRSS 独立增强版并非原作者的官方发行版。RSSHub 路由元数据来自上游项目，
保留其原始来源和许可声明；不包含上游 RSSHub 服务端实现。

上游 RSSHub 项目使用 GNU AGPLv3；目录快照的来源与上游许可文本随包包含于
`quickrss.koplugin/modules/data/RSSHub-LICENSE.txt`。
