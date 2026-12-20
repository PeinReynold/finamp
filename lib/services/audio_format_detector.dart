/// Inspects a serialized Jellyfin item (BaseItemDto JSON) to find audio
/// formats that Android/ExoPlayer devices commonly cannot decode natively.
class AudioFormatInfo {
  const AudioFormatInfo({required this.isApe, required this.isAlac, required this.isDsd});

  /// Monkey's Audio (.ape). Cannot be decoded client-side with the bundled
  /// FFmpeg extension (no APE extractor/decoder), so it is transcoded by the
  /// server to lossless FLAC.
  final bool isApe;

  /// Apple Lossless (.m4a/.alac). Tried with the system decoder first; falls
  /// back to the FFmpeg extension decoder when the system decoder fails.
  final bool isAlac;

  /// DSD (.dsf/.dff). Same server fallback as APE.
  final bool isDsd;

  /// Whether this format must be transcoded by the server because it cannot be
  /// decoded on-device at all.
  bool get needsServerLosslessFallback => isApe || isDsd;
}

AudioFormatInfo detectAudioFormats(Map<dynamic, dynamic> itemJson) {
  final container = (itemJson["Container"] as String?)?.toLowerCase() ?? "";
  final codecs = <String>[];

  void collect(List<dynamic>? streams) {
    if (streams == null) return;
    for (final s in streams) {
      if (s is Map) {
        final c = s["Codec"] as String?;
        if (c != null) {
          final lower = c.toLowerCase();
          if (!codecs.contains(lower)) codecs.add(lower);
        }
      }
    }
  }

  collect(itemJson["MediaStreams"] as List<dynamic>?);
  final mediaSources = itemJson["MediaSources"] as List<dynamic>?;
  if (mediaSources != null) {
    for (final src in mediaSources) {
      if (src is Map) collect(src["MediaStreams"] as List<dynamic>?);
    }
  }

  final isApe = container == "ape" || codecs.contains("ape");
  final isAlac = codecs.contains("alac") || container == "alac";
  final isDsd =
      container == "dsd" ||
      container == "dsf" ||
      container == "dff" ||
      codecs.any((c) => c.contains("dsd") || c == "dst");

  return AudioFormatInfo(isApe: isApe, isAlac: isAlac, isDsd: isDsd);
}

/// Codecs whose audio is lossless. When such a codec must be transcoded we
/// ask Jellyfin for lossless FLAC so no quality is lost; everything else is
/// transcoded to AAC.
const Set<String> _losslessCodecs = <String>{
  "alac", "flac", "ape", "dsd", "dsf", "dff", "dst",
  "pcm", "wav", "wmalossless", "truehd", "mlp",
};

bool isLosslessCodec(String codec) => _losslessCodecs.contains(codec.toLowerCase());

/// Returns the lower-cased codec name of the item's primary audio stream
/// (e.g. "alac", "aac", "mp3", "flac", "ogg", "vorbis", "dsd").
///
/// Used by the per-codec decoder probe: every direct-played codec is recorded
/// in decoder_config.json with its own hardware-decode result.
String? primaryAudioCodec(Map<dynamic, dynamic> itemJson) {
  String? fromStreams(List<dynamic>? streams) {
    if (streams == null) return null;
    for (final s in streams) {
      if (s is Map && s["Type"] == "Audio") {
        final c = s["Codec"] as String?;
        if (c != null && c.isNotEmpty) return c.toLowerCase();
      }
    }
    // Fall back to any stream that carries a Codec but isn't a video stream.
    for (final s in streams) {
      if (s is Map && s["Type"] != "Video") {
        final c = s["Codec"] as String?;
        if (c != null && c.isNotEmpty) return c.toLowerCase();
      }
    }
    return null;
  }

  final direct = fromStreams(itemJson["MediaStreams"] as List<dynamic>?);
  if (direct != null) return direct;

  final mediaSources = itemJson["MediaSources"] as List<dynamic>?;
  if (mediaSources != null) {
    for (final src in mediaSources) {
      if (src is Map) {
        final codec = fromStreams(src["MediaStreams"] as List<dynamic>?);
        if (codec != null) return codec;
      }
    }
  }
  return null;
}
