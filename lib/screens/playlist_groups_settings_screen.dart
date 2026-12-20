import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:finamp/components/finamp_app_bar_back_button.dart';
import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/extensions/localizations.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/playlist_groups_provider.dart';
import 'package:finamp/services/playlist_groups_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

/// Management screen for playlist groups. Everything that mutates groups
/// (create / rename / delete / membership / import / export) lives here; the
/// groups tab itself is display-only.
class PlaylistGroupsSettingsScreen extends ConsumerStatefulWidget {
  const PlaylistGroupsSettingsScreen({super.key});

  static const routeName = "/settings/playlistGroups";

  @override
  ConsumerState<PlaylistGroupsSettingsScreen> createState() => _PlaylistGroupsSettingsScreenState();
}

class _PlaylistGroupsSettingsScreenState extends ConsumerState<PlaylistGroupsSettingsScreen> {
  final _service = PlaylistGroupsService.instance;

  Future<void> _onAddGroup() async {
    final l10n = context.l10n;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.playlistGroupsNewGroup),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: l10n.playlistGroupsNameHint),
          maxLines: 1,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.genericCancel),
          ),
          TextButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.isNotEmpty) Navigator.of(dialogContext).pop(value);
            },
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    if (name?.isNotEmpty ?? false) {
      await _service.addGroup(name!);
    }
  }

  Future<void> _onRenameGroup(PlaylistGroup group) async {
    final l10n = context.l10n;
    final controller = TextEditingController(text: group.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.playlistGroupsRenameGroup),
        content: TextField(controller: controller, autofocus: true, maxLines: 1),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.genericCancel),
          ),
          TextButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.isNotEmpty) Navigator.of(dialogContext).pop(value);
            },
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    if (name?.isNotEmpty ?? false) {
      await _service.renameGroup(group.id, name!);
    }
  }

  Future<void> _onDeleteGroup(PlaylistGroup group) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.playlistGroupsDeleteGroup),
        content: Text(l10n.playlistGroupsDeleteConfirm(group.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.genericCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.playlistGroupsDelete),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await _service.removeGroup(group.id);
    }
  }

  Future<void> _onEditMembers(PlaylistGroup group) async {
    final l10n = context.l10n;
    final playlistsAsync = ref.read(allPlaylistsProvider);
    List<BaseItemDto> playlists = [];
    if (playlistsAsync.hasValue) {
      playlists = playlistsAsync.value ?? [];
    } else {
      try {
        playlists = await ref.read(allPlaylistsProvider.future);
      } catch (e) {
        if (mounted) GlobalSnackbar.error(e);
        return;
      }
    }

    if (!mounted) return;
    // Only playlists that are still unassigned (or already belong to this
    // group) are selectable. Playlists owned by another group are hidden.
    final availablePlaylists = playlists.where((playlist) {
      final owner = _service.groupIdForPlaylist(playlist.id.toString());
      return owner == null || owner == group.id;
    }).toList();
    final selected = <String, bool>{for (final id in group.playlistIds) id: true};
    // Deterministic order: unselected first, already-selected last, and each
    // group sorted by name. Using a total order (no 0 for distinct items)
    // avoids Dart's unstable sort scrambling the list differently per subset.
    final orderedPlaylists = [...availablePlaylists]
      ..sort((a, b) {
        final aSelected = selected[a.id.toString()] ?? false;
        final bSelected = selected[b.id.toString()] ?? false;
        if (aSelected != bSelected) return aSelected ? 1 : -1;
        final aSort = (a.nameForSorting ?? a.name ?? "").toLowerCase();
        final bSort = (b.nameForSorting ?? b.name ?? "").toLowerCase();
        final nameCompare = aSort.compareTo(bSort);
        if (nameCompare != 0) return nameCompare;
        // Final tie-breaker keeps the order fully deterministic.
        return a.id.toString().compareTo(b.id.toString());
      });

    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(
                  l10n.playlistGroupsSelectPlaylists(group.name),
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              Flexible(
                child: orderedPlaylists.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24.0),
                        child: Text(
                          l10n.playlistGroupsNoAvailable,
                          textAlign: TextAlign.center,
                          style: Theme.of(sheetContext).textTheme.bodyMedium,
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: orderedPlaylists.length,
                        itemBuilder: (listContext, index) {
                          final playlist = orderedPlaylists[index];
                          final id = playlist.id.toString();
                          final isSelected = selected[id] ?? false;
                          return ListTile(
                            title: Text(playlist.name ?? l10n.unknownName),
                            trailing: Checkbox(
                              value: isSelected,
                              onChanged: (value) => setSheetState(() => selected[id] = value ?? false),
                            ),
                            onTap: () => setSheetState(() => selected[id] = !isSelected),
                          );
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(sheetContext).pop(false),
                      child: Text(l10n.genericCancel),
                    ),
                    const SizedBox(width: 12),
                    FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(true),
                      child: Text(l10n.save),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (changed ?? false) {
      for (final entry in selected.entries) {
        final playlistId = entry.key;
        final currentOwner = _service.groupIdForPlaylist(playlistId);
        if (entry.value) {
          if (currentOwner != group.id) {
            await _service.setPlaylistGroup(playlistId, group.id);
          }
        } else if (currentOwner == group.id) {
          await _service.setPlaylistGroup(playlistId, null);
        }
      }
    }
  }

  Future<void> _onExport() async {
    final l10n = context.l10n;
    try {
      final bytes = utf8.encode(jsonEncode(_service.toExportJson()));
      await FilePicker.saveFile(
        fileName: "finamp-playlist-groups.json",
        type: FileType.custom,
        allowedExtensions: const ["json"],
        bytes: bytes,
      );
      if (mounted) GlobalSnackbar.message((_) => l10n.playlistGroupsExportSuccess);
    } catch (e) {
      if (mounted) GlobalSnackbar.error(e);
    }
  }

  Future<void> _onImport() async {
    final l10n = context.l10n;
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ["json"],
      );
      if (result == null || result.files.isEmpty) return;
      final path = result.files.single.path;
      if (path == null) return;
      final raw = await File(path).readAsString();
      await _service.importFromJson(raw);
      if (mounted) GlobalSnackbar.message((_) => l10n.playlistGroupsImportSuccess);
    } catch (e) {
      if (mounted) GlobalSnackbar.error(e);
    }
  }

  Widget _buildGroupTile(PlaylistGroup group, List<BaseItemDto> playlists) {
    final l10n = context.l10n;
    final expanded = !_service.isCollapsed(group.id);
    return Card(
      key: ValueKey(group.id),
      margin: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 1.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text(
              group.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(expanded ? TablerIcons.chevron_up : TablerIcons.chevron_down),
                  onPressed: () => _service.setCollapsed(group.id, expanded),
                ),
                ReorderableDragStartListener(
                  index: _service.groups.indexWhere((g) => g.id == group.id),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4.0),
                    child: Icon(TablerIcons.grip_vertical, size: 20),
                  ),
                ),
                IconButton(
                  tooltip: l10n.playlistGroupsEditMembers,
                  icon: const Icon(TablerIcons.list_check),
                  onPressed: () => _onEditMembers(group),
                ),
                IconButton(
                  tooltip: l10n.playlistGroupsRenameGroup,
                  icon: const Icon(TablerIcons.pencil),
                  onPressed: () => _onRenameGroup(group),
                ),
                IconButton(
                  tooltip: l10n.playlistGroupsDeleteGroup,
                  icon: const Icon(TablerIcons.trash),
                  onPressed: () => _onDeleteGroup(group),
                ),
              ],
            ),
          ),
          if (expanded)
            if (group.playlistIds.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(56.0, 0, 16.0, 16.0),
                child: Text(
                  l10n.playlistGroupsEmpty,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).disabledColor),
                ),
              )
            else
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: group.playlistIds.length,
                onReorderItem: (oldIndex, newIndex) => _service.reorderPlaylistsInGroup(group.id, oldIndex, newIndex),
                itemBuilder: (listContext, index) {
                  final id = group.playlistIds[index];
                  final name = playlists.where((p) => p.id.toString() == id).map((p) => p.name ?? id).firstOrNull ?? id;
                  return ListTile(
                    key: ValueKey(id),
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 16.0, right: 16.0),
                    leading: ReorderableDragStartListener(
                      index: index,
                      child: const Icon(TablerIcons.grip_vertical, size: 20),
                    ),
                    title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(
                      tooltip: l10n.playlistGroupsRemove,
                      icon: const Icon(TablerIcons.x),
                      onPressed: () => _service.setPlaylistGroup(id, null),
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isOffline = ref.watch(finampSettingsProvider.isOffline);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.playlistGroupsTitle),
        leading: const FinampAppBarBackButton(),
        actions: [
          IconButton(
            tooltip: l10n.playlistGroupsImport,
            icon: const Icon(TablerIcons.file_import),
            onPressed: _onImport,
          ),
          IconButton(
            tooltip: l10n.playlistGroupsExport,
            icon: const Icon(TablerIcons.file_export),
            onPressed: _onExport,
          ),
        ],
      ),
      body: ValueListenableBuilder<int>(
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
          final playlistsAsync = ref.watch(allPlaylistsProvider);
          return Column(
            children: [
              Expanded(
                child: playlistsAsync.when(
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
                  data: (playlists) => _service.groups.isEmpty
                      ? ListView(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(32.0),
                              child: Text(
                                l10n.playlistGroupsNoGroups,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyLarge,
                              ),
                            ),
                          ],
                        )
                      : ReorderableListView.builder(
                          buildDefaultDragHandles: false,
                          itemCount: _service.groups.length,
                          onReorderItem: (oldIndex, newIndex) => _service.reorderGroups(oldIndex, newIndex),
                          itemBuilder: (listContext, index) {
                            final group = _service.groups[index];
                            return _buildGroupTile(group, playlists);
                          },
                        ),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: FilledButton.icon(
                    onPressed: _onAddGroup,
                    icon: const Icon(TablerIcons.plus),
                    label: Text(l10n.playlistGroupsNewGroup),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
