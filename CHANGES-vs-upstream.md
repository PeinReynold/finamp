# Finamp —— 功能与改动说明

本文件描述当前版本 `1.4.52+259` 的功能与实现逻辑。

- 版本：`1.4.52`（versionCode `259`）
- 包名：`com.unicornsonlsd.finamp.ffmpeg`
- 应用名：`Finamp`
- 深链 scheme：`finampdecode://`
- 签名：`FinampD FFmpeg Test`，SHA-256 `061eee928affdf84236632348c154055dda573d63808c420fcecb1cabe092180`
- 主要能力：三层解码与持久化配置、8 种持久播放顺序、专辑分段、播放列表分组、右侧快速滚动记忆、蜂窝转码策略、列表内搜索与快速定位、网易云式双语歌词

---

## 1. 解码：三层策略与持久化配置

### 涉及文件

- `lib/services/decoder_config_service.dart`
- `lib/services/music_player_background_task.dart`
- `lib/services/audio_format_detector.dart`
- `lib/screens/transcoding_settings_screen.dart`
- `packages/just_audio/android/src/main/java/com/ryanheise/just_audio/AudioPlayer.java`
- `packages/just_audio/android/src/main/java/com/ryanheise/just_audio/MainMethodCallHandler.java`
- `lib/l10n/*.arb` 及生成代码

### 三层规则

所有音频格式走同一套逻辑，没有按格式硬编码的“特判”：

1. **层 1：系统硬解** —— 用 Android MediaCodec / ExoPlayer 直接播放原始文件。
2. **层 2：FFmpeg 软解** —— 层 1 失败后，同曲目重播，原生侧跳过该 codec 对应 MIME 的系统解码器，交给随包打入的 FFmpeg 扩展解码。
3. **层 3：服务端转码** —— 层 2 也失败后，用 Jellyfin 转码：无损格式转 FLAC，有损格式转 AAC。

APE、DSD 等在设备上没有可用解码器的格式，也按同样顺序探测；它们最终落在层 3 是探测结果，不是预设分支。DTS 没有单独开关或特殊处理。

### 配置文件

配置保存在应用数据目录的 `decoder_config.json`，v3 结构：

```json
{
  "version": 3,
  "codecs": {
    "aac": {
      "tier": 1,
      "tested": true,
      "mimeTypes": ["audio/mp4a-latm", "audio/aac", "audio/aac-adts"]
    }
  }
}
```

- 每个 codec 一条记录：`tier` 是当前层级，`tested` 表示是否已通过实际播放确认，`mimeTypes` 是原生侧需要拦截/识别的 MIME 列表。
- 新遇到的 codec 自动写入一条 `tier: 1, tested: false` 的记录。
- v1/v2 旧配置会被迁移到 v3：旧的 `systemDecoder=false` 映射到层 2，旧的 `fallback=transcode` 映射到层 3。

### 启动与跨 isolate 同步

- App 启动时把配置文件读入内存并推送给原生层；原生层只在内存里维护 `blockedMimeTypes`，播歌解码时不再读磁盘。
- Dart 侧 `DecoderConfigService` 每次读取只做一次 `stat()`，通过文件修改时间判断是否需要重读，避免后台 isolate 写配置后界面侧拿到旧数据。
- 每次探测结果写入或清除配置后，都会再次推送给原生层。

### 探测与重播逻辑

在 `music_player_background_task.dart` 中：

- 只把 `PlayerException` 的 `code == 0`（source error）或 `code == 1`（renderer error）当作解码失败；网络错误按消息过滤，不会触发降层。
- 服务端转码流（`shouldTranscode == true`）不参与探测。
- 未确认（`tested == false`）的 codec 才允许降层：
  - 记录下一层为 `tested: false`；
  - 打开 20 秒静默窗口，期间探测失败只写日志、不弹错误提示；
  - 重建队列并重播当前曲目；
  - 用 `曲目 ID + 当前层级` 做 15 秒去重，避免一次级联报错连跳多层，也不影响清除配置后的真正重播。
- 某层播放超过 1.5 秒即视为成功，写入 `tested: true` 并关闭静默窗口。
- 已确认（`tested == true`）的 codec 严格按配置执行，再出错也不自动降级；想重新探测需手动清除配置。

### 设置入口

转码设置页提供：

- **查看解码配置**：列出每个 codec 的层级和探测状态，底部显示原始 JSON。
- **清除解码配置**：删除 `decoder_config.json`，重建空配置并推送原生，之后所有格式重新探测。

---

## 2. 播放顺序：8 种持久模式

### 涉及文件

- `lib/services/queue_service.dart`
- `lib/components/PlayerScreen/player_buttons_playback_order.dart`
- `lib/components/Shortcuts/music_control_shortcuts.dart`
- `lib/l10n/*.arb`

### 模式定义

左下角播放顺序按钮是持久模式，共 8 种，由“顺序/随机” × “全部/本专辑/本艺术家/喜欢”组合而成：

