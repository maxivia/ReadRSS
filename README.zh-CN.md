# ReadRSS

## v1.0.4 正式版 · 2026-12-26

- 汇总 v1.0.4-test.1–test.4 的 RSSHub 中心、官方实例清单、手动实例选择、自定义 HTTP/HTTPS、本地网络可达优先规则及刷新历史。普通刷新不扫描公共实例。
- 刷新标题采用「更新中 0/41」至「更新中 41/41」格式，进度在前、总数在后。网络准备、必要实例检查、获取及最终保存统一折算；详细结果留在刷新历史。
- 保留原订阅、已读、收藏、缓存和设置。61 个 Lua 文件、单元测试及模拟回归通过，文石真机效果由用户验证。

## v1.0.4-test.4 · 全流程刷新进度（预发行）

- 标题仅显示总订阅数与折算进度，例如 63-0 至 63-63。联网准备、必要的本地实例检测、获取新闻和最终缓存保存全部计入。等待阶段使用有界耗时估算，不显示小数、百分号或检测明细。
- 普通刷新不扫描公共实例；详细成功失败与实际使用实例仍保存在刷新结果。空列表不因进度重复重绘。
- Lua 语法、单元测试、63 源及模拟回归通过，待文石真机验证。

## v1.0.4-test.3 · 固定实例与本地网络绑定（预发行）

- 日常全部、单源、下拉刷新及失败重试直接使用选定的 RSSHub 实例，不再预先检测公共实例、自动换公共实例。实例列表只在订阅中心设置更新，公共健康检测需手动触发。
- 自定义实例支持 HTTP / HTTPS、端口及路径前缀。可设置默认公共实例，并另外为一个或多个自定义实例绑定 Wi-Fi 名称。
- Android 原版 KOReader 通常不提供 SSID，因此可选「本地实例可达时使用」：仅在明确启用后每次刷新短暂访问一个配置的 /healthz，成功即用本地，失败则用默认。不会假装已经识别 Wi-Fi，不需要扫描公共实例。
- 普通 RSS 以及已有私人、带认证参数的订阅保留原始 URL；订阅中心新增可切换路由保存官方标准路径，实际请求使用当前实例。


## v1.0.4-test.2 · RSSHub 中心选单与失败源重刷（预发行）

RSSHub 中心将三个工具（搜索、实例选单、更新官方路由目录）与分类浏览分组。实例选单自动读取官方最新公共实例，进入时检测当前设备网络，展示可连通的实例、延迟和未连通状态；可选自动模式或手动优先实例，失败时仍自动切换。无需输入公共实例地址。刷新历史的任意记录可选择「重新扫描并刷新失败源」，只针对仍有效的失败订阅进行新一轮实例检测和实际 RSS 获取，生成新记录，保留过去的结果。

## v1.0.4-test.1 · 公共实例与刷新历史（预发行）

