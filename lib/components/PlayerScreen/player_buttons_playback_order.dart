import 'package:finamp/components/Shortcuts/global_shortcut_manager.dart';
import 'package:finamp/components/Shortcuts/music_control_shortcuts.dart';
import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/l10n/app_localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/services/feedback_helper.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:finamp/services/queue_service.dart';
import 'package:finamp/utils/locale_helper.dart';
import 'package:finamp/utils/platform_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

class PlayerButtonsPlaybackOrder extends StatelessWidget {
  final audioHandler = GetIt.instance<MusicPlayerBackgroundTask>();
  final _queueService = GetIt.instance<QueueService>();

  PlayerButtonsPlaybackOrder({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: _queueService.getPlaybackOrderModeStream(),
      initialData: _queueService.playbackOrderMode,
      builder: (BuildContext context, snapshot) {
        final mode = snapshot.data!;
        final shortcutHint = GlobalShortcuts.getDisplay(TogglePlaybackOrderIntent);
        final playbackOrderHint = _localizedModeLabel(context, mode);
        return IconButton(
          tooltip: getStringComponentsInLocaleOrder(context, [
            playbackOrderHint,
            if (isDesktop) "($shortcutHint)",
          ], separator: "\n"),
          onPressed: () => _showPlaybackOrderMenu(context, mode),
          icon: _PlaybackModeIcon(mode),
        );
      },
    );
  }

  Future<void> _showPlaybackOrderMenu(BuildContext context, PlaybackOrderMode currentMode) async {
    FeedbackHelper.feedback(FeedbackType.light);
    final l10n = AppLocalizations.of(context)!;

    final modes = <PlaybackOrderMode>[
      PlaybackOrderMode.linearAll,
      PlaybackOrderMode.shuffledAll,
      PlaybackOrderMode.linearAlbum,
      PlaybackOrderMode.shuffledAlbum,
      PlaybackOrderMode.linearArtist,
      PlaybackOrderMode.shuffledArtist,
      PlaybackOrderMode.linearFavorite,
      PlaybackOrderMode.shuffledFavorite,
    ];

    final result = await showModalBottomSheet<PlaybackOrderMode>(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20.0))),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(l10n.playbackOrderMenuTitle, style: Theme.of(sheetContext).textTheme.titleMedium),
            ),
            ...modes.map(
              (mode) => ListTile(
                leading: _PlaybackModeIcon(mode),
                title: Text(_localizedModeLabel(sheetContext, mode)),
                selected: mode == currentMode,
                selectedTileColor: Theme.of(sheetContext).colorScheme.primaryContainer.withAlpha(80),
                onTap: () => Navigator.of(sheetContext).pop(mode),
              ),
            ),
          ],
        ),
      ),
    );

    if (result == null || !context.mounted) return;
    final count = await _queueService.applyPlaybackOrderMode(result);
    if (!context.mounted) return;
    if (result.scope != PlaybackOrderScope.all && count <= 0) {
      GlobalSnackbar.message((snackbarContext) {
        final l10n = AppLocalizations.of(snackbarContext)!;
        return switch (result.scope) {
          PlaybackOrderScope.album => l10n.randomShuffleAlbumNoMatch,
          PlaybackOrderScope.artist => l10n.randomShuffleArtistNoMatch,
          PlaybackOrderScope.favorite => l10n.randomShuffleFavoriteNoMatch,
          PlaybackOrderScope.all => l10n.randomShuffleAlbumNoMatch,
        };
      });
    }
  }

  String _localizedModeLabel(BuildContext context, PlaybackOrderMode mode) {
    final l10n = AppLocalizations.of(context)!;
    return switch (mode) {
      PlaybackOrderMode.linearAll => l10n.playbackOrderLinearButtonLabel,
      PlaybackOrderMode.shuffledAll => l10n.playbackOrderShuffledButtonLabel,
      PlaybackOrderMode.linearAlbum => l10n.playbackOrderLinearAlbum,
      PlaybackOrderMode.shuffledAlbum => l10n.randomShuffleAlbum,
      PlaybackOrderMode.linearArtist => l10n.playbackOrderLinearArtist,
      PlaybackOrderMode.shuffledArtist => l10n.randomShuffleArtist,
      PlaybackOrderMode.linearFavorite => l10n.playbackOrderLinearFavorite,
      PlaybackOrderMode.shuffledFavorite => l10n.randomShuffleFavorite,
    };
  }
}

/// Icon for a playback mode: the base order icon (right arrows for linear,
/// shuffle arrows for shuffled) with an optional badge for album (disc) or
/// artist (person).
class _PlaybackModeIcon extends StatelessWidget {
  const _PlaybackModeIcon(this.mode);

  final PlaybackOrderMode mode;

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color;
    final IconData base = mode.order == FinampPlaybackOrder.shuffled
        ? TablerIcons.arrows_shuffle
        : TablerIcons.arrows_right;

    final IconData? badge = switch (mode.scope) {
      PlaybackOrderScope.all => null,
      PlaybackOrderScope.album => TablerIcons.disc,
      PlaybackOrderScope.artist => TablerIcons.user,
      PlaybackOrderScope.favorite => TablerIcons.heart,
    };

    if (badge == null) return Icon(base);

    return SizedBox(
      width: 24,
      height: 24,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(base, color: color, size: 22),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                shape: BoxShape.circle,
              ),
              child: Icon(badge, color: color, size: 11),
            ),
          ),
        ],
      ),
    );
  }
}
