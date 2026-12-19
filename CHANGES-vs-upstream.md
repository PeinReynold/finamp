# Finamp Decode —— 功能与改动说明

Finamp Decode 是一个独立的音频播放器构建，包名与签名独立，可与设备上已安装的其他 Finamp 版本并存。
支持 APE、ALAC 等系统 MediaCodec 不直接支持的音频格式。

- 版本：`1.4.14+221`
- 包名：`com.unicornsonlsd.finamp.decode`
- 应用名：`FinampD`（短名，图标下不被省略；通知渠道名同步改为 FinampD 并更换 channelId 使其生效）
- 深链 scheme：`finampdecode://`
- 签名：`Finamp Decode`（SHA-256 `68a8f301…`），独立签名
- 主要功能：**APE/ALAC 无损转码播放**、**蜂窝网络转码 / Wi-Fi 源码播放**、**播放列表详情页右侧可拖拽快速滑块**

---

## 1. 解码：APE / ALAC 支持（服务端转 FLAC）

**涉及文件**
- `pubspec.yaml`
- `pubspec.lock`
- `lib/services/music_player_background_task.dart`

**实现方式（v1.4.10 定型）**
- Android 使用 `just_audio` 的 ExoPlayer 后端，普通格式与转码按标准方式播放，兼容性好。
- APE / ALAC 这两个 ExoPlayer 不直接支持的格式：在 `_trackUri` 里检测到后，
  改走 `Audio/{id}/stream?audioCodec=flac&container=flac`，由 Jellyfin 无损转码为 FLAC，
  ExoPlayer 播放 FLAC。音质无损，且不影响任何其他格式。
- 桌面端（Windows / Linux）使用 media_kit（libmpv + FFmpeg）本地解码；
  `media_kit_libs_android_audio` 依赖与其本地化补丁保留，现仅作用于桌面。
- 开发过程中曾尝试让 Android 也走 libmpv 本地软解，因 libmpv 打不开 Jellyfin 的 HLS
  转码（fMP4 → `Failed to recognize file format`）而放弃，最终定为上面的方案。

**启动崩溃修复（v1.4.1）**
- media_kit 后端未实现 ExoPlayer 专用的 `setAndroidAudioAttributes()`，
  just_audio 在订阅 audio session 配置及加载音源前会调用它，导致
  `UnimplementedError` 启动崩溃。
- 修复：新增 `_useMediaKit` 静态 getter；`configureAudioSession()` 仅在非 media_kit
  平台才传入 speech 音频属性；`AudioPlayer` 构造增加 `androidApplyAudioAttributes: !useMediaKit`。

**转码播放修复（v1.4.2 → v1.4.3）**
- 最初判断 HLS 分片失败来自 just_audio 的回环代理，改用 `ApiKey` + 去掉 headers，
  并把 `hls` 加入 `JustAudioMediaKit.protocolWhitelist`。实测仍无法播放。
- 复核 `just_audio_media_kit` 源码后确认：它把 headers **直接**传给 libmpv 的
  `http-header-fields`，并不存在回环代理；真正的问题是 Android libmpv 对 Jellyfin
  分片 HLS（`main.m3u8`）的子请求鉴权/解析不可靠。
- v1.4.3 改动：
  - 转码 URL 从 `Audio/{id}/main.m3u8`（分片 HLS）改为 `Audio/{id}/stream`（渐进式单流），
    参数 `segmentContainer` 相应改为 `container`。渐进式返回一个普通音频文件流，
    libmpv 可像播放其他远程文件一样处理，彻底绕开 HLS 子分片链路。
  - 转码流恢复传递完整鉴权 headers（与 URL 中的 `ApiKey` 双保险）。
  - 保留 `hls` 协议白名单（无害）。
  - 迷你播放器加入诊断行，显示 `shouldTranscode` / 蜂窝限定 / 当前网络 /
    最终策略 / 播放状态，便于截图定位。

**方案定型与关键修复历程（v1.4.4 → v1.4.10）**
- 排查历程（手机落盘日志 `lib/services/debug_log_service.dart` + 一键上传）：
  - libmpv 打不开 Jellyfin 的 **fMP4 分片 HLS**：`#EXT-X-VERSION:7` + `#EXT-X-MAP`
    （魔数 `styp`/`msdh` fragmented MP4）→ mpv 报 `(1) Failed to recognize file format`。
    `segmentContainer=ts` 虽是标准 MPEG-TS（魔数 `47 40`），但 v1.4.9 实测仍不稳。
  - 渐进式 `/stream` 每首歌新起 ffmpeg → 每首慢 5~6 秒，不满足"只第一次慢"。
