import 'package:collection/collection.dart';
import 'package:finamp/components/MusicScreen/item_wrapper.dart';
import 'package:finamp/extensions/localizations.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/playlist_groups_provider.dart';
import 'package:finamp/services/playlist_groups_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// Read-only display of user-defined playlist groups, embedded as a tab on the
/// music screen. Expanding a group shows its playlists; tapping a playlist
/// opens it. All group management lives in [PlaylistGroupsSettingsScreen].
class PlaylistGroupsScreen extends ConsumerStatefulWidget {
  const PlaylistGroupsScreen({super.key});

  @override
  ConsumerState<PlaylistGroupsScreen> createState() => _PlaylistGroupsScreenState();
}

class _PlaylistGroupsScreenState extends ConsumerState<PlaylistGroupsScreen> {
  final _service = PlaylistGroupsService.instance;

  Widget _buildGroupTile(PlaylistGroup group, List<BaseItemDto> playlists) {
    final l10n = context.l10n;
    final expanded = !_service.isCollapsed(group.id);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 5.0),
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.0)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => _service.setCollapsed(group.id, expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      group.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l10n.playlistGroupsCount(group.playlistIds.length),
                    maxLines: 1,
                    style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: expanded ? 0 : -0.25,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      TablerIcons.chevron_down,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            if (group.playlistIds.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16.0, 0, 16.0, 16.0),
                child: Text(
                  l10n.playlistGroupsEmpty,
                  style: theme.textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
              )
            else
              for (final id in group.playlistIds)
                Builder(builder: (context) {
                  final match = playlists.firstWhereOrNull((p) => p.id.toString() == id);
                  if (match == null) return const SizedBox.shrink();
                  return ItemWrapper(item: match);
                }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isOffline = ref.watch(finampSettingsProvider.isOffline);

    return ValueListenableBuilder<int>(
      valueListenable: _service.revision,
      builder: (context, revision, child) {
        if (isOffline) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32.0),
              child: Text(
                l10n.playlistGroupsOffline,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          );
        }
        if (_service.groups.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32.0),
              child: Text(
                l10n.playlistGroupsNoGroups,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          );
        }
        final playlistsAsync = ref.watch(allPlaylistsProvider);
        return playlistsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => Center(
            child: Padding(
              padding: const EdgeInsets.all(32.0),
              child: Text(
                l10n.playlistGroupsLoadError,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          ),
          data: (playlists) => ListView(
            // Scaffold uses extendBody: true, so the list scrolls under the
            // mini player. The now-playing bar is a bottomNavigationBar and
            // already accounts for the system gesture area, so just clear its
            // height (~80) without stacking extra safe-area padding.
            padding: const EdgeInsets.only(top: 8.0, bottom: 80.0),
            children: [
              for (final group in _service.groups) _buildGroupTile(group, playlists),
            ],
          ),
        );
      },
    );
  }
}
