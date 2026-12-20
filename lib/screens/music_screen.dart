import 'dart:io';

import 'package:finamp/components/HomeScreen/finamp_music_screen_header.dart';
import 'package:finamp/components/HomeScreen/home_screen_content.dart';
import 'package:finamp/components/MusicScreen/artist_type_selection_row.dart';
import 'package:finamp/components/MusicScreen/music_screen_tab_view.dart';
import 'package:finamp/components/MusicScreen/sort_and_filter_row.dart';
import 'package:finamp/screens/playlist_groups_screen.dart';
import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/components/now_playing_bar.dart';
import 'package:finamp/l10n/app_localizations.dart';
import 'package:finamp/menus/music_screen_drawer.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/music_models.dart';
import 'package:finamp/services/audio_service_helper.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:finamp/services/item_by_id_provider.dart';
import 'package:finamp/services/jellyfin_api_helper.dart';
import 'package:finamp/services/music_providers.dart';
import 'package:finamp/services/playlist_groups_service.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';

import '../models/jellyfin_models.dart';

final _musicScreenLogger = Logger("MusicScreen");

class MusicScreen extends ConsumerStatefulWidget {
  const MusicScreen({super.key, this.singleTabConfig, this.initialTab, this.allowFilters});

  /// The initial tab type to show. Can also be provided as an argument in a named route
  final ContentType? initialTab;
  final bool Function(ItemFilter)? allowFilters;

  static const routeName = "/music";

  // Optional parameters for genre and tab filtering
  final HomeScreenSectionConfiguration? singleTabConfig;

  bool get showHeader => singleTabConfig == null;

