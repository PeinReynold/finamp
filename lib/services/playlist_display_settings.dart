import 'package:shared_preferences/shared_preferences.dart';

/// Local, per-playlist display preferences.
///
/// These are purely client-side (not stored on the Jellyfin server) and keyed
/// by the playlist item id, so each playlist keeps its own choice.
class PlaylistDisplaySettings {
  PlaylistDisplaySettings._();

  static const String _showAlbumSectionsPrefix = "playlistShowAlbumSections.";

  /// Whether the playlist detail view should insert a divider + album name at
  /// each album change. Defaults to true.
  static Future<bool> showAlbumSections(String playlistId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_showAlbumSectionsPrefix + playlistId) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setShowAlbumSections(String playlistId, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_showAlbumSectionsPrefix + playlistId, value);
    } catch (_) {
      // Display preference: ignore persistence errors.
    }
  }
}
