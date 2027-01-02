# ReadRSS

## v1.0.7.1 — RSSHub native access credentials

Custom instances support no authentication, legacy path keys, native `key=`, and route-specific `code=` (recommended). The latter computes the RSSHub-compatible MD5 of the upstream route pathname followed by the instance key; the master key is not written to saved subscription URLs. Health checks, reachability selection, refresh and subscription tests use the selected instance's credentials. Existing path-key profiles, subscriptions and cache remain intact. Route codes are reusable bearer credentials for their route; use HTTPS and a strong random key. Test new instances before retiring the existing endpoint.

[Download v1.0.7.1](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.7.1) · [Optional Android companion v1.0.7](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.7)

## New in v1.0.7 (stable)

- Optional **ReadRSS HTTP/3** companion for Android arm64 (Android 10+): the KOReader plugin stays lightweight. Download and install the companion APK once, in addition to updating the plugin ZIP. If BOOX automatically freezes new apps, unfreeze this helper in App Management.
- For a selected custom HTTPS RSSHub, ReadRSS automatically uses the authenticated local companion, with traditional HTTPS as a bounded fallback. Local HTTP instances keep their existing priority. No VPN, global proxy, background notification, or recurring manual action is required. HTTP/3 itself depends on network/server support.
- The companion binds only to loopback, authenticates requests with an ephemeral token obtained through Android Binder, restricts each session to the selected hostname, validates HTTPS certificates against system CA roots, and does not upload diagnostics. Maximum two concurrent fetches and 8 MiB per response.
- Verified on BOOX Leaf5 (Android 13) with Clash off: final candidate remote refresh 19/19 in 28 seconds, every response via HTTP/3; automatic local refresh 19/19 in 18 seconds.

[Download v1.0.7 and optional Android arm64 companion](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.7)

## New in v1.0.7-test.6 (pre-release)

- Revert the experimental Turbo compatibility fallback from test.5: physical BOOX testing showed a hostname-verification incompatibility and long delays. Restore the test.4 network path and keep its diagnostic report. No security verification is disabled. The original network handshake issue remains under investigation.

## New in v1.0.7-test.4 (pre-release)

For device-side investigation only. Refresh feeds and share the diagnostic report with sanitized TCP/TLS/HTTP timings and worker concurrency. No automatic upload. 45 unit/data and 54 simulated integration checks passed; physical device investigation pending.

