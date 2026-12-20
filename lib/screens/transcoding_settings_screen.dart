import 'dart:io';

import 'package:finamp/components/SettingsScreen/finamp_settings_dropdown.dart';
import 'package:finamp/components/TranscodingSettingsScreen/bitrate_selector.dart';
import 'package:finamp/components/TranscodingSettingsScreen/cellular_transcode_switch.dart';
import 'package:finamp/components/TranscodingSettingsScreen/transcode_switch.dart';
import 'package:finamp/components/finamp_app_bar_back_button.dart';
import 'package:finamp/l10n/app_localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/services/decoder_config_service.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TranscodingSettingsScreen extends StatefulWidget {
  const TranscodingSettingsScreen({super.key});
  static const routeName = "/settings/transcoding";
  @override
  State<TranscodingSettingsScreen> createState() => _TranscodingSettingsScreenState();
}

class _TranscodingSettingsScreenState extends State<TranscodingSettingsScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.transcoding),
        leading: FinampAppBarBackButton(),
        actions: [
          FinampSettingsHelper.makeSettingsResetButtonWithDialog(
            context,
            FinampSettingsHelper.resetTranscodingSettings,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 200.0),
        children: [
          const TranscodeSwitch(),
          const CellularTranscodeSwitch(),
          const ViewDecoderConfigListTile(),
          const ClearDecoderConfigListTile(),
          const StreamingTranscodingFormatDropdownListTile(),
          const BitrateSelector(),
          Divider(),
          const DownloadTranscodeEnableDropdownListTile(),
          const DownloadTranscodeCodecDropdownListTile(),
          const DownloadBitrateSelector(),
          Divider(),
          const MultichannelHandlingSelector(),
        ],
      ),
    );
  }
}

class DownloadBitrateSelector extends ConsumerWidget {
  const DownloadBitrateSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transcodeProfile = ref.watch(finampSettingsProvider.downloadTranscodingProfile);
    return Column(
      children: [
        ListTile(
          title: Text(AppLocalizations.of(context)!.downloadBitrate),
          subtitle: Text(AppLocalizations.of(context)!.downloadBitrateSubtitle),
        ),
        // We do all of this division/multiplication because Jellyfin wants us to specify bitrates in bits, not kilobits.
        Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Slider(
              min: 64,
              max: 320,
              value: (transcodeProfile.stereoBitrate / 1000).clamp(64, 320),
              divisions: 8,
              label: transcodeProfile.bitrateKbps,
              onChanged: (value) => FinampSetters.setDownloadTranscodeBitrate((value * 1000).toInt()),
              autofocus: false,
              focusNode: FocusNode(skipTraversal: true, canRequestFocus: false),
            ),
            Text(transcodeProfile.bitrateKbps, style: Theme.of(context).textTheme.titleMedium),
            SizedBox(height: 12),
          ],
        ),
      ],
    );
  }
}

class DownloadTranscodeEnableDropdownListTile extends ConsumerWidget {
  const DownloadTranscodeEnableDropdownListTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: Text(AppLocalizations.of(context)!.downloadTranscodeEnableTitle),
      subtitle: FinampSettingsDropdown<TranscodeDownloadsSetting>(
        dropdownItems: TranscodeDownloadsSetting.values
            .map(
              (e) => DropdownMenuEntry<TranscodeDownloadsSetting>(
                value: e,
                label: AppLocalizations.of(context)!.downloadTranscodeEnableOption(e.name),
              ),
            )
            .toList(),
        selectedValue: ref.watch(finampSettingsProvider.shouldTranscodeDownloads),
        onSelected: FinampSetters.setShouldTranscodeDownloads.ifNonNull,
      ),
    );
  }
}

class DownloadTranscodeCodecDropdownListTile extends ConsumerWidget {
  const DownloadTranscodeCodecDropdownListTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: Text(AppLocalizations.of(context)!.downloadTranscodeCodecTitle),
      subtitle: FinampSettingsDropdown<FinampTranscodingCodec>(
        dropdownItems: FinampTranscodingCodec.values
            .where((element) => !Platform.isIOS || element.iosCompatible)
            .where((element) => element != FinampTranscodingCodec.original)
            .map((e) => DropdownMenuEntry<FinampTranscodingCodec>(value: e, label: e.name.toUpperCase()))
            .toList(),
        selectedValue: ref.watch(finampSettingsProvider.downloadTranscodingProfile).codec,
        onSelected: FinampSetters.setDownloadTranscodingCodec.ifNonNull,
      ),
    );
  }
}

