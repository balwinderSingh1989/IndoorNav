import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../models/beacon.dart';
import '../models/store_map.dart';
import '../positioning/zone_snap_service.dart';
import 'off_route_config.dart';
import 'beacon_signal_ranker.dart';

class OffRouteDecision {
  const OffRouteDecision({required this.candidate, required this.deviationMeters});

  final Beacon candidate;
  final double deviationMeters;
}

/// Produces a reroute candidate without mutating navigation state.
///
/// A candidate requires a good 3+ beacon solve, or an explicitly enabled and
/// more conservative two-beacon fallback, sustained deviation from the active
/// route, a persistent all-beacon RSSI lead, and graph reachability from the
/// current anchor. This keeps triangulation as evidence rather than allowing
/// it to teleport the navigation anchor.
class OffRouteDetector {
  OffRouteDetector({required this.config, BeaconSignalRanker? signalRanker})
      : _signalRanker = signalRanker ?? const BeaconSignalRanker();

  final OffRouteConfig config;
  final BeaconSignalRanker _signalRanker;

  String? _pendingCandidateId;
  int _pendingCount = 0;
  DateTime? _pendingSince;
  DateTime? _lastDecisionAt;
  Offset? _lastPosition;

  bool get hasPendingCandidate => _pendingCandidateId != null;

  void reset() {
    _pendingCandidateId = null;
    _pendingCount = 0;
    _pendingSince = null;
    _lastDecisionAt = null;
    _lastPosition = null;
  }

  OffRouteDecision? evaluate({
    required PositionEstimate estimate,
    required Map<String, double> visibleRssi,
    required Beacon currentBeacon,
    required List<Beacon> currentPath,
    required StoreMap storeMap,
    required double metersSinceBeacon,
    required DateTime now,
  }) {
    final isSolvedEstimate =
      estimate.method == PositionMethod.solved &&
      estimate.contributors >= config.minimumTriangulationContributors;
    final isSparseEstimate =
      config.sparseBeaconFallbackEnabled &&
      estimate.method == PositionMethod.weightedCentroid &&
      estimate.contributors == 2;
    final isSingleEstimate =
      config.singleBeaconFallbackEnabled &&
      estimate.method == PositionMethod.singleBeacon &&
      estimate.contributors == 1;
    if (!config.enabled ||
      (!isSolvedEstimate && !isSparseEstimate && !isSingleEstimate) ||
      (isSolvedEstimate &&
        (estimate.residualRmsMeters ?? double.infinity) >
          config.maximumResidualMeters) ||
      currentPath.length < 2 ||
      _inCooldown(now)) {
      _clearPending();
      _lastPosition = estimate.position;
      return null;
    }

    final positionJumpMeters = _lastPosition == null
        ? 0.0
        : (estimate.position - _lastPosition!).distance * storeMap.metersPerUnit;
    _lastPosition = estimate.position;
    if (positionJumpMeters > config.maximumPositionJumpMeters) {
      _clearPending();
      return null;
    }

    final deviationMeters = _distanceFromRouteMeters(
      estimate.position,
      currentPath,
      storeMap,
    );
    final minimumDeviationMeters = isSingleEstimate
      ? config.singleMinimumDeviationMeters
      : isSparseEstimate
        ? config.sparseMinimumDeviationMeters
        : config.minimumDeviationMeters;
    if (deviationMeters < minimumDeviationMeters) {
      _clearPending();
      return null;
    }

    // Keep the planned route out of the candidate set. Graph reachability
    // below still prevents an implausibly distant off-route jump.
    final excludedBeaconIds = {
      currentBeacon.id,
      ...currentPath.map((beacon) => beacon.id),
    };
    final ranked = _signalRanker.rank(
      storeMap: storeMap,
      rssiByBleId: visibleRssi,
      excludedBeaconIds: isSingleEstimate ? const {} : excludedBeaconIds,
      minimumRssiDb: isSingleEstimate
          ? config.singleCandidateMinimumRssiDb
          : config.candidateMinimumRssiDb,
    );
    if (ranked.isEmpty ||
        (isSingleEstimate && excludedBeaconIds.contains(ranked.first.beacon.id))) {
      _clearPending();
      return null;
    }

    final strongest = ranked.first;
    final candidateMarginDb = isSparseEstimate
      ? config.sparseCandidateMarginDb
      : config.candidateMarginDb;
    if (!isSingleEstimate && ranked.length > 1 &&
      strongest.rssi - ranked[1].rssi < candidateMarginDb) {
      _clearPending();
      return null;
    }

    final routeDistance = _graphDistanceMeters(
      storeMap,
      currentBeacon.id,
      strongest.beacon.id,
    );
    final reachableDistance = metersSinceBeacon +
        config.maximumAnchorDistanceMeters;
    if (routeDistance == null || routeDistance > reachableDistance) {
      _clearPending();
      return null;
    }

    if (_pendingCandidateId == strongest.beacon.id) {
      _pendingCount++;
    } else {
      _pendingCandidateId = strongest.beacon.id;
      _pendingCount = 1;
      _pendingSince = now;
    }

    final age = _pendingSince == null ? Duration.zero : now.difference(_pendingSince!);
    final requiredReadings = isSingleEstimate
      ? config.singleCandidateConfirmReadings
      : isSparseEstimate
        ? config.sparseCandidateConfirmReadings
        : config.candidateConfirmReadings;
    final requiredPersistence = isSingleEstimate
      ? config.singleCandidatePersistence
      : isSparseEstimate
        ? config.sparseCandidatePersistence
        : config.candidatePersistence;
    if (_pendingCount < requiredReadings || age < requiredPersistence) {
      return null;
    }

    _lastDecisionAt = now;
    final decision = OffRouteDecision(
      candidate: strongest.beacon,
      deviationMeters: deviationMeters,
    );
    _clearPending();
    return decision;
  }