  @override
  ConsumerState<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends ConsumerState<MusicScreen> with TickerProviderStateMixin {
  bool isSearching = false;
  TextEditingController textEditingController = TextEditingController();
  String? searchQuery;
  final Map<ContentType, MusicRefreshCallback> refreshMap = {};
  final Map<ContentType, SortAndFilterController> sortAndFilterControllerMap = {};

  TabController? _tabController;

  /// Whether the extra, non-ContentType "groups" tab is visible.
  bool _showGroupsTab = true;

  final _audioServiceHelper = GetIt.instance<AudioServiceHelper>();
  final _jellyfinApiHelper = GetIt.instance<JellyfinApiHelper>();

  QueueItemSource get musicScreenSource => QueueItemSource.rawId(
    type: ref.watch(finampSettingsProvider.onlyShowFavorites)
        ? QueueItemSourceType.favorites
        : QueueItemSourceType.allTracks,
    name: QueueItemSourceName(
      type: ref.watch(finampSettingsProvider.onlyShowFavorites)
          ? QueueItemSourceNameType.yourLikes
          : QueueItemSourceNameType.musicScreenTracks,
    ),
    id: "allTracks",
    library: currentLibraryPlaceholder.resolve2(ref),
  );

  void _stopSearching() {
    setState(() {
      textEditingController.clear();
      searchQuery = null;
      isSearching = false;
    });
  }

  void _tabIndexCallback() {
    // We have to rebuild, otherwise the Action Buttons
    // in the AppBar might not get the correct current tab
    setState(() {});
  }

  void _buildTabController() {
    _tabController?.removeListener(_tabIndexCallback);
    _tabController?.dispose();

    if (widget.singleTabConfig != null) {
      _tabController = TabController(length: 1, vsync: this, initialIndex: 0);
    } else {
      final tabs = ref
          .watch(finampSettingsProvider.tabOrder)
          .where((x) => x.isTab)
          .where((e) => ref.watch(finampSettingsProvider.select((value) => value.value?.showTabs[e])) ?? false);

      final tabList = tabs.toList();
      var initialIndex = widget.initialTab == null ? 0 : tabList.indexOf(widget.initialTab!);
      if (_showGroupsTab && initialIndex >= 0) {
        final configuredGroupIndex = PlaylistGroupsService.instance.tabPosition;
        final groupIndex = (configuredGroupIndex < 0 || configuredGroupIndex > tabList.length)
            ? tabList.length
            : configuredGroupIndex;
        if (initialIndex >= groupIndex) initialIndex += 1;
      }
      _tabController = TabController(
        length: tabList.length + (_showGroupsTab ? 1 : 0),
        vsync: this,
        initialIndex: initialIndex,
      );
    }

    _tabController!.addListener(_tabIndexCallback);
  }

  @override
  void initState() {
    super.initState();
    _showGroupsTab = PlaylistGroupsService.instance.showTab;
    PlaylistGroupsService.instance.revision.addListener(_onGroupsChanged);
  }

  @override
  void dispose() {
    PlaylistGroupsService.instance.revision.removeListener(_onGroupsChanged);
    _tabController?.dispose();
    textEditingController.dispose();
    super.dispose();
  }

  void _onGroupsChanged() {
    if (!mounted) return;
    final show = PlaylistGroupsService.instance.showTab;
    final position = PlaylistGroupsService.instance.tabPosition;
    if (show != _showGroupsTab || position != _groupsDisplayIndex) {
      setState(() {
        _showGroupsTab = show;
      });
    }
  }

  /// Effective tab count including the optional groups tab. Set during build.
  int _effectiveTabCount = 0;

  /// Display index of the groups tab within the full tab bar.
  int _groupsDisplayIndex = 0;

  /// Maps a display index to its ContentType, or null when it is the groups
  /// tab. Keeps all index-based logic correct regardless of group placement.
  ContentType? _tabAtDisplayIndex(int displayIndex, Iterable<ContentType> sortedTabs) {
    if (_showGroupsTab && displayIndex == _groupsDisplayIndex) return null;
    final adjusted = _showGroupsTab && displayIndex > _groupsDisplayIndex ? displayIndex - 1 : displayIndex;
    if (adjusted < 0 || adjusted >= sortedTabs.length) return null;
    return sortedTabs.elementAt(adjusted);
  }

  /// Display index of a given ContentType in the full tab bar.
  int _displayIndexOf(ContentType tab, Iterable<ContentType> sortedTabs) {
    final i = sortedTabs.toList().indexOf(tab);
    if (i < 0) return -1;
    return _showGroupsTab && i >= _groupsDisplayIndex ? i + 1 : i;
  }

  FloatingActionButton? getFloatingActionButton(List<ContentType> sortedTabs) {
    final currentTab = _tabAtDisplayIndex(_tabController!.index, sortedTabs);
    if (currentTab == null) return null;
    // Show the floating action button only on the albums, artists, generes and tracks tab.
    if (_tabController!.index == _displayIndexOf(ContentType.tracks, sortedTabs)) {
      return FloatingActionButton(
        tooltip: AppLocalizations.of(context)!.shuffleAll,
        onPressed: () async {
          try {
            final config = sortAndFilterControllerMap[currentTab]!.resolveConfig();
            BaseItemDto? genreFilter;
            if (config.genreFilter != null) {
              genreFilter = await ref.read(itemByIdProvider(config.genreFilter!.id).future);
            }
            await _audioServiceHelper.shuffleAll(
              onlyShowFavorites: config.filters.any((filter) => filter.type == ItemFilterType.isFavorite),
              genreFilter: genreFilter,
            );
          } catch (e) {
            GlobalSnackbar.error(e);
          }
        },
        child: const Icon(TablerIcons.arrows_shuffle),
      );
    } else if ([ContentType.genericArtists, ContentType.albums, ContentType.genres].contains(currentTab)) {
      return FloatingActionButton(
        tooltip: AppLocalizations.of(context)!.startMix,
        onPressed: () async {
          try {
            switch (currentTab) {
              // TODO should this distinguish between artist types somehow?
              case _ when currentTab.isArtist:
                if (_jellyfinApiHelper.selectedMixArtists.isEmpty) {
                  GlobalSnackbar.message((scaffold) => AppLocalizations.of(context)!.startMixNoTracksArtist);
                } else {
                  await _audioServiceHelper.startInstantMixForArtists(_jellyfinApiHelper.selectedMixArtists);
                  _jellyfinApiHelper.clearArtistMixBuilderList();
                }
                break;
              case ContentType.albums:
                if (_jellyfinApiHelper.selectedMixAlbums.isEmpty) {
                  GlobalSnackbar.message((scaffold) => AppLocalizations.of(context)!.startMixNoTracksAlbum);
                } else {
                  await _audioServiceHelper.startInstantMixForAlbums(_jellyfinApiHelper.selectedMixAlbums);
                }
                break;
              case ContentType.genres:
                if (_jellyfinApiHelper.selectedMixGenres.isEmpty) {
                  GlobalSnackbar.message((scaffold) => AppLocalizations.of(context)!.startMixNoTracksGenre);
                } else {
                  await _audioServiceHelper.startInstantMixForGenres(_jellyfinApiHelper.selectedMixGenres);
                }
                break;
              default:
            }
          } catch (e) {
            GlobalSnackbar.error(e);
          }
        },
        child: const Icon(TablerIcons.category_2),
      );
    } else {
      return null;
    }
  }

  void refreshTab(ContentType tabType) {
    refreshMap[tabType]?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (_tabController == null) {
      _buildTabController();
    }
    ref.watch(FinampUserHelper.finampCurrentUserProvider);
    // Get the filtered tab or the tabs from the user's tab order,
    // and filter them to only include enabled tabs
    final sortedTabs = widget.singleTabConfig != null
        ? [
            switch (widget.singleTabConfig!.base) {
              QueuesHomeSection() => ContentType.home,
              TabsHomeSection tabSection => tabSection.contentType,
              CollectionHomeSection() => ContentType.mixed,
            },
          ]
        : ref
              .watch(finampSettingsProvider.tabOrder)
              .where((e) => ref.watch(finampSettingsProvider.showTabs(e)) ?? false);

    final showGroupsTab = widget.singleTabConfig == null && _showGroupsTab;
    final configuredGroupIndex = PlaylistGroupsService.instance.tabPosition;
    _groupsDisplayIndex = (configuredGroupIndex < 0 || configuredGroupIndex > sortedTabs.length)
        ? sortedTabs.length
        : configuredGroupIndex;
    _effectiveTabCount = sortedTabs.length + (showGroupsTab ? 1 : 0);

    if (_effectiveTabCount != _tabController?.length) {
      _musicScreenLogger.info(
        "Rebuilding MusicScreen tab controller ($_effectiveTabCount != ${_tabController?.length})",
      );
      _buildTabController();
    }

    if (sortedTabs.isEmpty) {
      FinampSetters.setShowTabs(ContentType.home, true);
      // This widget should rebuild with an enabled tab on the next frame, just return empty for now.
      return SizedBox.shrink();
    }

    // The groups tab has no refresh callback.
    final currentForRefresh = _tabAtDisplayIndex(_tabController!.index, sortedTabs);
    if (currentForRefresh != null) {
      refreshMap[currentForRefresh] = MusicRefreshCallback();
    }

    // If this setting changes, the appbar will change its preferred height, so we need to rebuild the scaffold.
    ref.watch(finampSettingsProvider.showQuickActionsBanner);

    return PopScope(
      canPop: !isSearching,
      onPopInvokedWithResult: (popped, result) {
        if (isSearching) {
          _stopSearching();
        }
      },
      child: Scaffold(
        extendBody: true,
        appBar: FinampMusicScreenHeader(
          singleTabConfig: widget.singleTabConfig,
          sortedTabs: sortedTabs.toList(),
          showGroupsTab: showGroupsTab,
          groupTabIndex: PlaylistGroupsService.instance.tabPosition,
          tabController: _tabController,
          onSearch: () => setState(() {
            isSearching = true;
            if (_tabController != null &&
                !_tabController!.indexIsChanging &&
                _tabAtDisplayIndex(_tabController!.index, sortedTabs) == ContentType.home) {
              // we can't search on the home tab yet
              for (final tabType in sortedTabs) {
                if (tabType != ContentType.home) {
                  _tabController!.index = _displayIndexOf(tabType, sortedTabs);
                  break;
                }
              }
            }
          }),
          onStopSearch: _stopSearching,
          onUpdateSearchQuery: (value) {
            setState(() {
              searchQuery = value;
            });
          },
          refreshTab: () {
            final currentForRefresh = _tabAtDisplayIndex(_tabController!.index, sortedTabs);
            if (currentForRefresh != null) {
              refreshTab(currentForRefresh);
            }
          },
          textEditingController: textEditingController,
          isSearching: isSearching,
        ),
        bottomNavigationBar: NowPlayingBar(),
        drawerEnableOpenDragGesture: widget.showHeader,
        drawer: widget.showHeader ? const MusicScreenDrawer() : null,
        floatingActionButton: Padding(
          padding: EdgeInsets.only(right: ref.watch(finampSettingsProvider.showFastScroller) ? 24.0 : 8.0),
          child: getFloatingActionButton(sortedTabs.toList()),
        ),
        body: Builder(
          builder: (context) {
            final child = TabBarView(
              controller: _tabController,
              physics: ref.watch(finampSettingsProvider.disableGesture) || MediaQuery.disableAnimationsOf(context)
                  ? const NeverScrollableScrollPhysics()
                  : widget.singleTabConfig != null
                  ? NeverScrollableScrollPhysics()
                  : AlwaysScrollableScrollPhysics(),
              dragStartBehavior: DragStartBehavior.down,
              children: () {
                // Build the full tab sequence with the groups tab inserted at
                // its configured position, then map each entry to its view.
                final effectiveGroupsIndex = PlaylistGroupsService.instance.tabPosition < 0 ||
                        PlaylistGroupsService.instance.tabPosition > sortedTabs.length
                    ? sortedTabs.length
                    : PlaylistGroupsService.instance.tabPosition;
                final viewSequence = <ContentType?>[...sortedTabs];
                if (showGroupsTab) viewSequence.insert(effectiveGroupsIndex, null);
                return viewSequence.map((tabType) {
                if (tabType == null) return const PlaylistGroupsScreen();
                if (tabType == ContentType.home && widget.singleTabConfig == null) {
                  return HomeScreenContent(refresh: refreshMap[tabType]);
                }
                final contentTabType = tabType == ContentType.genericArtists
                    ? ref.watch(finampSettingsProvider.defaultArtistType).tabType
                    : tabType;
                sortAndFilterControllerMap[contentTabType] ??= widget.singleTabConfig != null
                    ? SortAndFilterController(
                        startingConfig: widget.singleTabConfig!.sortConfig,
                        contentType: contentTabType,
                      )
                    : SortAndFilterController.trackSettings(contentTabType);

                FinampDisplayable? displayable;
                if (widget.singleTabConfig != null) {
                  displayable = ref.watch(resolveSectionProvider(widget.singleTabConfig!)).value;
                  // TODO precache resolved sections?  Or remove baked in item somehow?  Or save items into home screen settings?
                  if (displayable == null) {
                    return SizedBox.shrink();
                  }
                  if (displayable is FinampSortable) {
                    displayable = displayable.copyWith(
                      ref
                          .watch(resolveSortProvider(sortAndFilterControllerMap[contentTabType]!))
                          .copyWithSearch(searchQuery),
                    );
                  }
                } else {
                  displayable = MusicScreenPlayable(
                    tab: contentTabType,
                    library: currentLibraryPlaceholder,
                    source: musicScreenSource,
                    sortConfig: ref
                        .watch(resolveSortProvider(sortAndFilterControllerMap[contentTabType]!))
                        .copyWithSearch(searchQuery),
                  );
                }

                return Column(
                  children: [
                    if (displayable is FinampSortable)
                      SortAndFilterRow(
                        contentType: contentTabType,
                        controller: sortAndFilterControllerMap[contentTabType]!,
                        allowFilters: widget.allowFilters,
                      ),
                    ArtistTypeSelectionRow(
                      tabType: tabType,
                      defaultArtistType: ref.watch(finampSettingsProvider.defaultArtistType),
                      refreshTab: refreshTab,
                      singleTabConfig: widget.singleTabConfig,
                    ),
                    Expanded(
                      // Prevent track highlight background from showing on header
                      child: Material(
                        child: MusicScreenTabView(
                          refresh: refreshMap[tabType],
                          allowTrackGestures: widget.singleTabConfig != null,
                          displayable: displayable,
                        ),
                      ),
                    ),
                  ],
                );
                }).toList();
              }(),
            );

            // This tracks whether the latest scroll was the tabbar or a child widget.
            // The drawer open gesture ignores the gesture arena because it always looses to the tab view, and instead
            // uses this variable and a check of the tab index to determine when to fire.
            bool tabbarScrolling = false;

            if (Platform.isAndroid || Platform.isIOS) {
              return TransparentRightSwipeDetector(
                action: (wonArena) {
                  if (_tabController?.index == 0 &&
                      (wonArena || tabbarScrolling) &&
                      !ref.watch(finampSettingsProvider.disableGesture)) {
                    Scaffold.of(context).openDrawer();
                    // showFinampMainMenu(context: context);
                  }
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is ScrollStartNotification) {
                      if (notification.depth == 0) {
                        tabbarScrolling = true;
                      } else {
                        tabbarScrolling = false;
                      }
                    }
                    return false;
                  },
                  child: child,
                ),
              );
            }

            return child;
          },
        ),
      ),
    );
  }
}