- **结论**：为了 APE/ALAC 把全局解码器换成 libmpv，代价是普通转码全坏，得不偿失。
  v1.4.10 按"只动这两个格式、其他不动"的思路重构：
  - **Android 使用 ExoPlayer 后端**（`_useMediaKit` 不含 Android，
    `ensureInitialized(android: false)`）。普通转码按标准方式工作：`main.m3u8` HLS +
    设置里的格式，ExoPlayer 原生支持，**只第一次慢，后续切歌不再重新转码**；其他格式全部不动。
  - **仅 APE（Monkey's Audio）与 ALAC（Apple Lossless）** 单独处理：检测到
    `Container=ape` 或音频 `Codec=ape/alac` 时，走渐进式
    `Audio/{id}/stream?audioCodec=flac&container=flac`（已实测返回 `audio/flac`、魔数 `fLaC` 无损流）。
    ExoPlayer 原生可播 FLAC，转码无损 → 音质不打折。桌面端仍保留 libmpv。
  - 包名、签名、深链均为独立值，可与已安装版本共存；蜂窝转码策略、右侧快速滑块等功能保留
    （临时诊断日志与诊断条已在 v1.4.12 移除）。
- **诊断代码全部移除（v1.4.12）**：转码问题已定位并修复、播放验证正常后，删除临时诊断设施——
  `lib/services/debug_log_service.dart` 整个文件、迷你播放器的绿色 DIAG 诊断条与一键上传按钮
  （`now_playing_bar.dart`）以及播放服务里全部 `DebugLogService.log()` 调用。这些日志每次都取消并重建
  2 秒定时器、到点整 buffer 写盘，是界面滑动卡顿的可疑来源；移除后恢复原生行为。
- `packages/just_audio_media_kit`（network-timeout 30s / cache-secs 10s）仍保留，
  现仅作用于桌面；`protocolWhitelist` 加 `hls` 无害保留。
- **ALAC 补修（v1.4.11）**：APE 能靠 `Container=ape` 识别，但 ALAC 不行——
  其 Container 是通用值 `mov,mp4,m4a,3gp,3g2,mj2`，而 codec=`alac` 存在
  `MediaSources[].MediaStreams[]` 里，默认 `defaultFields` 未请求该字段，导致 itemJson 无 codec。
  v1.4.11 把 `MediaSources` 加入 `defaultFields`，并从 MediaSources 递归收集 codec；
  实测 11 首 ALAC 全部能拿到 `alac` codec，从而触发 FLAC 无损转码。
- **用户可控开关（v1.4.14）**：APE/ALAC 强制转 FLAC 之前是无条件的，导致能原生解码这两个
  格式的设备也被迫转码。新增设置项 `losslessTranscodeApeAlac`（设置 → 转码 →
  "无损转码（APE/ALAC）"，默认**开启**以维持原有可播行为）：
  - **开启**：APE/ALAC 由 Jellyfin 转成无损 FLAC 供 ExoPlayer 播放。
  - **关闭**：APE/ALAC 不再特判，退回到与普通歌曲完全一致的链路——由总转码开关
    `shouldTranscode` 与蜂窝策略决定直链或转码，即"原来是什么流就用什么流"。
    适合能原生解码 APE/ALAC 的设备（避免无谓转码、保留原始码流）。
  - 涉及：`finamp_models.dart` 新增 HiveField 168（含默认值）、生成的 setter/selector、
    重置逻辑、`lib/components/TranscodingSettingsScreen/lossless_transcode_switch.dart`、
    转码设置页挂载、46 种语言 arb/localizations 文案、`_trackUri` 强制 FLAC 分支加开关判断。

---

## 2. 播放列表详情页：右侧可拖拽快速滑块

**涉及文件**
- `lib/components/AlbumScreen/fast_scroll_overlay.dart`（新增）
- `lib/components/AlbumScreen/album_screen_content.dart`
- `lib/components/MusicScreen/alphabet_item_list.dart`

**改动内容**
- 在曲目列表右边缘叠加 12dp 宽的透明命中条 `FastScrollOverlay`，保留系统滚动条作为视觉滑块。
- 手指按下/拖动时，把纵向位置映射到 `ScrollController.maxScrollExtent` 并 `jumpTo`：可按住连续拖动滚动，也可直接点击跳转到对应位置。
- **手势范围收紧（v1.4.11）**：只在手指横向仍处于边缘 12dp 命中条内时才响应（Flutter 会把 pointer-down 之后的 move 一直路由给该 widget，即使手指已移出边界，故必须显式判断 dx），移开即停止滚动，不再出现"整屏都在响应"。
- **thumb 中心对齐修复（v1.4.12）**：此前把手指 `dy` 直接按 `trackHeight` 线性映射到 `offset`，忽略了系统滚动条 thumb 本身的高度及其缩短的滑动行程（`thumbSize = track·viewport/(viewport+maxExtent)`，`track−thumbSize` 才是中心的可移动范围），导致可见滑块始终与手指错位。现按 scrollbar 自身几何反推：手指位置视为 thumb 中心，`offset = ((dy−thumbH/2)/(track−thumbH))·maxExtent`，并在两端 clamp——手指到最上/最下即列表最前/最后一首。按下时若落在 thumb 上则保留抓取偏移，连续拖动跟手不跳动；点击 thumb 外则跳到该处。
- **布局边界对齐（v1.4.13）**：`AlbumScreen` 的 `Scaffold` 原用 `extendBody: true`，body（含列表、系统 thumb、快速滑块命中条）延伸到屏幕物理底部，而 mini player 只是浮在上面——可见 thumb 被播放器挡住、停在播放器上沿，但触摸映射按整屏高度算，导致"滑块到底了，却要摸到屏幕最底才跳最后一首"。改为 `extendBody: false`，让列表 viewport、系统 thumb 与触摸 track 三者统一到 mini player 上沿这条布局边界，thumb 位置与手指严格对应。
- 命中条放在列表上方且使用 `HitTestBehavior.opaque`，手势只归快速滑块，不会误触歌曲收藏按钮或下层滚动条。
- `TracksSliverList` 索引查找由 O(n²) 改为预建 map 的 O(1)，长列表定位更稳。

