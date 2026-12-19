import 'package:finamp/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/finamp_settings_helper.dart';

/// "Lossless transcode (APE/ALAC)" switch.
///
/// When on (default), APE and ALAC files are transcoded by Jellyfin to
/// lossless FLAC so ExoPlayer on Android can play them. When off, those files
/// are direct-played as-is — useful on devices that natively decode APE/ALAC.
/// Independent of the global [FinampSettings.shouldTranscode] switch.
class LosslessTranscodeSwitch extends ConsumerWidget {
  const LosslessTranscodeSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SwitchListTile.adaptive(
      title: Text(AppLocalizations.of(context)!.losslessTranscodeApeAlac),
      subtitle: Text(AppLocalizations.of(context)!.losslessTranscodeApeAlacSubtitle),
      value: ref.watch(finampSettingsProvider.losslessTranscodeApeAlac),
      onChanged: FinampSetters.setLosslessTranscodeApeAlac,
    );
  }
}