// This class causes a horizontal swipe to be processed even when another widget
// wins the GestureArena.
class _TransparentSwipeRecognizer extends HorizontalDragGestureRecognizer {
  _TransparentSwipeRecognizer({super.debugOwner, super.supportedDevices});

  bool wonArena = false;

  @override
  void rejectGesture(int pointer) {
    wonArena = false;
    super.acceptGesture(pointer);
  }

  @override
  void acceptGesture(int pointer) {
    wonArena = true;
    super.acceptGesture(pointer);
  }
}

// This class is a cut-down version of SimplifiedGestureDetector/GestureDetector,
// but using _TransparentSwipeRecognizer instead of HorizontalDragGestureRecognizer
// to allow both it and the TabBarView to process the same gestures.
class TransparentRightSwipeDetector extends StatefulWidget {
  const TransparentRightSwipeDetector({super.key, this.child, required this.action});

  final Widget? child;

  final void Function(bool wonArena) action;

  @override
  State<TransparentRightSwipeDetector> createState() => _TransparentRightSwipeDetectorState();
}

class _TransparentRightSwipeDetectorState extends State<TransparentRightSwipeDetector> {
  late double _devicePixelRatio;

  @override
  Widget build(BuildContext context) {
    /// Device types that scrollables should accept drag gestures from by default.
    const Set<PointerDeviceKind> supportedDevices = <PointerDeviceKind>{
      PointerDeviceKind.touch,
      PointerDeviceKind.stylus,
      PointerDeviceKind.invertedStylus,
      PointerDeviceKind.trackpad,
      // The VoiceAccess sends pointer events with unknown type when scrolling
      // scrollables.
      PointerDeviceKind.unknown,
    };

    _devicePixelRatio = MediaQuery.devicePixelRatioOf(context);

    final Map<Type, GestureRecognizerFactory> gestures = <Type, GestureRecognizerFactory>{};
    gestures[_TransparentSwipeRecognizer] = GestureRecognizerFactoryWithHandlers<_TransparentSwipeRecognizer>(
      () => _TransparentSwipeRecognizer(debugOwner: this, supportedDevices: supportedDevices),
      (_TransparentSwipeRecognizer instance) {
        instance
          ..onStart = ((details) => _onHorizontalDragStart(details, instance))
          ..onUpdate = ((details) => _onHorizontalDragUpdate(details, instance))
          ..onEnd = ((details) => _onHorizontalDragEnd(details, instance))
          ..supportedDevices = supportedDevices;
      },
    );

    return RawGestureDetector(gestures: gestures, child: widget.child);
  }