| 模式        | 图标          |
| --------- | ----------- |
| 顺序播放      | 箭头          |
| 随机播放      | 随机箭头        |
| 专辑顺序播放    | 箭头 + 光盘角标   |
| 专辑随机播放    | 随机箭头 + 光盘角标 |
| 艺术家顺序播放   | 箭头 + 人像角标   |
| 艺术家随机播放   | 随机箭头 + 人像角标 |
| 喜欢顺序播放    | 箭头 + 心形角标   |
| 喜欢随机播放    | 随机箭头 + 心形角标 |

- 选中后图标立即改变并保持，菜单中当前项高亮；重启后仍然记住。
- 模式名写入 SharedPreferences 的 `playbackOrderMode`，启动时恢复。
- “喜欢”范围指当前播放队列内被标记为红心的曲目（`userData.isFavorite`），不跨出当前列表。

### 队列逻辑

- 切换模式时**立即重建队列**：专辑/艺术家模式以当前曲目为锚点，过滤出同专辑/同艺术家曲目并重排，保留当前播放进度；没有匹配项时保留原队列并提示。
- 喜欢模式从**当前曲目向下**找最近的一首红心歌，直接切过去作为新队列起点；当前列表没有红心歌时提示，不切换到无效模式。
- 从列表点歌时同样按当前模式决定队列范围与顺序。
- 快捷键、通知栏等切换按钮在当前范围内翻转顺序（如“专辑随机” ↔ “专辑顺序”）。

---

## 3. 播放列表详情页：专辑分段

### 涉及文件

- `lib/components/AlbumScreen/album_screen_content.dart`
- `lib/services/playlist_display_settings.dart`
- `lib/screens/playlist_edit_screen.dart`

### 逻辑

- 播放列表详情按曲目原始顺序遍历，遇到专辑名变化就插入一个分段头：


  ```text
  专辑 | 第一首歌艺术家 ────────
  ```
- 艺术家取该分段第一首歌的第一位艺术家；没有艺术家时只显示专辑名。
- 标题文字优先完整显示，只有单行确实放不下才省略；右侧横线用 `Expanded + Divider` 填充剩余空间。
- 每个播放列表独立开关，设置项在播放列表编辑页，键为 `playlistShowAlbumSections.<playlistId>`，默认开启。
- 关闭后不插入分段头，曲目顺序和内容不变。

### 详情内搜索与快速定位

- 播放列表详情页顶部提供搜索框（位于列表最前），点击搜索按钮会自动滚动到搜索框，无需手动上滑。
- 搜索按歌名 / 专辑 / 艺术家过滤；点歌时播放队列限定在当前筛选结果内。
- 快速定位按钮把当前正在播放的曲目滚动到接近屏幕中央：按行高、分段头、搜索框偏移计算目标位置。
- 当前曲目不在该列表时给出提示。

---

## 3.1 双语歌词

### 涉及文件

- `lib/screens/lyrics_screen.dart`
- `lib/l10n/*.arb`

### 逻辑

- 仿网易云样式：原文大字在上、译文小字在下（0.7 倍字号）配对显示，整组一起高亮或灰显。
- `buildLyricDisplayLines()` 把原始歌词归一为 `LyricDisplayLine`，兼容三类常见格式：单条文本内换行、同时间戳拆成两行、译文延后且文字系统不同。
- 单语行保留逐字（cue）高亮；当前行以整组为高亮单位，解决原文/译文只显示第二行的问题。
- 播放进度变化时自动滚动到当前行。

---

## 4. 播放列表分组

### 涉及文件

- `lib/services/playlist_groups_service.dart`
- `lib/services/playlist_groups_provider.dart`
- `lib/screens/playlist_groups_screen.dart`
- `lib/screens/playlist_groups_settings_screen.dart`
- `lib/screens/tabs_settings_screen.dart`
- `lib/screens/layout_settings_screen.dart`
- `lib/screens/music_screen.dart`
- `lib/components/HomeScreen/finamp_music_screen_header.dart`
- `lib/main.dart`

### 数据模型

- 分组定义、组内播放列表顺序、Tab 位置、折叠状态都保存在本机 SharedPreferences，不写回 Jellyfin。
- 一个播放列表最多属于一个分组；加入新分组会自动从原分组移除。
- 相关键：`playlistGroups`、`showPlaylistGroupsTab`、`playlistGroupsTabPosition`、`playlistGroupsCollapsed`。
- `ValueNotifier<int> revision` 在分组变化时递增，界面用它监听并刷新。

### 展示页（“分组”Tab）

- 独立 Tab，只展示，不提供增删改。
- 点分组内的播放列表，进入原有播放列表详情页。
- 使用 Material 3 圆角卡片，没有分割线；标题顶左对齐。
- 列表底部留白 80px，避免最后一项被迷你播放器遮挡。
- 分组可折叠/展开，状态持久化。

