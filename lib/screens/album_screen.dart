import 'package:finamp/components/AlbumScreen/album_screen_content.dart';
import 'package:finamp/components/now_playing_bar.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AlbumScreen extends ConsumerWidget {
  const AlbumScreen({super.key, this.parent, this.genreFilter});

  static const routeName = "/music/album";

  /// The album to show. Can also be provided as an argument in a named route
  final BaseItemDto? parent;

  // The genreFilter to apply
  final BaseItemDto? genreFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BaseItemDto resolvedParent = parent ?? ModalRoute.settingsOf(context)!.arguments as BaseItemDto;

    return Scaffold(
      // Keep the scrollable body ABOVE the mini player. With extendBody:true
      // the body (and therefore the fast-scroll overlay's track) stretched all
      // the way to the physical screen bottom while the mini player floated on
      // top of it — the visible scrollbar thumb stopped at the mini player's
      // top edge, but the touch mapping only reached "last track" at the very
      // bottom of the screen. Aligning the viewport with the visible area puts
      // the thumb and the finger on the same track.
      extendBody: false,
      body: AlbumScreenContent(parent: resolvedParent, genreFilter: genreFilter),
      bottomNavigationBar: const NowPlayingBar(),
    );
  }
}
