# Finamp Decode 分支 —— 相对原版的改动说明

本分支基于 Finamp 原版（上游 `finamp-app/finamp`，本地基线为 `1.1.0+204` / redesign 源码快照），
打包为一个可与原版共存的 **解码增强版**。核心目标：让 Android 端能本地解码 APE、ALAC 等
系统 MediaCodec 不支持的音频格式，同时可与已安装的版本并存。

- 版本：`1.4.1+208`（原版 `1.1.0+204`）
- 新包名：`com.unicornsonlsd.finamp.decode`（原版 `com.unicornsonlsd.finamp`）
- 新应用名：`Finamp Decode`
- 新深链 scheme：`finampdecode://`（原版 `finamp://`）
- 新签名：`Finamp Decode`（SHA-256 `68a8f301…`），与原版签名不同 → 可共存安装
- 额外功能：**蜂窝网络转码 / Wi-Fi 源码播放**、**播放列表详情页右侧可拖拽快速滑块**（主支没有）

---

## 1. 解码：Android 改用 media_kit（libmpv + FFmpeg）本地解码

**涉及文件**
- `pubspec.yaml`
- `pubspec.lock`
- `lib/services/music_player_background_task.dart`

**改动内容**
- 新增依赖 `media_kit_libs_android_audio: ^1.3.8`，把 libmpv + FFmpeg 打进 APK。
- Android 端从 ExoPlayer（just_audio 原生后端）切换到 `just_audio_media_kit`：
  - `_useMediaKit` 覆盖 Windows / Linux / Android。
  - `JustAudioMediaKit.ensureInitialized(..., android: true)`。
  - Android 上禁用实验性的 `prefetchPlaylist`（会导致无法起播）。
  - 音量立方根补偿覆盖 Android；跳过 ExoPlayer 专用的 `AndroidLoudnessEnhancer`。
- Android 不做全架构分包，上传为包含 `arm64-v8a` / `armeabi-v7a` / `x86_64`
  三套 `libmpv.so` 的通用包（约 143MB），避免只打 arm64 时缺依赖无法播放。

**启动崩溃修复（v1.4.1）**
- media_kit 后端未实现 ExoPlayer 专用的 `setAndroidAudioAttributes()`，
  just_audio 在订阅 audio session 配置及加载音源前会调用它，导致
  `UnimplementedError` 启动崩溃。
- 修复：新增 `_useMediaKit` 静态 getter；`configureAudioSession()` 仅在非 media_kit
  平台才传入 speech 音频属性；`AudioPlayer` 构造增加 `androidApplyAudioAttributes: !useMediaKit`。

---

## 2. 播放列表详情页：右侧可拖拽快速滑块

**涉及文件**
- `lib/components/AlbumScreen/fast_scroll_overlay.dart`（新增）
- `lib/components/AlbumScreen/album_screen_content.dart`
- `lib/components/MusicScreen/alphabet_item_list.dart`

**改动内容**
- 在曲目列表右边缘叠加 18dp 宽的透明命中条 `FastScrollOverlay`，保留系统滚动条作为视觉滑块。
- 手指按下/拖动时，把纵向位置线性映射到 `ScrollController.maxScrollExtent` 并 `jumpTo`：可按住连续拖动滚动，也可直接点击跳转到对应位置。
- 命中条放在列表上方且使用 `HitTestBehavior.opaque`，手势只归快速滑块，不会误触歌曲收藏按钮或下层滚动条。
- `TracksSliverList` 索引查找由 O(n²) 改为预建 map 的 O(1)，长列表定位更稳。

> 备注：此前感觉到的滑动卡顿主要来自资料未加载完成；本项改进的是“长列表手动拖拽定位”能力，主支没有这个右侧宽滑块。

---

## 3. 蜂窝网络转码 / Wi-Fi 源码播放（主支没有）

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
- 新增设置项 `transcodeOnCellularOnly`：设置 → 转码 → “蜂窝网络使用转码，Wi-Fi 下源码播放”；只在“启用转码”打开时可用。
- 新增同步策略 `shouldTranscodeCurrentStream`：
  - 转码关闭 → 始终源码播放；
  - 转码开启但“仅蜂窝”关闭 → 始终转码（上游行为）；
  - 转码开启且“仅蜂窝”开启 → 移动数据/蜂窝走服务器转码，Wi-Fi/以太网直接播放原始文件。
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

| 项目 | 原版 | 本分支 |
| --- | --- | --- |
| versionName | 1.1.0 | 1.4.1 |
| versionCode | 204 | 208 |
| applicationId | com.unicornsonlsd.finamp | com.unicornsonlsd.finamp.decode |
| app_name | Finamp | Finamp Decode |
| deep link | finamp:// | finampdecode:// |
| 签名 | 原版 | Finamp Decode（新建） |

**涉及文件**
- `pubspec.yaml` / `pubspec.lock`
- `android/app/build.gradle`
- `android/app/src/main/AndroidManifest.xml`
- `android/app/src/main/kotlin/com/unicornsonlsd/finamp/MainActivity.kt`

> 签名文件 `android/app/finamp-decode.jks` 与 `android/key.properties` 含密钥/密码，
> 已被 `.gitignore` 忽略，**不会提交到仓库**。如需在本机重新编译签名包，请自行
> 保留这两份文件；他人 clone 后需自备签名。

---

## 附：未被 `.gitignore` 忽略、但无需提交的内容

以下均为构建产物或本地文件，提交前请确认未加入暂存区：
- `build/`、`android/build/`、`.dart_tool/`、`android/.gradle/`、`android/.kotlin/`
- 各平台的 `flutter/ephemeral/`、`generated_plugin_registrant.*`、`Generated.xcconfig`
- 生成的本地化代码 `lib/l10n/app_localizations*.dart`（由 `l10n.yaml` 生成）
- `android/local.properties`（含本机 SDK 路径）
- `Finamp-Decode-*.apk`（产物，建议放 Releases 而非仓库）