> 备注：此前感觉到的滑动卡顿主要来自资料未加载完成；本项改进的是"长列表手动拖拽定位"能力。

---

## 3. 蜂窝网络转码 / Wi-Fi 源码播放

**涉及文件**
- `lib/services/transcode_policy.dart`（新增）
- `lib/services/connectivity_cache.dart`（新增）
- `lib/services/network_manager.dart`
- `lib/services/data_source_service.dart`
- `lib/services/queue_service.dart`
- `lib/components/TranscodingSettingsScreen/cellular_transcode_switch.dart`（新增）
- `lib/models/finamp_models.dart` / `lib/models/finamp_models.g.dart`
- `lib/services/finamp_settings_helper.dart` / `lib/services/finamp_settings_helper.g.dart`
- `lib/l10n/*.arb` 及生成的 `lib/l10n/app_localizations_*.dart`（中文文案：蜂窝网络使用转码，Wi-Fi 下源码播放）

**改动内容**
- 新增设置项 `transcodeOnCellularOnly`：设置 → 转码 → "蜂窝网络使用转码，Wi-Fi 下源码播放"；只在"启用转码"打开时可用。
- 新增同步策略 `shouldTranscodeCurrentStream`：
  - 转码关闭 → 始终源码播放；
  - 转码开启但"仅蜂窝"关闭 → 始终转码；
  - 转码开启且"仅蜂窝"开启 → 移动数据/蜂窝走服务器转码，Wi-Fi/以太网直接播放原始文件。
- 媒体源创建时必须同步决定是否转码，因此新增 `connectivity_cache.dart` 缓存 `connectivity_plus` 的最新网络类型；`network_manager` 在网络切换时立即更新缓存并调用 `DataSourceService.refreshTranscodePolicy()`，同时重置连接池、按新策略重载队列。
- 切换该开关或 Wi-Fi ↔ 蜂窝时，队列会按新策略重建，已排队曲目随之生效；`queue_service` 构建媒体源时统一读取该策略。

---

## 4. 构建配置（Windows 本地编译稳定性）

**涉及文件**
- `android/gradle.properties`

**改动内容**
- 降低 Gradle 堆内存至 1536m，关闭守护进程 / 并行 / 多 worker（串行构建），
  规避 Windows 上 `transforms` 缓存的 `Could not move temporary workspace` 冲突。
- `kotlin.incremental=false`：pub 缓存在 C 盘、项目在 D 盘，跨盘符会损坏 Kotlin
  增量缓存（`different roots`），禁用后稳定编译。
- 说明：这些是本地构建便利配置，不影响 APK 功能；其他平台/机器可按需删除。

---

## 5. 版本与共存标识

| 项目 | 取值 |
| --- | --- |
| versionName | 1.4.14 |
| versionCode | 221 |
| applicationId | com.unicornsonlsd.finamp.decode |
| app_name | FinampD |
| deep link | finampdecode:// |
| 签名 | Finamp Decode（新建） |

**涉及文件**
- `pubspec.yaml` / `pubspec.lock`
- `android/app/build.gradle`
- `android/app/src/main/AndroidManifest.xml`
- `android/app/src/main/kotlin/com/unicornsonlsd/finamp/MainActivity.kt`

> 签名文件 `android/app/finamp-decode.jks` 与 `android/key.properties` 含密钥/密码，
> 已被 `.gitignore` 忽略，**不会提交到仓库**。如需在本机重新编译签名包，请自行
> 保留这两份文件；clone 后需自备签名。

---

## 附：未被 `.gitignore` 忽略、但无需提交的内容

以下均为构建产物或本地文件，提交前请确认未加入暂存区：
- `build/`、`android/build/`、`.dart_tool/`、`android/.gradle/`、`android/.kotlin/`
- 各平台的 `flutter/ephemeral/`、`generated_plugin_registrant.*`、`Generated.xcconfig`
- 生成的本地化代码 `lib/l10n/app_localizations*.dart`（由 `l10n.yaml` 生成）
- `android/local.properties`（含本机 SDK 路径）
- `Finamp-Decode-*.apk`（产物，建议放 Releases 而非仓库）
