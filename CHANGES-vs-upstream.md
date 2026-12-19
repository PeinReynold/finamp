# Finamp Decode 分支 —— 相对原版的改动说明

本分支基于 Finamp 原版（上游 `finamp-app/finamp`，本地基线为 `1.1.0+204` / redesign 源码快照），
打包为一个可与原版共存的 **解码增强版**。核心目标：让 Android 端能本地解码 APE、ALAC 等
系统 MediaCodec 不支持的音频格式，同时可与已安装的版本并存。

- 版本：`1.4.1+208`（原版 `1.1.0+204`）
- 新包名：`com.unicornsonlsd.finamp.decode`（原版 `com.unicornsonlsd.finamp`）
- 新应用名：`Finamp Decode`
- 新深链 scheme：`finampdecode://`（原版 `finamp://`）
- 新签名：`Finamp Decode`（SHA-256 `68a8f301…`），与原版签名不同 → 可共存安装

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

## 2. 滑动流畅度优化

**涉及文件**
- `lib/components/AlbumScreen/album_screen_content.dart`
- `lib/components/AlbumScreen/fast_scroll_overlay.dart`（新增）
- `lib/components/MusicScreen/alphabet_item_list.dart`

**改动内容**
- 曲目列表索引查找由 O(n²) 改为预建 map 的 O(1)。
- 加入宽大的可拖拽快速滚动条（`FastScrollOverlay`）。

> 备注：实际测试中的滑动卡顿主要来自资料未加载完成，非本分支引入的问题；
> 上述为无害的性能优化，予以保留。

---

## 3. 构建配置（Windows 本地编译稳定性）

**涉及文件**
- `android/gradle.properties`

**改动内容**
- 降低 Gradle 堆内存至 1536m，关闭守护进程 / 并行 / 多 worker（串行构建），
  规避 Windows 上 `transforms` 缓存的 `Could not move temporary workspace` 冲突。
- `kotlin.incremental=false`：pub 缓存在 C 盘、项目在 D 盘，跨盘符会损坏 Kotlin
  增量缓存（`different roots`），禁用后稳定编译。
- 说明：这些是本地构建便利配置，不影响 APK 功能；其他平台/机器可按需删除。

---

## 4. 版本与共存标识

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
