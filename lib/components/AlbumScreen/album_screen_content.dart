import 'dart:async';

import 'package:finamp/components/AlbumScreen/album_screen_content_flexible_space_bar.dart';
import 'package:finamp/components/AlbumScreen/download_button.dart';
import 'package:finamp/components/AlbumScreen/fast_scroll_overlay.dart';
import 'package:finamp/components/AlbumScreen/playlist_edit_button.dart';
import 'package:finamp/components/AlbumScreen/track_list_tile.dart';
import 'package:finamp/components/MusicScreen/item_wrapper.dart';
import 'package:finamp/components/MusicScreen/music_screen_tab_view.dart';
import 'package:finamp/components/favorite_button.dart';
import 'package:finamp/components/finamp_app_bar_back_button.dart';
import 'package:finamp/components/finamp_section_header.dart';
import 'package:finamp/components/padded_custom_scrollview.dart';
import 'package:finamp/extensions/localizations.dart';
import 'package:finamp/menus/album_menu.dart';
import 'package:finamp/menus/components/icon_button_with_semantics.dart';
import 'package:finamp/menus/components/overflow_menu_button.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/album_screen_provider.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/permission_providers.dart';
import 'package:finamp/services/playlist_display_settings.dart';
import 'package:finamp/services/queue_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

import '../../models/music_models.dart';
import '../MusicScreen/sort_and_filter_row.dart';

typedef BaseItemDtoCallback = void Function(BaseItemDto item);

class AlbumScreenContent extends ConsumerStatefulWidget {
  const AlbumScreenContent({super.key, required this.parent, this.genreFilter});

  final BaseItemDto parent;
  final BaseItemDto? genreFilter;

  @override
  ConsumerState<AlbumScreenContent> createState() => _AlbumScreenContentState();
}

class _AlbumScreenContentState extends ConsumerState<AlbumScreenContent> {
  SortAndFilterController sortAndFilterController = SortAndFilterController.trackSettings(
    ContentType.inPlaylistOrAlbum,
  );

  //bool get disableDownloads => sortAndFilterController.value.filters.isNotEmpty;

  StreamSubscription<void>? _listener;

  /// Per-playlist preference: show album dividers in the track list. Defaults
  /// to true and is re-read whenever the playlist screen is refreshed.
  bool _showAlbumSections = true;

  Future<void> _loadShowAlbumSections() async {
    if (BaseItemDtoType.fromItem(widget.parent) != BaseItemDtoType.playlist) return;
    final value = await PlaylistDisplaySettings.showAlbumSections(widget.parent.id.raw);
    if (!mounted) return;
    if (value != _showAlbumSections) setState(() => _showAlbumSections = value);
  }

