import '../models/beacon.dart';
import '../models/store_map.dart';
import '../routing/pathfinding_service.dart';

class RerouteService {
    RerouteService({PathfindingService? pathfinder})
      : _pathfinder = pathfinder ?? PathfindingService();

  final PathfindingService _pathfinder;

  RouteResult reroute({
    required StoreMap storeMap,
    required Beacon anchor,
    required Beacon destination,
  }) {
    return _pathfinder.findPath(storeMap, anchor.id, destination.id);
  }
}