An independent, e-ink-friendly RSS reader for KOReader, based on [QuickRSS](https://github.com/qewer33/quickrss.koplugin). Designed for reading news on devices such as BOOX.

[Full Chinese documentation](https://github.com/maxivia/ReadRSS/blob/main/README.zh-CN.md)


## New in v1.0.7-test.3 (pre-release)

- Edit custom RSSHub addresses and optional path access keys separately; keep the default instance and local reachability rules on edits. Keys are masked in settings and diagnostic reports.
- Private HTTPS instance refresh starts with two concurrent requests and reduces to one after a reset. A bounded TLS 1.2 retry handles transient resets without retrying HTTP errors.
- Add a manual instance connection check. Retains prior retention, caching, and subscription behavior.
- 44 unit/data checks and 53 simulated integration checks passed; physical BOOX network testing is pending.

## v1.0.7-test.2 (previous pre-release)

- One rolling article retention window, default 15 days (Settings → Cache management, adjustable from 1 to 365 days). Uses publication date, or first fetch time for undated/invalid dates. No per-feed article-count cap. Starred articles are exempt. The feed server still determines available history; this is local retention, not backfill.
- Reuse disk-cached covers and inline images across sessions. Preserve original HTML image URLs, resolve lazy/relative image sources, repair corrupt cache files, and download each missing image separately with a bounded deadline. A failed image does not block the rest; tapping an unloaded image retries just that URL.
- Checked atomic index replacement and copy-on-write article bodies prevent cleanup when open, write, flush, close, rename or supported sync operations fail. Recover a valid legacy index backup; refuse to overwrite an unreadable index.
- Remove expired article bodies and orphaned media after saving the index; keep favorite/shared media and existing memory/pixel limits. A short grace period protects in-flight downloads.

75 Lua files syntax-checked; 39 unit and 52 simulated integration checks passed. Physical BOOX testing is pending. Back up the local ReadRSS data before first use if older non-starred articles matter.

## Downloads

- [Pre-release v1.0.7-test.6](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.7-test.6)
- [Test ZIP v1.0.7-test.6](https://github.com/maxivia/ReadRSS/releases/download/v1.0.7-test.6/readrss.koplugin-v1.0.7-test.6.zip)

- [Pre-release v1.0.7-test.4](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.7-test.4)
- [Test ZIP v1.0.7-test.4](https://github.com/maxivia/ReadRSS/releases/download/v1.0.7-test.4/readrss.koplugin-v1.0.7-test.4.zip)

- [Pre-release v1.0.7-test.3](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.7-test.3)
- [Test ZIP v1.0.7-test.3](https://github.com/maxivia/ReadRSS/releases/download/v1.0.7-test.3/readrss.koplugin-v1.0.7-test.3.zip)
- [Previous pre-release v1.0.7-test.2](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.7-test.2)
- [Test ZIP](https://github.com/maxivia/ReadRSS/releases/download/v1.0.7-test.2/readrss.koplugin-v1.0.7-test.2.zip)

- [Previous stable v1.0.6](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.6)
- [Previous stable ZIP](https://github.com/maxivia/ReadRSS/releases/download/v1.0.6/readrss.koplugin-v1.0.6.zip)
- [Previous stable v1.0.5](https://github.com/maxivia/ReadRSS/releases/tag/v1.0.5)

## Features

- Today and all-news views, per-source filters, and pull-to-refresh.
- Clean card layout and article typography optimized for e-ink.
- Page-turn volume keys, customizable title and body fonts, lazy-loaded images, reading history and favorites.
- Chinese UI, SimpleUI shortcuts, and independent settings and subscription storage.

## New in v1.0.6 (stable)

This release packages the v1.0.5 subscription consistency fixes under a new version so update managers can detect the upgrade. No reset or migration from QuickRSS is required; existing ReadRSS data is preserved.

- One authoritative subscription list: filters, refresh scopes, imports, catalog additions, and failed-source unsubscribe use the original subscription URL.
- Unsubscribed sources and their news disappear immediately from active filters and ordinary news, even when old cache exists. Favorites, read state and refresh history are retained.
- Distinct subscriptions with the same name stay separate, and an article shared across feeds retains its memberships without duplicate copies.
- Recognized public RSSHub aliases are deduplicated on new imports/additions; private or authenticated URLs and previously saved subscriptions are not silently rewritten.
- Legacy cache entries are mapped only when a unique current name matches. Ambiguous entries remain cached and are restored to active views after a matching refresh.
- 72 Lua files syntax-checked; 32 unit and 51 simulated integration checks passed. Physical BOOX testing is pending.

## v1.0.5 original release

- Fixed full-screen ReadRSS main menu with five actions; no moveable popup. Child pages return to the existing parent.
- Refresh Results → Unsubscribe failed feeds: choose one feed and confirm. Removes only the selected subscription URL, with downloaded articles, favorites and refresh history retained.
- Includes all v1.0.5 pre-release improvements: simplified settings, live refresh results, RSSHub instance selection and local reachability, per-feed diagnostics and local parameter history.
- 70 Lua files checked; 31 unit and 50 simulated integration checks passed. The new UI still needs physical BOOX verification.

## New in v1.0.5-test.5 (pre-release)

- Keep the original ReadRSS popup underneath Refresh Results, Subscription Management, Settings, and nested screens.
- Closing a child reveals its existing parent, even if a device does not call the close callback. Tap outside the parent to dismiss it. Starting a refresh or retry closes it.
- No subscription, network, cache, or reading layout changes. 70 Lua files checked; 31 unit and 49 simulated integration checks passed. Physical BOOX testing is pending.

## New in v1.0.5-test.4 (pre-release)

- Parameter configuration is visible on parameterized routes from the start; save supported IDs or keywords locally before subscribing, or select recent values to prefill.
- Restore official required/optional server configuration details and browser dependencies, including an offline fallback for existing cached catalogs. Credentials still belong in the RSSHub server configuration.
- Closing subscription management, settings, or refresh results returns to the dismissible ReadRSS menu; About stays above the parent menu.
- 70 Lua files checked; 31 unit and 49 simulated integration checks passed. Physical BOOX testing is pending.

## New in v1.0.5-test.3 (pre-release)

- Feed requests have longer bounded socket, transfer, and worker timeouts, without public-instance scans or timeout retry storms.
- One optional local-instance availability check replaces Wi-Fi-name bindings. The saved default is used if the local instance is unavailable. Existing addresses are preserved; old name-only rules are not automatically enabled.
- Refresh results show actual planned endpoints, returned/readable/new article counts, cache status when available, and local selection reasons. Share a bounded diagnostic report explicitly through the device, or copy/save it locally.
- Frequently used non-secret RSSHub route parameters are remembered on the KOReader device after a confirmed subscription addition. Matching routes offer editable recent values, with clear controls. No account sync, saved credentials, or automatic external reporting.
- 69 Lua files checked; 31 unit and 46 simulated integration checks passed. Physical-device verification is still required.

## New in v1.0.5-test.2 (pre-release)

- Live refresh results share the home progress calculation and show actual success/failure counts and endpoints; update only while visible and transition automatically to final or stopped results.
- Retry and pruning are limited to successfully updated source scopes, including deferred retention when reading. Failed or unrelated sources keep cached news. Disk or redraw errors cannot strand an active refresh.
- Keep last completed public-instance latency measurements in the session, clearly labelled as previous measurements. No automatic public scans during news refresh; cancelled catalog checks do not consume the daily refresh.
- Prevent duplicate ReadRSS windows and stale thumbnail repaints/asset callbacks. Pinned reading bodies are protected, and reader-construction failures return to the feed list.
- Apply the same custom DNS preference inside workers for feed, catalog, health and test requests. No additional settings or data migration.

## New in v1.0.5-test.1 (pre-release)

- Five main-menu actions; four settings categories; shared persistent reading and display preferences.
- Unified subscription management with manual RSS, searchable RSSHub catalog and local OPML import/export. Imports merge without replacing existing subscriptions.
- Latest refresh result opens directly and records the actual RSSHub endpoint(s), including a configured local HTTP instance.
- Choose an exact instance and retry only eligible failed RSSHub subscriptions, without changing saved defaults or original source URLs. Generic and protected/private fixed sources are not rerouted.
- Normal refreshes never scan public instances. An explicit latency check is next to the public list. Original-address mode and local overrides are mutually exclusive at runtime.
- Restore standard per-feed timeouts and prevent two slow routes from disabling every later route. Explicit HTTP 429 backoff remains.

## New in v1.0.4

- Unified refresh progress: progress comes first (for example, 0/41 to 41/41), with rounded progress across network preparation, feed retrieval and final saving. No public-instance scan or internal counts in the refresh header.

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

Test releases are optional. Automated syntax, unit and simulated regression tests are run before release; physical e-ink testing is still needed.

## License and credits

MIT license. Original QuickRSS by qewer33. RSSHub route metadata and the public instance list come from [RSSHub documentation](https://github.com/RSSNext/rsshub-docs); bundled attribution is retained. This is not an official KOReader or RSSHub product.
