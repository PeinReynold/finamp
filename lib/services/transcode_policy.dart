import 'package:finamp/services/connectivity_cache.dart';
import 'package:finamp/services/finamp_settings_helper.dart';

/// Resolves whether the stream that is about to be built should be transcoded.
///
/// Transcoding has to be requested when the media item is created, so this
/// helper is synchronous and reads the connectivity snapshot maintained by
/// [network_manager].
///
/// - Transcoding off: always direct play.
/// - Transcoding on, "cellular only" off: always transcode (upstream default).
/// - Transcoding on, "cellular only" on: transcode on mobile data, direct play
///   on Wi-Fi/Ethernet.
bool get shouldTranscodeCurrentStream {
  final settings = FinampSettingsHelper.finampSettings;
  if (!settings.shouldTranscode) return false;
  if (!settings.transcodeOnCellularOnly) return true;
  return isOnCellularNetwork;
}