  Offset? _initialSwipeOffset;

  void _onHorizontalDragStart(DragStartDetails details, _TransparentSwipeRecognizer instance) {
    _initialSwipeOffset = details.globalPosition;
  }

  bool _isRightHorizontal(Offset finalOffset, double minValue) {
    assert(minValue <= 0);
    final initialOffset = _initialSwipeOffset;
    if (initialOffset != null) {
      final horizontalOffset = initialOffset.dx - finalOffset.dx;
      final verticalOffset = initialOffset.dy - finalOffset.dy;
      // Only trigger if swipe angle primarily horizontal
      if (horizontalOffset <= minValue && horizontalOffset.abs() > verticalOffset.abs() * 1.5) {
        return true;
      }
    }
    return false;
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details, _TransparentSwipeRecognizer instance) {
    if (_isRightHorizontal(details.globalPosition, -100)) {
      _initialSwipeOffset = null;
      widget.action(instance.wonArena);
    }
  }

  void _onHorizontalDragEnd(DragEndDetails details, _TransparentSwipeRecognizer instance) {
    if (details.primaryVelocity != null && _isRightHorizontal(details.globalPosition, -10.0)) {
      final horizontalVelocity = details.velocity.pixelsPerSecond.dx;
      final verticalVelocity = details.velocity.pixelsPerSecond.dy;
      // This minimum velocity is copied from ScrollPhysics
      if (horizontalVelocity > 1.0 / (0.050 * _devicePixelRatio) &&
          horizontalVelocity.abs() > verticalVelocity.abs() * 1.5) {
        widget.action(instance.wonArena);
      }
    }
    _initialSwipeOffset = null;
  }
}