### 管理页（设置 → 布局和主题 → 分组）

- 新增、重命名、删除分组。
- 拖动调整分组之间的顺序，以及组内播放列表的顺序。
- 编辑成员时：
  - 候选只显示未分组的播放列表和当前组内的播放列表；属于其他组的列表隐藏。
  - 已选排最后，未选排前面；两组内按名字（不区分大小写）排序，名字相同再按 ID 排序，保证结果稳定。
- 导入/导出 JSON：
  - 导出结构为 `{"version":3,"groups":[...]}`；
  - 导入会校验结构，并用文件内容**覆盖**当前所有分组与归属。

### Tab 设置

- 分组 Tab 的显示开关和位置在“标签设置”中调整，和其他标签一起拖动排序。
- 内部用 `ContentType? null` 作为分组 Tab 的哨兵值，显示 index 与真实标签通过 `_tabAtDisplayIndex` / `_displayIndexOf` 映射。
- 顶部“分组”标签不加粗；分组标题本身也顶左对齐。

---

## 5. 右侧快速滚动

### 涉及文件

- `lib/components/AlbumScreen/fast_scroll_overlay.dart`
- `lib/components/AlbumScreen/album_screen_content.dart`
- `lib/screens/album_screen.dart`
- `lib/components/MusicScreen/alphabet_item_list.dart`

### 逻辑

- 列表右边缘叠加 16dp 透明命中条；手指必须在条内按下才开始滚动。
- 一旦开始拖动，只要不松手，即使横向移出命中条也继续跟随；松手或取消才结束。
- 滑块位置按系统滚动条自身几何反推：手指位置视为 thumb 中心，按 `track - thumbHeight` 的可移动范围换算成滚动偏移，到顶/到底 clamp 到第一首/最后一首。
- 按下时若落在 thumb 上，保留抓取偏移，避免跳动。
- `AlbumScreen` 使用 `extendBody: false`，让列表视口、系统 thumb 和触摸区域统一到迷你播放器上沿。
- 长列表的索引查找预建 map，避免 O(n²) 定位。

---

## 6. 蜂窝网络转码 / Wi-Fi 源码播放

### 涉及文件

- `lib/services/transcode_policy.dart`
- `lib/services/connectivity_cache.dart`
- `lib/services/network_manager.dart`
- `lib/services/data_source_service.dart`
- `lib/services/queue_service.dart`
- `lib/components/TranscodingSettingsScreen/cellular_transcode_switch.dart`

### 逻辑

- 设置项“蜂窝网络使用转码，Wi-Fi 下源码播放”只在总转码开关开启时可用。
- 策略：
  - 转码关闭 → 始终源码播放；
  - 转码开启但“仅蜂窝”关闭 → 始终转码；
  - 转码开启且“仅蜂窝”开启 → 蜂窝走服务器转码，Wi-Fi/以太网播放原始文件。
- 网络类型变化时更新缓存并重建队列，已排队曲目按新策略重新生成媒体源。

---

## 7. 构建配置

### 涉及文件

- `android/gradle.properties`
- `android/app/build.gradle`

### 逻辑

- Gradle 堆内存设为 1536m，关闭守护进程、并行构建和多 worker，规避 Windows 上 `transforms` 缓存目录冲突。
- `kotlin.incremental=false`：pub 缓存在 C 盘、项目在 D 盘，跨盘符会破坏 Kotlin 增量缓存。
- Release 构建使用 `com.unicornsonlsd.finamp.ffmpeg` 包名与独立签名；`android/key.properties` 和 `*.jks` 已按 `.gitignore` 忽略，clone 后需自备签名文件。

---

## 8. 版本与共存标识

| 项目            | 取值                                |
| ------------- | --------------------------------- |
| versionName   | 1.4.52                            |
| versionCode   | 259                               |
| applicationId | `com.unicornsonlsd.finamp.ffmpeg` |
| app_name      | `Finamp`                          |
| deep link     | `finampdecode://`                 |
| 签名证书          | `FinampD FFmpeg Test`             |

> 签名文件 `android/app/finamp-ffmpeg.jks` 与 `android/key.properties` 含密钥/密码，已被 `.gitignore` 忽略，不会提交到仓库。如需在本机重新编译签名包，请自行保留这两份文件。

---

## 9. 附：未纳入版本管理的内容

以下均为构建产物或本地文件，提交前请确认未加入暂存区：

- `build/`、`android/build/`、`.dart_tool/`、`android/.gradle/`、`android/.kotlin/`
- 各平台的 `flutter/ephemeral/`、`generated_plugin_registrant.*`、`Generated.xcconfig`
- 生成的本地化代码 `lib/l10n/app_localizations*.dart`（由 `l10n.yaml` 生成）
- `android/local.properties`（含本机 SDK 路径）
- `Finamp-*.apk`（产物，建议放 Releases 而非仓库）