class StreamingTranscodingFormatDropdownListTile extends ConsumerWidget {
  const StreamingTranscodingFormatDropdownListTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: Text(AppLocalizations.of(context)!.transcodingStreamingFormatTitle),
      subtitle: Column(
        spacing: 4.0,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(AppLocalizations.of(context)!.transcodingStreamingFormatSubtitle),
          FinampSettingsDropdown<FinampTranscodingStreamingFormat>(
            dropdownItems: FinampTranscodingStreamingFormat.values
                .map(
                  (e) => DropdownMenuEntry<FinampTranscodingStreamingFormat>(
                    value: e,
                    label: "${e.codec}+${e.container}".toUpperCase(),
                  ),
                )
                .toList(),
            selectedValue: ref.watch(finampSettingsProvider.transcodingStreamingFormat),
            onSelected: FinampSetters.setTranscodingStreamingFormat.ifNonNull,
          ),
        ],
      ),
    );
  }
}

class MultichannelHandlingSelector extends ConsumerWidget {
  const MultichannelHandlingSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      title: Text(AppLocalizations.of(context)!.multichannelHandlingTitle),
      subtitle: Column(
        spacing: 4.0,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(AppLocalizations.of(context)!.multichannelHandlingSubtitle),
          FinampSettingsDropdown<MultichannelHandlingSetting>(
            dropdownItems: MultichannelHandlingSetting.values
                .map(
                  (e) => DropdownMenuEntry<MultichannelHandlingSetting>(
                    value: e,
                    label: AppLocalizations.of(context)!.multichannelHandlingOption(e.name),
                  ),
                )
                .toList(),
            selectedValue: ref.watch(finampSettingsProvider.multichannelHandlingSetting),
            onSelected: FinampSetters.setMultichannelHandlingSetting.ifNonNull,
          ),
        ],
      ),
    );
  }
}


/// Shows the on-device per-codec decoder config written by the automatic
/// probe. Every direct-played format gets one entry with its hardware-decode
/// result; the raw decoder_config.json is shown below the readable list.
class ViewDecoderConfigListTile extends StatelessWidget {
  const ViewDecoderConfigListTile({super.key});

  String _tierLabel(BuildContext context, int tier) {
    final l10n = AppLocalizations.of(context)!;
    switch (tier) {
      case 1:
        return l10n.decoderTierHardware;
      case 2:
        return l10n.decoderTierSoftware;
      case 3:
        return l10n.decoderTierTranscode;
      default:
        return tier.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.visibility_outlined),
      title: Text(AppLocalizations.of(context)!.viewDecoderConfig),
      subtitle: Text(AppLocalizations.of(context)!.viewDecoderConfigSubtitle),
      onTap: () async {
        final service = DecoderConfigService.instance;
        await service.refresh();
        final codecs = await service.allCodecs();
        final raw = await service.prettyJson();
        final path = await service.configFilePath();
        if (!context.mounted) return;

        final l10n = AppLocalizations.of(context)!;
        await showDialog<void>(
          context: context,
          builder: (dialogContext) {
            final sortedKeys = codecs.keys.toList()..sort();
            return AlertDialog(
              title: Text(l10n.viewDecoderConfig),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(path, style: Theme.of(dialogContext).textTheme.bodySmall),
                      const SizedBox(height: 12),
                      if (sortedKeys.isEmpty)
                        Text(l10n.decoderConfigEmpty)
                      else
                        ...sortedKeys.map((key) {
                          final entry = codecs[key]!;
                          final tier = entry["tier"] is int ? entry["tier"] as int : 1;
                          final tested = entry["tested"] == true;
                          final status = tested
                              ? _tierLabel(dialogContext, tier)
                              : "${l10n.decoderStatusUntested} (${_tierLabel(dialogContext, tier)})";
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(key.toUpperCase()),
                            subtitle: Text("${l10n.decoderStatusLabel}: $status"),
                          );
                        }),
                      const Divider(),
                      Text(l10n.decoderConfigRawJson, style: Theme.of(dialogContext).textTheme.titleSmall),
                      const SizedBox(height: 6),
                      SelectableText(
                        raw,
                        style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(fontFamily: "monospace"),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(MaterialLocalizations.of(dialogContext).okButtonLabel),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Deletes the decoder_config.json written by the automatic decoder probe.
/// The next play of every codec will detect the system decoder again.
class ClearDecoderConfigListTile extends StatelessWidget {
  const ClearDecoderConfigListTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.delete_outline),
      title: Text(AppLocalizations.of(context)!.clearDecoderConfig),
      subtitle: Text(AppLocalizations.of(context)!.clearDecoderConfigSubtitle),
      onTap: () async {
        await DecoderConfigService.instance.clear();
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.decoderConfigCleared)),
        );
      },
    );
  }
}
