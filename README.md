# ReadRSS

An independent, e-ink-friendly RSS reader for KOReader, based on [QuickRSS](https://github.com/qewer33/quickrss.koplugin). Designed for reading news on devices such as BOOX.

[Full Chinese documentation](https://github.com/maxivia/ReadRSS/blob/main/README.zh-CN.md)

## Downloads

- [Stable v1.0.3](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.3)
- [Latest test build v1.0.4-test.4](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.4-test.4)
- [Test ZIP](https://github.com/maxivia/ReadRSS/releases/download/v1.0.4-test.4/readrss.koplugin-v1.0.4-test.4.zip)

## Features

- Today and all-news views, per-source filters, and pull-to-refresh.
- Clean card layout and article typography optimized for e-ink.
- Page-turn volume keys, customizable title and body fonts, lazy-loaded images, reading history and favorites.
- Chinese UI, SimpleUI shortcuts, and independent settings and subscription storage.

## New in the test build

- Unified refresh progress: the count stays first (for example, 63-0 to 63-63), with rounded progress across network preparation, feed retrieval and final saving. No public-instance scan or internal counts in the refresh header.

- RSSHub public-instance catalog updated in the settings screen. Normal refreshes use the selected instance directly, with no public-instance preflight. Ordinary RSS and existing private or protected URLs stay unchanged.
- A grouped RSSHub center with a public-instance picker, latency and availability indicators, fixed default selection, custom HTTP/HTTPS instances, and optional network-based local override.
- Wi-Fi name bindings on supported devices, or an opt-in short check of a single local instance when the SSID is unavailable (including stock Android). Choose a public default for use away from home.
- Ten recent refresh records are retained locally. Retry failed subscriptions directly from a record, or check alternate RSSHub paths.
- Subscription type labels. Original subscriptions, reading records and favorites are preserved.

## Installation

1. Exit KOReader and back up the old plugin folder.
2. Unzip the release into the KOReader plugins directory as `readrss.koplugin`.
3. Keep your existing `koreader/readrss/` data directory. Do not reimport existing subscriptions.
4. Restart KOReader and open ReadRSS from the plugin menu or a SimpleUI shortcut.

Test releases are optional and are not the stable build. Automated syntax, unit and simulated regression tests are run before release; physical e-ink testing is still needed.

## License and credits

MIT license. Original QuickRSS by qewer33. RSSHub route metadata and the public instance list come from [RSSHub documentation](https://github.com/RSSNext/rsshub-docs); bundled attribution is retained. This is not an official KOReader or RSSHub product.
