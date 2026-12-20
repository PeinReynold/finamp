import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';

final _logger = Logger('Decoder Config');

/// Three-tier playback strategy, decided per audio codec and remembered on
/// device. Every direct-played format starts at tier 1 and is probed once:
///
///   tier 1 - hardware decode with the Android system MediaCodec
///   tier 2 - software decode with the bundled FFmpeg extension
///   tier 3 - server transcode (lossless -> FLAC, lossy -> AAC)
///
/// On a renderer error the codec is moved down one tier and the queue is
/// replayed; a successful playback confirms the current tier. Results are
/// persisted in `decoder_config.json` (application support dir, same as
/// Android `context.getFilesDir()`), loaded into memory once at startup and
/// pushed to native so the codec selector never reads the disk.
class DecoderConfigService {
  DecoderConfigService._();

  static final DecoderConfigService instance = DecoderConfigService._();

  static const String fileName = "decoder_config.json";
  static const int configVersion = 3;

  static const int tierHardware = 1;
  static const int tierSoftware = 2;
  static const int tierTranscode = 3;

  /// Global just_audio channel; used to push the in-memory config to native.
  static const MethodChannel _nativeChannel = MethodChannel("com.ryanheise.just_audio.methods");

  /// Codec name (Jellyfin, lower-cased) -> MIME types ExoPlayer may use.
  /// Native uses this to know which formats to route to FFmpeg at tier 2.
  static const Map<String, List<String>> codecMimeTypes = <String, List<String>>{
    "alac": ["audio/alac", "audio/x-alac", "audio/mp4a-alac"],
    "aac": ["audio/mp4a-latm", "audio/aac", "audio/aac-adts"],
    "mp3": ["audio/mpeg", "audio/mp3"],
    "flac": ["audio/flac", "audio/x-flac"],
    "ogg": ["audio/ogg", "audio/vorbis", "audio/x-vorbis"],
    "vorbis": ["audio/vorbis", "audio/ogg", "audio/x-vorbis"],
    "opus": ["audio/opus", "audio/ogg"],
    "wma": ["audio/x-ms-wma"],
    "wmalossless": ["audio/x-ms-wma"],
    "ape": ["audio/ape", "audio/x-ape", "audio/monkeys-audio"],
    "dsd": ["audio/dsd", "audio/x-dsf", "audio/dsf"],
    "dsf": ["audio/dsf", "audio/x-dsf"],
    "dff": ["audio/dff", "audio/x-dff"],
    "ac3": ["audio/ac3"],
    "eac3": ["audio/eac3"],
    "dts": ["audio/vnd.dts", "audio/vnd.dts.hd"],
    "truehd": ["audio/true-hd"],
    "pcm": ["audio/raw", "audio/wav", "audio/x-wav"],
    "wav": ["audio/raw", "audio/wav", "audio/x-wav"],
  };

  /// Every codec follows the exact same three-tier cascade starting at tier 1.
  /// There is no per-format hardcoding: a format lands on tier 2 or 3 only
  /// after its own hardware/FFmpeg probe actually fails. (APE/DSD may end up
  /// on tier 3 because neither an extractor nor a decoder exists on device,
  /// but the app reaches that conclusion by probing, not by a special case.)
  List<String> mimeTypesFor(String codec) => codecMimeTypes[codec.toLowerCase()] ?? <String>[];

  Map<String, dynamic>? _cache;
  DateTime? _lastModified;

  static Map<String, dynamic> _emptyConfig() => <String, dynamic>{
    "version": configVersion,
    "codecs": <String, dynamic>{},
  };

  Future<File> _configFile() async {
    final dir = await getApplicationSupportDirectory();
    return File("${dir.path}${Platform.pathSeparator}$fileName");
  }

  /// Forces a re-read from disk. The audio player runs in a separate isolate
  /// and writes results there, so the UI isolate must refresh to see them.
  Future<void> refresh() async {
    _cache = null;
    await load();
  }

