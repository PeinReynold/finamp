import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';

/// A user-defined group that a set of playlists belongs to.
///
/// Groups and their memberships are purely client-side: they live in
/// SharedPreferences on this device and are never written back to Jellyfin.
/// A playlist can belong to at most one group (membership is unique).
class PlaylistGroup {
  const PlaylistGroup({required this.id, required this.name, required this.playlistIds});

  final String id;
  final String name;
  final List<String> playlistIds;

  PlaylistGroup copyWith({String? name, List<String>? playlistIds}) => PlaylistGroup(
        id: id,
        name: name ?? this.name,
        playlistIds: playlistIds ?? this.playlistIds,
      );

  Map<String, dynamic> toJson() => {
        "id": id,
        "name": name,
        "playlistIds": playlistIds,
      };

  factory PlaylistGroup.fromJson(Map<String, dynamic> json) => PlaylistGroup(
        id: json["id"] as String,
        name: json["name"] as String,
        playlistIds: (json["playlistIds"] as List<dynamic>? ?? []).map((e) => e as String).toList(),
      );
}

/// Local store for playlist groups and per-playlist membership.
///
/// Keys:
///  - `playlistGroups` : JSON list of [PlaylistGroup]
///  - `showPlaylistGroupsTab` : whether the Groups tab is visible (default true)
class PlaylistGroupsService {
  PlaylistGroupsService._();

  static final PlaylistGroupsService instance = PlaylistGroupsService._();

  static const String _groupsKey = "playlistGroups";
  static const String _showTabKey = "showPlaylistGroupsTab";
  static const String _tabPositionKey = "playlistGroupsTabPosition";
  static const String _collapsedKey = "playlistGroupsCollapsed";

  List<PlaylistGroup> _groups = [];
  bool _showTab = true;
  /// Insertion index of the groups tab among the full tab order. -1 means end.
  int _tabPosition = -1;
  /// Groups the user has collapsed. Persisted so it survives tab switches and
  /// cold starts.
  final Set<String> _collapsedGroupIds = {};

  /// Bumped whenever groups change so UI can listen and rebuild.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  List<PlaylistGroup> get groups => List.unmodifiable(_groups);
  bool get showTab => _showTab;
  int get tabPosition => _tabPosition;

  bool isCollapsed(String groupId) => _collapsedGroupIds.contains(groupId);

  Future<void> setCollapsed(String groupId, bool collapsed) async {
    if (collapsed) {
      _collapsedGroupIds.add(groupId);
    } else {
      _collapsedGroupIds.remove(groupId);
    }
    // Refresh immediately, persist in the background.
    revision.value++;
    final snapshot = _collapsedGroupIds.toList();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_collapsedKey, snapshot);
    } catch (_) {
      // Local display preference: ignore persistence errors.
    }
  }

  Future<void> setTabPosition(int value) async {
    _tabPosition = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_tabPositionKey, value);
    } catch (_) {
      // Local display preference: ignore persistence errors.
    }
    revision.value++;
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _showTab = prefs.getBool(_showTabKey) ?? true;
      _tabPosition = prefs.getInt(_tabPositionKey) ?? -1;
      _collapsedGroupIds
        ..clear()
        ..addAll(prefs.getStringList(_collapsedKey) ?? const <String>[]);
      final raw = prefs.getString(_groupsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _groups = decoded
            .whereType<Map<String, dynamic>>()
            .map(PlaylistGroup.fromJson)
            .toList();
      } else {
        _groups = [];
      }
    } catch (_) {
      _groups = [];
      _showTab = true;
    }
    revision.value++;
  }

  Future<void> setShowTab(bool value) async {
    _showTab = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_showTabKey, value);
    } catch (_) {
      // Local display preference: ignore persistence errors.
    }
    revision.value++;
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_groupsKey, jsonEncode(_groups.map((g) => g.toJson()).toList()));
    } catch (_) {
      // Local display preference: ignore persistence errors.
    }
    revision.value++;
  }

  Future<PlaylistGroup> addGroup(String name) async {
    final group = PlaylistGroup(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      playlistIds: const [],
    );
    _groups = [..._groups, group];
    await _persist();
    return group;
  }

  Future<void> renameGroup(String groupId, String name) async {
    _groups = _groups.map((g) => g.id == groupId ? g.copyWith(name: name) : g).toList();
    await _persist();
  }

  Future<void> removeGroup(String groupId) async {
    _groups = _groups.where((g) => g.id != groupId).toList();
    await _persist();
  }

  /// Changes the display order of groups.
  Future<void> reorderGroups(int oldIndex, int newIndex) async {
    if (oldIndex == newIndex) return;
    final reordered = List<PlaylistGroup>.from(_groups);
    final group = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, group);
    _groups = reordered;
    await _persist();
  }

  /// Changes the display order of playlists inside one group.
  Future<void> reorderPlaylistsInGroup(String groupId, int oldIndex, int newIndex) async {
    if (oldIndex == newIndex) return;
    _groups = _groups.map((group) {
      if (group.id != groupId) return group;
      final ids = List<String>.from(group.playlistIds);
      final id = ids.removeAt(oldIndex);
      ids.insert(newIndex, id);
      return group.copyWith(playlistIds: ids);
    }).toList();
    await _persist();
  }

  /// Returns the group id a playlist belongs to, or null if unassigned.
  String? groupIdForPlaylist(String playlistId) {
    for (final group in _groups) {
      if (group.playlistIds.contains(playlistId)) return group.id;
    }
    return null;
  }

  /// Sets the membership of one playlist. Passing [groupId] null removes it
  /// from any group. Membership is unique: assigning to a new group
  /// automatically removes it from its previous group.
  Future<void> setPlaylistGroup(String playlistId, String? groupId) async {
    _groups = _groups.map((group) {
      final without = group.playlistIds.where((id) => id != playlistId).toList();
      if (group.id == groupId) {
        return group.copyWith(playlistIds: [...without, playlistId]);
      }
      return group.copyWith(playlistIds: without);
    }).toList();
    await _persist();
  }

  /// Serialises the whole group setup (definitions + memberships) so it can
  /// be exported to a file and imported on another device.
  Map<String, dynamic> toExportJson() => {
        "version": 3,
        "groups": _groups.map((g) => g.toJson()).toList(),
      };

  /// Replaces all local groups with the contents of an exported payload.
  /// Throws [FormatException] if the payload is not a valid group export.
  Future<void> importFromJson(String raw) async {
    final dynamic decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException("Invalid group export");
    }
    final groupsRaw = decoded["groups"];
    if (groupsRaw is! List<dynamic>) {
      throw const FormatException("Invalid group export: missing groups");
    }
    final imported = groupsRaw
        .whereType<Map<String, dynamic>>()
        .map(PlaylistGroup.fromJson)
        .toList();
    _groups = imported;
    await _persist();
  }
}