  /// Drives the wide, draggable fast-scroll strip on the trailing edge of the
  /// track list (see [FastScrollOverlay]).
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    if (widget.genreFilter != null) {
      sortAndFilterController.updateGenreFilter(widget.genreFilter);
    }
    _listener = musicScreenRefreshStream.stream.listen((_) {
      unawaited(_loadShowAlbumSections());
      setState(() {});
    });
    unawaited(_loadShowAlbumSections());
    super.initState();
  }

  @override
  void dispose() {
    _listener?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final downloadStub = DownloadStub.fromItem(type: DownloadItemType.collection, item: widget.parent);

    final parentIsPlaylist = BaseItemDtoType.fromItem(widget.parent) == BaseItemDtoType.playlist;

    final sortSetting = ref.watch(resolveSortProvider(sortAndFilterController));
    final disableDownloads = sortSetting.filters.isNotEmpty && parentIsPlaylist;

    final tracksAsync = parentIsPlaylist
        ? ref.watch(getSortedPlaylistTracksProvider(widget.parent, sortSetting))
        : ref.watch(getAlbumOrPlaylistTracksProvider(widget.parent));
    final (allTracks, playableTracks) = tracksAsync.valueOrNull ?? (null, null);
    final isLoading = allTracks == null;

    final displayChildren = allTracks ?? [];
    final queueChildren = playableTracks ?? [];

    void onDelete(BaseItemDto item) {
      // This is pretty inefficient (has to search through whole list) but
      // TracksSliverList gets passed some weird split version of children to
      // handle multi-disc albums and it's 00:35 so I can't be bothered to get
      // it to return an index
      setState(() {
        queueChildren.removeWhere((element) => element.id == item.id);
        displayChildren.removeWhere((element) => element.id == item.id);
      });
    }

    TracksSliverList buildTrackList(List<BaseItemDto> children) => TracksSliverList(
          childrenForList: children,
          childrenForQueue: queueChildren,
          parent: widget.parent,
          onRemoveFromList: onDelete,
          adaptiveAdditionalInfoSortBy: (parentIsPlaylist) ? sortSetting.sortBy : null,
          forceAlbumArtists: (parentIsPlaylist && sortSetting.sortBy == SortBy.albumArtist),
        );

    // Playlist album section header: "Album | Artist ─────". The artist comes
    // from the first track of the section; the trailing rule fills the rest of
    // the row (replaces the old divider-above-label look).
    // The label takes as much width as it needs and is only ellipsized when a
    // single line genuinely cannot fit; the rule takes whatever is left over.
    Widget buildAlbumSectionHeader(List<BaseItemDto> section) {
      final album = section.first.album ?? context.l10n.unknownName;
      final artist = section.first.artists?.firstOrNull;
      final label = (artist == null || artist.isEmpty) ? album : "$album | $artist";
      return Padding(
        padding: const EdgeInsets.fromLTRB(16.0, 14.0, 16.0, 6.0),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: (constraints.maxWidth - gap).clamp(0.0, double.infinity)),
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: gap),
                const Expanded(child: Divider(height: 1.0)),
              ],
            );
          },
        ),
      );
    }

    List<List<BaseItemDto>> childrenPerDisc = [];
    // if not in playlist, try splitting up tracks by disc numbers
    // any track has a disc number, split by disc
    if (!parentIsPlaylist &&
        displayChildren.isNotEmpty &&
        displayChildren.any((track) => track.parentIndexNumber != null)) {
      // displayChildren[0].parentIndexNumber != null) {
      int? lastDiscNumber;
      // we consider "null" a disc number (no disc configured, but grouped in Jellyfin)
      for (var child in displayChildren) {
        if (child.parentIndexNumber != lastDiscNumber) {
          lastDiscNumber = child.parentIndexNumber;
          childrenPerDisc.add([]);
        }
        if (childrenPerDisc.isEmpty) {
          childrenPerDisc.add([]);
        }
        childrenPerDisc.last.add(child);
      }
    }

    // For playlists (e.g. generated from M3U files) the tracks are usually
    // edited album-by-album, so they arrive grouped by album name. Split on
    // album-name changes to insert a light divider + album label at each
    // boundary. Only used when there is more than one album section.
    List<List<BaseItemDto>> childrenPerAlbum = [];
    if (parentIsPlaylist && _showAlbumSections && displayChildren.isNotEmpty) {
      String? lastAlbum;
      for (var child in displayChildren) {
        final album = (child.album == null || child.album!.isEmpty) ? null : child.album;
        if (childrenPerAlbum.isEmpty || album != lastAlbum) {
          childrenPerAlbum.add([]);
          lastAlbum = album;
        }
        childrenPerAlbum.last.add(child);
      }
    }

    return Stack(
      children: [
        Positioned.fill(
          child: PaddedCustomScrollview(
            controller: _scrollController,
            slivers: [
              SliverLayoutBuilder(
                builder: (context, constraints) {
                  final maxActions = constraints.crossAxisExtent ~/ 48.0;
                  final actions = [
                    if (maxActions >= 9 &&
                        parentIsPlaylist &&
                        !ref.watch(finampSettingsProvider.isOffline) &&
                        ref.watch(canEditPlaylistProvider(widget.parent)))
                      PlaylistEditButton(playlist: widget.parent),
                    FavoriteButton(item: widget.parent, visualDensity: VisualDensity.standard),
                    if (maxActions >= 8 && !isLoading)
                      DownloadButton(
                        item: downloadStub,
                        children: displayChildren,
                        downloadDisabled: disableDownloads,
                        customTooltip: disableDownloads ? context.l10n.downloadButtonDisabledGenreFilterTooltip : null,
                      ),
                    IconButton(
                      icon: const Icon(Icons.more_vert),
                      onPressed: () {
                        openItemMenu(context: context, item: widget.parent);
                      },
                    ),
                  ];

                  return SliverAppBar(
                    title: (!parentIsPlaylist) ? Text(widget.parent.name ?? context.l10n.unknownName) : null,
                    expandedHeight:
                        kToolbarHeight + 125 + 18 + 100 + (parentIsPlaylist ? SortAndFilterRow.height + 10 : 0),
                    // collapsedHeight: kToolbarHeight + 125 + 80,
                    leading: FinampAppBarBackButton(),
                    pinned: true,
                    centerTitle: false,
                    titleSpacing: 0,
                    flexibleSpace: AlbumScreenContentFlexibleSpaceBar(
                      parentItem: widget.parent,
                      items: isLoading ? null : queueChildren,
                      controller: sortAndFilterController,
                    ),
                    actions: actions,
                  );
                },
              ),
              if (!isLoading && parentIsPlaylist && childrenPerAlbum.length > 1)
                // Playlists edited album-by-album: add an "Album | Artist ───"
                // header at each album change (keeps the original track order).
                for (var albumSection in childrenPerAlbum) ...[
                  SliverToBoxAdapter(child: buildAlbumSectionHeader(albumSection)),
                  buildTrackList(albumSection),
                ]
              else if (!isLoading &&
                  displayChildren.length > 1 &&
                  childrenPerDisc.length > 1) // show headers only for multi disc albums
                for (var childrenOfThisDisc in childrenPerDisc) ...[
                  FinampSectionHeader(
                    key: Key("${childrenOfThisDisc[0].id}-${childrenOfThisDisc[0].parentIndexNumber}"),
                    title: childrenOfThisDisc[0].parentIndexNumber != null
                        ? context.l10n.discNumber(childrenOfThisDisc[0].parentIndexNumber!)
                        : context.l10n.discUnknown,
                    actions: [
                      IconButtonWithSemantics(
                        onPressed: () async => await GetIt.instance<QueueService>().startPlayback(
                          items: childrenOfThisDisc,
                          source: QueueItemSource.fromBaseItem(widget.parent),
                          order: FinampPlaybackOrder.linear,
                        ),
                        label: context.l10n.playButtonLabel,
                        icon: TablerIcons.player_play,
                      ),
                      IconButtonWithSemantics(
                        onPressed: () async => await GetIt.instance<QueueService>().startPlayback(
                          items: childrenOfThisDisc,
                          source: QueueItemSource.fromBaseItem(widget.parent),
                          order: FinampPlaybackOrder.shuffled,
                        ),
                        label: context.l10n.shuffleButtonLabel,
                        icon: TablerIcons.arrows_shuffle,
                      ),
                      OverflowMenuButton(
                        onPressed: () => showModalAlbumMenu(
                          context: context,
                          album: AlbumDisc(widget.parent, tracks: childrenOfThisDisc),
                        ),
                        label: context.l10n.moreActionsOnAlbumDisc,
                      ),
                    ],
                    onTap: () => showModalAlbumMenu(
                      context: context,
                      album: AlbumDisc(widget.parent, tracks: childrenOfThisDisc),
                    ),
                    onDismiss: (followUpAction) => onConfirmPlayableDismiss(
                      followUpAction: followUpAction,
                      item: AlbumDisc(widget.parent, tracks: childrenOfThisDisc),
                    ),
                    sectionContentSliver: TracksSliverList(
                      childrenForList: childrenOfThisDisc,
                      childrenForQueue: queueChildren,
                      parent: widget.parent,
                      onRemoveFromList: onDelete,
                      adaptiveAdditionalInfoSortBy: (parentIsPlaylist) ? sortSetting.sortBy : null,
                      forceAlbumArtists: (parentIsPlaylist && sortSetting.sortBy == SortBy.albumArtist),
                    ),
                  ),
                  SliverToBoxAdapter(child: SizedBox(height: 16.0)),
                ]
              else if (!isLoading)
                TracksSliverList(
                  childrenForList: displayChildren,
                  childrenForQueue: queueChildren,
                  parent: widget.parent,
                  onRemoveFromList: onDelete,
                  adaptiveAdditionalInfoSortBy: (parentIsPlaylist) ? sortSetting.sortBy : null,
                  forceAlbumArtists: (parentIsPlaylist && sortSetting.sortBy == SortBy.albumArtist),
                )
              else
                SliverFillRemaining(child: Center(child: CircularProgressIndicator.adaptive())),
            ],
          ),
        ),
        // Wide, draggable tap-to-jump strip on the trailing edge. Placed after
        // the list so it receives pointer events in its hit area.
        FastScrollOverlay(controller: _scrollController),
      ],
    );
  }
}

