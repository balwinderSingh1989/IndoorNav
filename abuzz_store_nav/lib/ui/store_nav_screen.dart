import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:indoor_nav_engine/indoor_nav_engine.dart' show NavigationStatus;
import 'package:webview_flutter/webview_flutter.dart';

import '../abuzz/abuzz_config.dart';
import '../analytics/visit_analytics.dart';
import '../abuzz/abuzz_map_controller.dart';
import '../abuzz/abuzz_poi.dart';
import '../positioning/position_service.dart';
import 'store_nav_widgets.dart';

class StoreNavScreen extends StatefulWidget {
  const StoreNavScreen({super.key, required this.config, this.recorder});

  final AbuzzConfig config;

  /// Receives the shopper's position once a second for the insights screen.
  final VisitRecorder? recorder;

  @override
  State<StoreNavScreen> createState() => _StoreNavScreenState();
}

class _StoreNavScreenState extends State<StoreNavScreen> {
  late final AbuzzMapController _map = AbuzzMapController(widget.config);
  PositionService? _position;
  List<AbuzzPoi> _pois = const [];
  AbuzzPoi? _destination;
  String? _lastGeoId;
  String? _lastShownRouteKey;
  bool _isNavigating = false;
  bool _usingStartNodeFallback = false;
  String? _status;
  double? _initialDistance;
  Timer? _recordTimer;

  // Abuzz map units are centimetres; stores further away are not "nearby".
  static const _nearShopMaxUnits = 2500.0;

