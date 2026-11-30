import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:indoor_nav_engine/indoor_nav_engine.dart';

import '../navigation/route_walk_path.dart';

/// Pick a start and destination beacon, run the engine's pathfinder, and draw
/// the beacons it will follow plus the aisle path the shopper actually walks.
class NavTestScreen extends StatefulWidget {
  const NavTestScreen({super.key});

  @override
  State<NavTestScreen> createState() => _NavTestScreenState();
}

class _NavTestScreenState extends State<NavTestScreen> {
  final _pathfinder = PathfindingService();
  StoreMap? _storeMap;
  String? _startId;
  String? _endId;
  RouteResult? _route;
  RouteWalkPath? _walk;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final json =
          jsonDecode(await rootBundle.loadString('assets/store_data.json'))
              as Map<String, dynamic>;
      final map = StoreMap.fromJson(json);
      if (mounted) setState(() => _storeMap = map);
    } catch (e) {
      if (mounted) setState(() => _error = 'Error loading store_data.json: $e');
    }
  }

  void _computeRoute() {
    final map = _storeMap;
    if (map == null || _startId == null || _endId == null) return;
    final route = _pathfinder.findPath(map, _startId!, _endId!);
    final walk = route.path.isEmpty
        ? null
        : RouteWalkPath.fromRoute(map, route.path);
    setState(() {
      _route = route;
      _walk = walk;
      _error = route.path.isEmpty
          ? 'No path found - the beacons are not connected by edges'
          : walk!.points.length < 2
          ? 'Route found, but valid continuous aisle waypoints are missing'
          : null;
    });
  }

  Widget _beaconPicker(
    String label,
    String? value,
    ValueChanged<String?> onChanged,
  ) {
    final beacons = [...?_storeMap?.beacons]
      ..sort((a, b) => a.name.compareTo(b.name));
    return DropdownButtonFormField<String>(
      decoration: InputDecoration(labelText: label),
      isExpanded: true,
      initialValue: value,
      items: [
        for (final b in beacons)
          DropdownMenuItem(value: b.id, child: Text('${b.name} (${b.id})')),
      ],
      onChanged: (v) {
        onChanged(v);
        _computeRoute();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final map = _storeMap;
    final route = _route;
    final walk = _walk;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _beaconPicker(
            'Start beacon (user location)',
            _startId,
            (v) => _startId = v,
          ),
          _beaconPicker('Destination beacon', _endId, (v) => _endId = v),
          const SizedBox(height: 12),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.red)),
          if (route != null && walk != null && route.path.isNotEmpty) ...[
            Text(
              'Walking path: ${walk.distanceMeters.toStringAsFixed(1)} m',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              'Beacons followed: ${route.path.map((b) => b.name).join(' → ')} '
              '(edge sum ${route.distanceMeters.toStringAsFixed(1)} m)',
            ),
          ],
          const SizedBox(height: 12),
          if (map != null)
            Expanded(
              child: ClipRect(
                child: InteractiveViewer(
                  maxScale: 20,
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _RoutePainter(
                      map,
                      route?.path ?? const [],
                      walk?.points ?? const [],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.map, this.route, this.walk);

  final StoreMap map;
  final List<Beacon> route;
  final List<Offset> walk;

  @override
  void paint(Canvas canvas, Size size) {
    if (map.beacons.isEmpty) return;
    var minX = double.infinity,
        minY = double.infinity,
        maxX = -double.infinity,
        maxY = -double.infinity;
    void grow(Offset p) {
      if (p.dx < minX) minX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy > maxY) maxY = p.dy;
    }

    for (final b in map.beacons) {
      grow(b.position);
    }
    for (final e in map.edges) {
      e.waypoints.forEach(grow);
    }
    const pad = 24.0;
    final scale = [
      (size.width - 2 * pad) / (maxX - minX).clamp(1, double.infinity),
      (size.height - 2 * pad) / (maxY - minY).clamp(1, double.infinity),
    ].reduce((a, b) => a < b ? a : b);
    Offset s(Offset p) =>
        Offset(pad + (p.dx - minX) * scale, pad + (p.dy - minY) * scale);
    Path poly(List<Offset> pts) {
      final path = Path();
      for (var i = 0; i < pts.length; i++) {
        final q = s(pts[i]);
        i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
      }
      return path;
    }

    final edgePaint = Paint()
      ..color = Colors.blue.withValues(alpha: 0.35)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    for (final e in map.edges) {
      if (e.waypoints.length >= 2) {
        canvas.drawPath(poly(e.waypoints), edgePaint);
      }
    }

    if (walk.length > 1) {
      canvas.drawPath(
        poly(walk),
        Paint()
          ..color = Colors.purple
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
    }

    final onRoute = {for (final b in route) b.id};
    for (final b in map.beacons) {
      final p = s(b.position);
      final isEnd =
          route.isNotEmpty && (b.id == route.first.id || b.id == route.last.id);
      canvas.drawCircle(
        p,
        isEnd ? 7 : 4,
        Paint()
          ..color = isEnd
              ? Colors.green
              : (onRoute.contains(b.id) ? Colors.purple : Colors.grey),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: b.name,
          style: const TextStyle(fontSize: 9, color: Colors.black87),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, p + const Offset(6, -12));
    }
  }

  @override
  bool shouldRepaint(_RoutePainter old) =>
      old.map != map || old.route != route || old.walk != walk;
}