class TracksSliverList extends ConsumerStatefulWidget {
  const TracksSliverList({
    super.key,
    required this.childrenForList,
    required this.childrenForQueue,
    this.lazyAddMoreTracksToQueue = false,
    this.selectedFilter,
    required this.parent,
    this.onRemoveFromList,
    this.forceAlbumArtists = false,
    this.adaptiveAdditionalInfoSortBy,
  });

  final List<BaseItemDto> childrenForList;
  final List<BaseItemDto> childrenForQueue;
  final bool lazyAddMoreTracksToQueue;
  final CuratedItemSelectionType? selectedFilter;
  // TODO switch this to a playable
  final BaseItemDto parent;
  final BaseItemDtoCallback? onRemoveFromList;
  final bool forceAlbumArtists;
  final SortBy? adaptiveAdditionalInfoSortBy;

  @override
  ConsumerState<TracksSliverList> createState() => _TracksSliverListState();
}

class _TracksSliverListState extends ConsumerState<TracksSliverList> {
  final GlobalKey<SliverAnimatedListState> sliverListKey = GlobalKey<SliverAnimatedListState>();

  @override
  void initState() {
    super.initState();
  }

  /// Cached per-build lookups for duplicate track IDs.
  ///
  /// The list and the playable queue can contain the same track more than once
  /// (multi-disc albums, playlists with repeated songs).  The old code worked
  /// out the matching queue index by scanning the *entire* list and queue for
  /// every single visible row -- O(n²) over a long playlist, which is a major
  /// source of visible stutter while scrolling.  Building the two maps below
  /// once per build turns each row lookup into O(1).
  Map<String, List<int>> _queueIndicesById = const {};
  Map<String, List<int>> _listPositionsById = const {};