  /// Loads the config into memory (once). Call at startup to warm the cache.
  ///
  /// A cheap stat() check keeps this isolate's in-memory copy in sync when the
  /// other isolate writes or clears the file (a single stat per track, not a
  /// re-read of the JSON). The native codec selector is fully in-memory.
  Future<Map<String, dynamic>> load() async {
    final file = await _configFile();
    DateTime? stamp;
    try {
      if (await file.exists()) stamp = (await file.stat()).modified;
    } catch (e) {
      _logger.warning("Could not stat decoder config: $e");
    }
    if (_cache != null && stamp == _lastModified) return _cache!;

    Map<String, dynamic>? parsed;
    try {
      if (await file.exists()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map<String, dynamic>) parsed = raw;
      }
    } catch (e) {
      _logger.warning("Could not read decoder config, using defaults: $e");
    }
    final merged = _migrate(parsed);
    _cache = merged;
    _lastModified = stamp;
    if (parsed == null) {
      await _save();
    }
    await _pushToNative();
    return merged;
  }

  /// Converts v1/v2 payloads into the canonical v3 `{version, codecs}` shape
  /// with a `tier` field. Legacy `systemDecoder=false` becomes tier 2; APE/DSD
  /// and legacy `fallback=transcode` become tier 3.
  Map<String, dynamic> _migrate(Map<String, dynamic>? parsed) {
    final result = _emptyConfig();
    if (parsed == null) return result;
    final codecs = result["codecs"] as Map<String, dynamic>;

    void putCodec(String key, dynamic value) {
      if (value is! Map) return;
      final lower = key.toLowerCase();
      int tier;
      final rawTier = value["tier"];
      if (rawTier is int) {
        tier = rawTier;
      } else if (value["fallback"] == "transcode") {
        tier = tierTranscode;
      } else if (value["systemDecoder"] == false) {
        tier = tierSoftware;
      } else {
        tier = tierHardware;
      }
      if (tier < tierHardware || tier > tierTranscode) tier = tierHardware;
      codecs[lower] = <String, dynamic>{
        "tier": tier,
        "tested": value["tested"] ?? false,
        "mimeTypes": mimeTypesFor(lower),
      };
    }

    final nested = parsed["codecs"];
    if (nested is Map) {
      for (final e in nested.entries) {
        putCodec(e.key.toString(), e.value);
      }
    } else {
      // Legacy v1: top-level alac/ape/dsd keys.
      for (final key in ["alac", "ape", "dsd"]) {
        if (parsed.containsKey(key)) putCodec(key, parsed[key]);
      }
    }
    return result;
  }

  Future<void> _save() async {
    final cache = _cache;
    if (cache == null) return;
    try {
      final file = await _configFile();
      await file.writeAsString(const JsonEncoder.withIndent("  ").convert(cache), flush: true);
      _lastModified = (await file.stat()).modified;
    } catch (e) {
      _logger.warning("Could not write decoder config: $e");
    }
  }

  /// Pushes the whole config to native memory so the codec selector never has
  /// to read the file. Best-effort: failures are logged, never thrown.
  Future<void> _pushToNative() async {
    if (!Platform.isAndroid) return;
    final cache = _cache;
    if (cache == null) return;
    try {
      await _nativeChannel.invokeMethod("setDecoderConfig", {"json": jsonEncode(cache)});
    } catch (e) {
      _logger.warning("Could not push decoder config to native: $e");
    }
  }

  Map<String, dynamic> get _codecs {
    final cache = _cache;
    if (cache == null) return <String, dynamic>{};
    final codecs = cache["codecs"];
    return codecs is Map ? codecs as Map<String, dynamic> : <String, dynamic>{};
  }

  /// The tier a codec is currently assigned to (1 hardware, 2 software,
  /// 3 transcode). Every unregistered codec starts at tier 1 and earns its
  /// way down through real probe failures — no per-format exceptions.
  Future<int> tierFor(String codec) async {
    await load();
    final key = codec.toLowerCase();
    final entry = _codecs[key];
    if (entry is Map && entry["tier"] is int) return entry["tier"] as int;
    return tierHardware;
  }

  Future<bool> isTested(String codec) async {
    await load();
    final entry = _codecs[codec.toLowerCase()];
    return entry is Map && entry["tested"] == true;
  }

  /// Ensures a codec has an entry, creating one for a newly seen format.
  /// Returns true if a new entry was created.
  Future<bool> ensureCodec(String codec) async {
    await load();
    final key = codec.toLowerCase();
    if (key.isEmpty || _codecs.containsKey(key)) return false;
    // Every new codec starts untested at tier 1; its first playback is the
    // hardware probe and it descends only if that probe actually fails.
    _codecs[key] = <String, dynamic>{
      "tier": tierHardware,
      "tested": false,
      "mimeTypes": mimeTypesFor(key),
    };
    await _save();
    await _pushToNative();
    _logger.info("New audio codec '$key' added at tier $tierHardware (untested).");
    return true;
  }

  /// Records the tier for a codec.
  ///
  /// [tested] is false when the tier was just chosen as the next fallback
  /// step (it has not been verified by playback yet); it becomes true once
  /// playback on that tier actually runs past the probe threshold.
  Future<void> recordTier(String codec, int tier, {bool tested = true}) async {
    await load();
    final key = codec.toLowerCase();
    if (key.isEmpty) return;
    final clamped = tier < tierHardware ? tierHardware : (tier > tierTranscode ? tierTranscode : tier);
    final existing = _codecs[key];
    final entry = existing is Map ? Map<String, dynamic>.from(existing) : <String, dynamic>{};
    entry["tier"] = clamped;
    entry["tested"] = tested;
    entry["mimeTypes"] = mimeTypesFor(key);
    _codecs[key] = entry;
    await _save();
    await _pushToNative();
    _logger.info("Decoder tier for '$key' set to $clamped (tested=$tested).");
  }

  /// A stable snapshot of every codec record, for the settings UI.
  Future<Map<String, Map<String, dynamic>>> allCodecs() async {
    await load();
    final result = <String, Map<String, dynamic>>{};
    _codecs.forEach((key, value) {
      if (value is Map) result[key] = Map<String, dynamic>.from(value);
    });
    return result;
  }

  /// Pretty-printed config for the "view config" screen.
  Future<String> prettyJson() async {
    await load();
    return const JsonEncoder.withIndent("  ").convert(_cache!);
  }

  Future<String> configFilePath() async => (await _configFile()).path;

  /// Deletes the recorded results so the next playback re-detects every codec.
  Future<void> clear() async {
    _cache = null;
    try {
      final file = await _configFile();
      if (await file.exists()) await file.delete();
      _logger.info("Decoder config cleared");
    } catch (e) {
      _logger.warning("Could not delete decoder config: $e");
    }
    // Rebuild an empty in-memory config and push it to native so no codec is
    // left blocked after a clear.
    _cache = _emptyConfig();
    await _pushToNative();
  }
}
