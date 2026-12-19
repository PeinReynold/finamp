import 'package:connectivity_plus/connectivity_plus.dart';

/// Synchronous snapshot of the transports reported by connectivity_plus.
///
/// Playback code paths (queue building, media item creation) run synchronously
/// and cannot await `Connectivity().checkConnectivity()`, so the latest result
/// is mirrored here by [network_manager] whenever the platform reports a
/// change.
List<ConnectivityResult> _cachedConnectivity = const [];

/// The transports reported by the last connectivity event.
List<ConnectivityResult> get cachedConnectivity => _cachedConnectivity;

/// Stores the latest connectivity result. Only [network_manager] should call
/// this.
void updateCachedConnectivity(List<ConnectivityResult> results) {
  _cachedConnectivity = List<ConnectivityResult>.unmodifiable(results);
}

/// Whether an unmetered transport (Wi-Fi or Ethernet) is available.
bool get isOnUnmeteredNetwork =>
    _cachedConnectivity.contains(ConnectivityResult.wifi) ||
    _cachedConnectivity.contains(ConnectivityResult.ethernet);

/// Whether mobile data is the only usable transport right now.
bool get isOnCellularNetwork => !isOnUnmeteredNetwork && _cachedConnectivity.contains(ConnectivityResult.mobile);