  @override
  void initState() {
    super.initState();
    _map
      ..addListener(_onMapChanged)
      ..load();
    _initPosition();
    _loadPois();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final live = _position?.controller.liveUserPosition;
      if (live != null) widget.recorder?.record(live);
    });
  }

  Future<void> _initPosition() async {
    try {
      final svc = await PositionService.create();
      if (!mounted) {
        svc.dispose();
        return;
      }
      svc.controller.addListener(_onPositionChanged);
      _position = svc;
      final ok = await svc.start();
      if (mounted) {
        setState(
          () => _status = ok ? null : 'Bluetooth/location permission denied',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _status = 'Positioning unavailable');
    }
  }

  Future<void> _loadPois() async {
    try {
      final pois = await AbuzzPoiRepository(widget.config).load();
      if (mounted) setState(() => _pois = pois);
    } catch (_) {
      // Search falls back to the map's own search when the cache is missing.
    }
  }

  void _onMapChanged() {
    if (_map.state == AbuzzMapState.ready) _syncLocation(force: true);
    setState(() {});
  }

  void _onPositionChanged() {
    final position = _position;
    if (_isNavigating && position?.controller.currentBeacon != null) {
      if (position!.controller.currentPath.isEmpty) {
        _isNavigating = false;
        _map.stopPathAnimation();
        position.controller.clearDestination();
        if (mounted) {
          setState(() {
            _status =
                'No core navigation route is available to this destination.';
          });
        }
      } else if (_status == 'Waiting for a beacon fix to start navigation') {
        setState(() => _status = 'Navigating to ${_destination?.title}');
      }
      final distance = position.controller.currentDistanceMeters;
      if (distance != null &&
          (_initialDistance == null || distance > _initialDistance!)) {
        _initialDistance = distance;
      }
    }
    _syncLocation();
    if (mounted) setState(() {});
  }

  Future<void> _syncLocation({bool force = false}) async {
    final pos = _position;
    if (pos == null || _map.state != AbuzzMapState.ready) return;
    final geo = pos.currentGeoId;
    if (geo == null) return;
    final xy = pos.abuzzXY;
    final positionMarked =
        xy != null && await _map.setUserPositionXY(xy.x, xy.y, pos.zone);
    final geoChanged = force || geo != _lastGeoId;
    final routeKey = _isNavigating && _destination != null
        ? '${_destination!.id}|'
              '${pos.controller.currentPath.map((beacon) => beacon.id).join(">")}'
        : null;
    final routeChanged = routeKey != null && routeKey != _lastShownRouteKey;

    if (positionMarked) {
      _usingStartNodeFallback = false;
    } else if (geoChanged || !_usingStartNodeFallback) {
      if (xy != null) {
        debugPrint(
          'Abuzz XY position failed; falling back to mapped beacon node.',
        );
      }
      await _map.setStartNode(geo);
      _usingStartNodeFallback = true;
    }

    if (!geoChanged && !routeChanged) return;
    _lastGeoId = geo;
    final dest = _destination;
    if (_isNavigating && dest != null) {
      await _map.showPath(geo, dest.id);
      _lastShownRouteKey = routeKey;
    }
  }

  /// Nearest shop to the live position, e.g. "Near Costa Coffee".
  String? _nearShop() {
    final xy = _position?.abuzzXY;
    if (xy == null) return null;
    AbuzzPoi? best;
    var bestD = _nearShopMaxUnits * _nearShopMaxUnits;
    for (final p in _pois) {
      final c = p.coords;
      if (c == null) continue;
      final d = (c.x - xy.x) * (c.x - xy.x) + (c.y - xy.y) * (c.y - xy.y);
      if (d < bestD) {
        bestD = d;
        best = p;
      }
    }
    return best?.title;
  }

  void _selectDestination(AbuzzPoi poi) {
    _position?.controller.clearDestination();
    _map.stopPathAnimation();
    _map.selectPoi(poi.id);
    setState(() {
      _destination = poi;
      _isNavigating = false;
      _initialDistance = null;
      _lastShownRouteKey = null;
      _status = null;
    });
  }

  Future<void> _startNavigation() async {
    final poi = _destination;
    final position = _position;
    final coords = poi?.coords;
    if (poi == null || position == null || coords == null) {
      setState(
        () => _status = 'This destination cannot be routed on this floor.',
      );
      return;
    }

    final target = position.nearestBeaconToShopEntry(
      shopGeoId: poi.id,
      floor: coords.z,
    );
    if (target == null) {
      setState(
        () => _status =
            'No mapped shop entry or route beacon is available for this floor.',
      );
      return;
    }

    position.controller.setDestination(target);
    if (position.controller.currentBeacon != null &&
        position.controller.currentPath.isEmpty) {
      position.controller.clearDestination();
      setState(() => _status = 'No route to ${poi.title} is available.');
      return;
    }

    setState(() {
      _isNavigating = true;
      _status = position.controller.currentBeacon == null
          ? 'Waiting for a beacon fix to start navigation'
          : 'Navigating to ${poi.title}';
      _lastGeoId = null;
      _lastShownRouteKey = null;
    });

    final geo = position.currentGeoId;
    if (geo != null) {
      await _map.showPath(geo, poi.id);
      _lastShownRouteKey =
          '${poi.id}|${position.controller.currentPath.map((b) => b.id).join(">")}';
      await _map.startPathAnimation();
    } else {
      await _map.selectPoi(poi.id);
    }
  }

  void _clear() {
    _map.stopPathAnimation();
    _position?.controller.clearDestination();
    setState(() {
      _destination = null;
      _isNavigating = false;
      _initialDistance = null;
      _lastShownRouteKey = null;
      _status = null;
    });
    _lastGeoId = null;
    _syncLocation(force: true);
  }

  Future<void> _openSearch() async {
    final poi = await showSearch<AbuzzPoi?>(
      context: context,
      delegate: _PoiSearch(_pois, _map.searchByText),
    );
    if (poi != null) _selectDestination(poi);
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    _map.removeListener(_onMapChanged);
    _map.dispose();
    _position?.controller.removeListener(_onPositionChanged);
    _position?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _position?.controller;
    final hasFix =
        controller?.liveUserPosition != null ||
        controller?.currentBeacon != null;
    final nearName = _nearShop() ?? _position?.currentBeaconName;
    final destination = _destination;

    final panelMode = switch (controller?.status) {
      _ when !_isNavigating => DestinationPanelMode.selected,
      NavigationStatus.arrived => DestinationPanelMode.arrived,
      NavigationStatus.rerouting => DestinationPanelMode.rerouting,
      _ => DestinationPanelMode.navigating,
    };
    final distance = controller?.currentDistanceMeters;
    final initial = _initialDistance;
    final progress = distance != null && initial != null && initial > 0
        ? (1 - distance / initial).clamp(0.0, 1.0)
        : null;

    return Stack(
      children: [
        WebViewWidget(
          controller: _map.webViewController,
          gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
            Factory<OneSequenceGestureRecognizer>(
              () => EagerGestureRecognizer(),
            ),
          },
        ),
        if (_map.state == AbuzzMapState.loading)
          const Center(child: CircularProgressIndicator()),
        if (_map.state == AbuzzMapState.error)
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_map.errorMessage ?? 'Error'),
                const SizedBox(height: 12),
                FilledButton(onPressed: _map.load, child: const Text('Retry')),
              ],
            ),
          ),
        Positioned(
          left: 12,
          right: 12,
          top: 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MapSearchBar(
                onTap: _openSearch,
                destinationTitle: destination?.title,
                onClear: destination == null ? null : _clear,
              ),
              const SizedBox(height: 8),
              LocationChip(
                locating: !hasFix,
                nearName: nearName,
                message: controller?.currentBeacon == null ? _status : null,
              ),
            ],
          ),
        ),
        if (destination != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: DestinationPanel(
              title: destination.title,
              mode: panelMode,
              distanceMeters: distance,
              progress: progress,
              statusText: _status,
              onNavigate: _startNavigation,
              onStop: _clear,
            ),
          ),
      ],
    );
  }
}

class _PoiSearch extends SearchDelegate<AbuzzPoi?> {
  _PoiSearch(this.pois, this.fallbackSearch);

  final List<AbuzzPoi> pois;
  final Future<void> Function(String) fallbackSearch;

  List<AbuzzPoi> get _matches {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return pois.take(50).toList();
    return pois
        .where((p) => p.title.toLowerCase().contains(q))
        .take(50)
        .toList();
  }

  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
  ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
    icon: const Icon(Icons.arrow_back),
    onPressed: () => close(context, null),
  );

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final matches = _matches;
    if (matches.isEmpty) {
      return ListTile(
        title: Text('Search map for "$query"'),
        onTap: () {
          fallbackSearch(query);
          close(context, null);
        },
      );
    }
    return ListView(
      children: [
        for (final p in matches)
          ListTile(title: Text(p.title), onTap: () => close(context, p)),
      ],
    );
  }
}
