import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/jellyfin_api_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';

/// Fetches the full list of playlists from Jellyfin for group display and
/// membership editing. Only used while online.
final allPlaylistsProvider = FutureProvider<List<BaseItemDto>>((ref) async {
  final helper = GetIt.instance<JellyfinApiHelper>();
  final result = await helper.getItemsWithTotalRecordCount(
    includeItemTypes: "Playlist",
    sortBy: "SortName",
    sortOrder: "Ascending",
    recursive: true,
    startIndex: 0,
    limit: 100000,
  );
  return result.items ?? [];
});