  @override
  Widget build(BuildContext context) {
    if (widget.childrenForList.isEmpty) {
      return SliverFillRemaining(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 32.0),
            child: Text(
              context.l10n.emptyAlbum,
              style: Theme.of(context).textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    // Rebuild the O(1) lookup tables once per build instead of once per row.
    _queueIndicesById = {};
    for (var i = 0; i < widget.childrenForQueue.length; i++) {
      (_queueIndicesById[widget.childrenForQueue[i].id.raw] ??= <int>[]).add(i);
    }
    _listPositionsById = {};
    for (var i = 0; i < widget.childrenForList.length; i++) {
      (_listPositionsById[widget.childrenForList[i].id.raw] ??= <int>[]).add(i);
    }

    return SliverFixedExtentList(
      itemExtent: TrackListItemTile.defaultTileHeight + TrackListItemTile.defaultTitleGap,
      // return SliverList(
      delegate: SliverChildBuilderDelegate((BuildContext context, int index) {
        // When user selects track from disc other than first, index number is
        // incorrect and track with the same index on first disc is played instead.
        // Adding this offset ensures playback starts for nth track on correct disc.
        // O(1) lookup via the pre-built maps (see above).
        final currentId = widget.childrenForList[index].id.raw;
        final positions = _listPositionsById[currentId];
        // dupesBefore = number of occurrences of this id earlier in the list.
        final dupesBefore = positions == null ? 0 : positions.indexWhere((position) => position >= index);
        final queueIndices = _queueIndicesById[currentId];
        // It is null for unplayable tracks.
        final indexOffset =
            (queueIndices != null && dupesBefore >= 0 && dupesBefore < queueIndices.length)
                ? queueIndices[dupesBefore]
                : -1;

        final BaseItemDto item = widget.childrenForList[index];

        BaseItemDto removeItem() {
          late BaseItemDto item;

          setState(() {
            item = widget.childrenForList.removeAt(index);
          });

          return item;
        }

        return TrackListTile(
          key: ValueKey(item.id),
          item: item,
          lazyAddMoreTracksToQueue: widget.lazyAddMoreTracksToQueue,
          selectedFilter: widget.selectedFilter,
          index: indexOffset,
          showIndex: item.albumId == widget.parent.id,
          showCover: item.albumId != widget.parent.id || ref.watch(finampSettingsProvider.showCoversOnAlbumScreen),
          parentItem: widget.parent,
          onRemoveFromList: () {
            final item = removeItem();
            if (widget.onRemoveFromList != null) {
              widget.onRemoveFromList!(item);
            }
          },
          forceAlbumArtists: widget.forceAlbumArtists,
          adaptiveAdditionalInfoSortBy: widget.adaptiveAdditionalInfoSortBy,
          // TODO should we be passing and leveraging a proper parent playable?
          parentPlayable: PrecalculatedPlayable(
            source: QueueItemSource.fromBaseItem(widget.parent),
            tracks: widget.childrenForQueue,
          ),
        );
      }, childCount: widget.childrenForList.length),
    );
  }
}