RSSHub 中心可以检测已订阅的全部源，也可从刷新结果单独检测失败源。检测直接读取 RSS/Atom，显示可用、失败和因限流暂未检测的分类；空订阅仍算可用。不会下载全文或图片，不改变原订阅、收藏和缓存。只有已识别的 RSSHub 实例路由才参与自动切换；普通 RSS/Atom 及携带未知或敏感参数的 URL 原样读取。公共实例取自 [RSSHub 官方文档源文件](https://github.com/RSSNext/rsshub-docs/blob/main/.vitepress/theme/components/InstanceList.vue)，包含官方演示实例和社区公开实例，不含 Folo 内部实例。每日首次使用自动更新，失败保留上次有效列表；内置 19 个地址作为离线快照。每次 RSSHub 刷新先在设备网络上并发有限地检查健康接口，再按延迟和实际 RSS 返回情况选用同一路由的可用实例；普通 RSS、私人实例或敏感 URL 不参与。RSSHub 中心提供公共实例检测、结果及手动更新列表。不永久改写 OPML，不自动发现任意第三方服务。

刷新结果保留最近 10 次已完成刷新记录（时间、成功及失败数、实际切换情况和失败详情），重启后可查看。可以从任意记录检查仍在订阅列表里的失败源，并单独或批量检测公共 RSSHub 的其他可用实例；只验证同一路由的备用地址，显示完整可用路径，不永久改写订阅。订阅管理显示公共 RSSHub、私有 RSSHub、普通 RSS 或需保留原址的 RSSHub 标识。

此版本为测试版；Lua 语法、单元与模拟回归通过，尚待 BOOX 真机网络验证。升级保留 readrss 数据目录，不需要重新导入订阅。

面向 KOReader 与电子墨水屏的中文 RSS 阅读器，基于 [QuickRSS](https://github.com/qewer33/quickrss.koplugin) 的 MIT 开源代码独立优化。非原项目、KOReader 或 RSSHub 官方产品。

> **上一测试版：** [v1.0.4-test.4 下载](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.4-test.4) · [ZIP 安装包](https://github.com/maxivia/ReadRSS/releases/download/v1.0.4-test.4/readrss.koplugin-v1.0.4-test.4.zip)
>
> **最新正式版：** [v1.0.4 下载](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.4) · [ZIP 安装包](https://github.com/maxivia/ReadRSS/releases/download/v1.0.4/readrss.koplugin-v1.0.4.zip)

## v1.0.3 正式版 · 2026-12-25

汇总 test.1–test.11 的改进，保留独立数据目录及原有订阅、收藏、已读记录。

- 墨水屏下拉刷新：顶栏提示下拉、松手更新及进度；当前订阅单独刷新，回撤取消，不重复启动网络任务。
- 正文：音量键先翻页再切换文章；独立标题字号、单行上下篇、中文混排间距优化与窄屏表格适配。
- 订阅：RSSHub 新增源立即进入筛选；菜单分类、图标、底部筛选及滚动条改进。
- 图片：按需加载、明确加载/离线/失败状态及点击重试；保留自适应内存预算与诊断日志。
- 兼容 SimpleUI 快捷操作，保留原版 16:9 卡片风格和用户设定，不强制限制每源篇数。

升级只替换插件程序，退出 KOReader 后保留 `koreader/readrss/` 数据。正式版基于已发布的 test.11；自动化回归覆盖 48 个 Lua 文件语法、单元测试及模拟流程。不同设备的触摸与原生渲染仍可能存在差异。

## v1.0.3-test.11 墨水屏下拉反馈（预发行）

- 下拉时顶栏显示「↓ 下拉更新 · 全部/订阅名称」，达到触发距离显示「↑ 松手更新」；回撤取消，快划及慢拖松手均支持。
- 释放后顶栏显示刷新范围与进度；完成后恢复原标题。刷新中不会重复启动网络任务。
- 使用原生 TitleBar 局部刷新，仅在阶段变化时更新，无逐帧动画或额外定时器，保留原版布局。
- 48 个 Lua 文件语法检查、全部单元测试及完整模拟回归通过；待文石真机验证。

## v1.0.3-test.10 单源下拉刷新（预发行）

- 新闻列表内下拉刷新；选择某个订阅源时只刷新该源，全部视图则刷新全部订阅。空列表也支持下拉。
- 选中订阅时，菜单提供「刷新当前订阅」和「刷新全部订阅」。刷新中重复下拉只提示，不重复发起请求。
- 单源刷新仅修剪该源缓存，其他源内容不受影响；失败重试保持原范围。左右翻页和正文阅读逻辑不变。
- 46 个 Lua 文件语法检查、全部单元测试和完整模拟回归通过；待文石真机验证。原数据目录保持不变。

## v1.0.3-test.9 订阅源列表与筛选（预发行）

- 订阅源管理对话框预留 KOReader 原生纵向滚动条宽度，移除多余的底部横向滚动条；长名称和网址限制在行内。
- 新增或删除订阅后重新计算滚动范围，保留有效纵向位置。
- 筛选实时读取当前订阅文件并合并去重缓存源，RSSHub 新订阅即使尚无新闻也可立即选择。
- 45 个 Lua 文件语法检查、单元测试和完整模拟回归通过；仍需文石真机验证。保留 test.8 图片状态、内存保护及独立数据目录。

## v1.0.3-test.8 正文图片状态与自适应预算（预发行）

- 正文图片已开启时，后台待获取/获取中显示「加载图片中…」；离线或失败时更新状态，点击可仅重试图片。已缓存但受总预算保护的图片显示「点击查看图片」，不再误报未内嵌。
- 内存充足且进程 RSS 较低时，文章内嵌总图片预算由 1200 万像素提高至最多 2400 万；低内存与单张图片解码上限保持不变，不代表无限制加载。
- 重复封面在计入预算前去除，避免无意义的重复内嵌与提示。保留原始缓存、正文表格修复及之前的菜单和翻页。
- 模拟测试覆盖离线、成功、失败、重试和内存档位；文石真机仍需复测。

## v1.0.3-test.7 正文表格适配（预发行）

- 修复窄屏新闻表格日期与数字串列：把表格转换为逐行的单列记录，常规表头自动对应字段名，长内容自然换行，不再让多个窄列互相覆盖。
- 合并单元格、嵌套或不规则表格使用按原内容顺序的块布局，避免错误映射；保留原有表格正文、链接和图片，不修改文章缓存。
- 表格内自然左对齐，普通正文继续两端对齐；保留 test.6 的分组菜单和无反显筛选。
- 通过 Lua 回归和桌面 MuPDF 渲染验证，待文石真机复测。

## v1.0.3-test.6 主菜单分组与无闪黑筛选（预发行）

- 左下筛选恢复原版 20 pt 粗体与原生按钮内边距；保留真实订阅源名称及状态、长名称单行省略、固定分页箭头。
- 仅取消左下筛选按钮按压时的黑色反显，不更改 KOReader 全局闪烁或正文局部刷新设置。
- 主菜单移除重复的「今日新闻」「全部新闻」，统一在筛选入口切换。
- 主菜单有四组不可点击标题：刷新与诊断、订阅、缓存管理、设置与关于。清理已读、删除收藏、清空缓存同组，设置与关于置底。
- 其他功能、订阅及缓存不变；模拟测试通过，待真机验证。

## v1.0.3-test.5 菜单和筛选布局（预发行）

- 主菜单改为分组双列，各操作有黑白图标，当前新闻范围有勾选标记；设置和阅读设置行也统一图标。
- 筛选新闻对话框区分日期范围、未读/收藏及订阅源，每项有图标和选中状态。
- 左下角显示真实订阅源名称与状态，例如「IT之家 · 未读」，不再显示「单个订阅源（未读）」。长名称仅截断名称，固定预留分页箭头空间。
- 保留 test.4 两端对齐与翻页逻辑，不修改订阅或缓存。
- 通过模拟回归，待文石真机验证。

## v1.0.3-test.4 混排间距修复（预发行）

- 恢复正文两端对齐。针对 MuPDF 只拉伸普通空格的行为，给相邻汉字添加极细可伸缩间距，并让中英文交界的已有空格保持自然宽度。
- 只处理渲染副本；订阅和缓存正文不修改，链接、代码、标签、实体原样保留。生成的间距节点有上限，避免极长正文额外占用大量内存。
- 保留 test.3 的音量键逐页翻正文、边界切换、独立标题字号与 test.2 兼容修复。
- 通过 Lua 模拟回归以及桌面 MuPDF 中英混排渲染验证；Leaf5 真机仍需复测。

## v1.0.3-test.3 正文翻页与标题字号（预发行）

- 音量键优先逐页阅读当前正文；到末页后再按下一页才打开下一篇。首页按上一页则进入上一篇末页。底部上下篇按钮仍可直接切换文章。
- 阅读设置新增独立「标题字号」：默认 26 pt，正文字号保持原设置，文章标题不再使用默认 H1 倍率。可在正文左上角齿轮调整，保留已选字体与行距。
- 正文默认自然左对齐，不再为两端对齐拉大中英混排的词间空格；图片居中不变。
- 保留 test.2 的旧版测宽兼容、内存优化和诊断日志，不改动现有订阅目录。
- 自动化测试覆盖多页、单页、正反向与边界；文石真机仍需复测。

## v1.0.3-test.2 正文兼容性修复（预发行）

修复部分 KOReader 版本点击正文时，底部上一篇/下一篇标题调用不存在的 `TextWidget.getTextWidth` 而触发 Lua 崩溃。旧版回退到已有的 TextWidget 实例测宽接口，并在测量后释放临时控件；继续保留单行标题、省略号、音量键切换和原阅读界面。保留 test.1 的细化日志。新增旧版无静态测宽接口的回归测试，同时验证新版静态接口和异常回退。真机仍需复测。

## v1.0.3-test.1 正文崩溃诊断版（预发行）

适用于在文石等 Android 墨水屏设备上，新闻列表正常、点开正文时 KOReader 闪退的情况。此版本用于定位问题，并非已经验证修复的正式版本。

- 细化正文日志：缓存读取、字体与导航栏、HTML 构建、原生渲染、后台任务、重排和内存统计。
- 保留上一轮日志，避免重启覆盖关键崩溃现场。
- 捕获正文打开过程的 Lua 异常，保留订阅和缓存；原生崩溃或系统杀进程仍需结合日志定位。
- 30 个 Lua 文件通过语法检查，并通过模拟回归测试；文石真机验证待完成。

### 安装与反馈

1. 完全退出 KOReader，备份并替换 `koreader/plugins/readrss.koplugin`，不要删除 `koreader/readrss/`。
2. 打开 ReadRSS，点开一条此前导致闪退的新闻。
3. 闪退后不要重开 KOReader，使用文石文件管理器查看 `koreader/readrss/readrss-startup.log`；若已经重启，可查看 `readrss-previous.log`。
4. 把日志、设备型号、KOReader 版本和操作步骤发给维护者；如需回退，只替换插件为 v1.0.2，不必删除数据。

以上测试版为历史 GitHub Pre-release；当前正式版见页面顶部。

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

ReadRSS is an independent MIT-licensed fork of QuickRSS for KOReader and e-ink devices. The v1.0.3 plugin uses its own `readrss/` data directory, disk-backed article bodies, adaptive concurrency, bounded image decoding, and independent actions. Manually copy your own OPML, settings and optional cache from `quickrss/` to `readrss/` while KOReader is closed. The original data directory is never changed.

## 技术参考

- [KOReader ImageWidget](https://github.com/koreader/koreader/blob/master/frontend/ui/widget/imagewidget.lua) — native crop-to-fit and explicit buffer release.
- [KOReader HtmlBoxWidget](https://github.com/koreader/koreader/blob/master/frontend/ui/widget/htmlboxwidget.lua) — release previous widgets before rebuilding.
- [Android memory management](https://developer.android.com/topic/performance/memory) — adaptive resource limits and low-memory kills.
- [KOReader OOM report](https://github.com/koreader/koreader/issues/13998) — low-RAM cache pressure.

## 数据与许可

[RSSHub 官方路由目录](https://docs.rsshub.app/routes.json)，由 [RSSHub](https://github.com/DIYgod/RSSHub) 生成。内置目录快照仅含公开路由元数据，不含正文、用户设置或私人订阅。原项目 Copyright (c) 2026 qewer33，MIT License。保留原始 LICENSE；RSSHub 元数据来源和 AGPLv3 许可文本随包包含于 `readrss.koplugin/readrss/data/RSSHub-LICENSE.txt`。
