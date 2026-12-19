import 'package:finamp/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/finamp_settings_helper.dart';

/// "Transcode on cellular, direct play on Wi-Fi" switch.
///
/// Only meaningful while transcoding is enabled, so the tile is disabled (but
/// still shows the stored value) when [FinampSettings.shouldTranscode] is off.
class CellularTranscodeSwitch extends ConsumerWidget {
  const CellularTranscodeSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transcodingEnabled = ref.watch(finampSettingsProvider.shouldTranscode);

    return SwitchListTile.adaptive(
      title: Text(AppLocalizations.of(context)!.transcodeOnCellularOnly),
      subtitle: Text(AppLocalizations.of(context)!.transcodeOnCellularOnlySubtitle),
      value: ref.watch(finampSettingsProvider.transcodeOnCellularOnly),
      onChanged: transcodingEnabled ? FinampSetters.setTranscodeOnCellularOnly : null,
    );
  }
}