  bool _inCooldown(DateTime now) =>
      _lastDecisionAt != null && now.difference(_lastDecisionAt!) < config.cooldown;

  void _clearPending() {
    _pendingCandidateId = null;
    _pendingCount = 0;
    _pendingSince = null;
  }

  double _distanceFromRouteMeters(
    Offset point,
    List<Beacon> route,
    StoreMap storeMap,
  ) {
    var best = double.infinity;
    for (var i = 0; i < route.length - 1; i++) {
      final from = route[i];
      final to = route[i + 1];
      final edge = storeMap.edgeBetween(from.id, to.id);
      final points = <Offset>[
        from.position,
        if (edge != null)
          ...(edge.from == from.id
              ? edge.waypoints
              : edge.waypoints.reversed),
        to.position,
      ];
      for (var j = 0; j < points.length - 1; j++) {
        best = math.min(best, _distanceToSegment(point, points[j], points[j + 1]));
      }
    }
    return best * storeMap.metersPerUnit;
  }

  double _distanceToSegment(Offset point, Offset from, Offset to) {
    final delta = to - from;
    final lengthSquared = delta.dx * delta.dx + delta.dy * delta.dy;
    if (lengthSquared == 0.0) return (point - from).distance;
    final projection = (((point.dx - from.dx) * delta.dx) +
            ((point.dy - from.dy) * delta.dy)) /
        lengthSquared;
    final t = projection.clamp(0.0, 1.0);
    return (point - Offset(from.dx + delta.dx * t, from.dy + delta.dy * t)).distance;
  }

  double? _graphDistanceMeters(StoreMap map, String startId, String endId) {
    if (startId == endId) return 0.0;
    final distances = <String, double>{
      for (final beacon in map.beacons) beacon.id: double.infinity,
    };
    final visited = <String>{};
    distances[startId] = 0.0;
    while (visited.length < map.beacons.length) {
      String? current;
      var best = double.infinity;
      for (final entry in distances.entries) {
        if (!visited.contains(entry.key) && entry.value < best) {
          current = entry.key;
          best = entry.value;
        }
      }
      if (current == null) break;
      if (current == endId) return best;
      visited.add(current);
      for (final edge in map.adjacency[current] ?? const []) {
        final next = best + edge.distanceMeters;
        if (next < (distances[edge.to] ?? double.infinity)) {
          distances[edge.to] = next;
        }
      }
    }
    return null;
  }
}