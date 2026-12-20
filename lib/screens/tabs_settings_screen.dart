import 'package:finamp/components/finamp_app_bar_back_button.dart';
import 'package:finamp/l10n/app_localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../components/LayoutSettingsScreen/TabsSettingsScreen/hide_tab_toggle.dart';
import '../services/playlist_groups_service.dart';

class TabsSettingsScreen extends ConsumerWidget {
  const TabsSettingsScreen({super.key});

  static const routeName = "/settings/tabs";

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabOrder = ref.watch(finampSettingsProvider.tabOrder).where((x) => x.isTab).toList();

    // Reset tab order if something funny is going on
    if (tabOrder.length != DefaultSettings.tabOrder.length ||
        tabOrder.toSet().length != DefaultSettings.tabOrder.length) {
      FinampSetters.setTabOrder(DefaultSettings.tabOrder);
    }

    final groupsService = PlaylistGroupsService.instance;

    // A single ordered list mixing the real tabs with the groups tab (null).
    // This lets the groups tab be dragged to any position alongside the tabs.
    final items = List<ContentType?>.from(tabOrder);
    final insertAt = groupsService.tabPosition < 0
        ? items.length
        : groupsService.tabPosition.clamp(0, items.length);
    items.insert(insertAt, null);

    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.tabs),
        leading: FinampAppBarBackButton(),
        actions: [
          FinampSettingsHelper.makeSettingsResetButtonWithDialog(context, FinampSettingsHelper.resetTabsSettings),
        ],
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: groupsService.revision,
        builder: (context, revision, child) => ListView(
          padding: const EdgeInsets.only(bottom: 200.0),
          children: [
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                if (item == null) {
                  return SwitchListTile.adaptive(
                    key: const ValueKey("groups"),
                    title: Text(AppLocalizations.of(context)!.playlistGroupsTitle),
                    secondary: ReorderableDragStartListener(
                      index: index,
                      child: const Icon(Icons.drag_handle),
                    ),
                    value: groupsService.showTab,
                    onChanged: (value) => groupsService.setShowTab(value),
                  );
                }
                return HideTabToggle(tabContentType: item, key: ValueKey(item), index: index);
              },
              onReorderItem: (oldIndex, newIndex) {
                final reordered = List<ContentType?>.from(items);
                final moved = reordered.removeAt(oldIndex);
                reordered.insert(newIndex, moved);

                final newTabOrder = reordered.whereType<ContentType>().toList();
                final newGroupsIndex = reordered.indexOf(null);
                FinampSetters.setTabOrder(newTabOrder);
                groupsService.setTabPosition(newGroupsIndex);
              },
            ),
          ],
        ),
      ),
    );
  }
}
