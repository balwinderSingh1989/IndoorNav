import '../models/beacon.dart';
import '../models/store_map.dart';

class BeaconSignalCandidate {
  const BeaconSignalCandidate({required this.beacon, required this.rssi});

  final Beacon beacon;
  final double rssi;
}

/// Resolves and ranks visible beacon signals without changing navigation state.
///
/// Callers apply their own rules for route membership, persistence, and
/// physical reachability after receiving these candidates.
class BeaconSignalRanker {
  const BeaconSignalRanker();

  List<BeaconSignalCandidate> rank({
    required StoreMap storeMap,
    required Map<String, double> rssiByBleId,
    Set<String> excludedBeaconIds = const {},
    double minimumRssiDb = double.negativeInfinity,
  }) {
    final candidates = <BeaconSignalCandidate>[];

    for (final entry in rssiByBleId.entries) {
      final beacon = storeMap.beaconByBleId(entry.key);
      if (beacon == null ||
          excludedBeaconIds.contains(beacon.id) ||
          entry.value < minimumRssiDb) {
        continue;
      }

      candidates.add(
        BeaconSignalCandidate(beacon: beacon, rssi: entry.value),
      );
    }

    candidates.sort((first, second) => second.rssi.compareTo(first.rssi));
    return candidates;
  }
}