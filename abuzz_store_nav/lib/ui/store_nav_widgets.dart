import 'package:flutter/material.dart';

/// Floating search pill shown at the top of the map.
class MapSearchBar extends StatelessWidget {
  const MapSearchBar({
    super.key,
    required this.onTap,
    this.destinationTitle,
    this.onClear,
  });

  final VoidCallback onTap;
  final String? destinationTitle;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasDestination = destinationTitle != null;
    return Material(
      color: scheme.surface,
      elevation: 4,
      shadowColor: Colors.black38,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.search, color: scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  destinationTitle ?? 'Search stores',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: hasDestination
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                    fontWeight: hasDestination ? FontWeight.w600 : null,
                  ),
                ),
              ),
              if (hasDestination && onClear != null)
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onClear,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(Icons.close, color: scheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Live "You are near …" chip with a pulsing dot that mirrors the map marker.
class LocationChip extends StatelessWidget {
  const LocationChip({
    super.key,
    required this.locating,
    this.nearName,
    this.message,
  });

  final bool locating;

  /// Nearest store or beacon name once a fix exists.
  final String? nearName;

  /// Error or status text shown instead of the location while locating.
  final String? message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: scheme.surface.withValues(alpha: 0.95),
        elevation: 3,
        shadowColor: Colors.black26,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (locating)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const _PulsingDot(color: Color(0xFF1A73E8)),
              const SizedBox(width: 10),
              Flexible(
                child: locating
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            message ?? 'Detecting your location…',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Stay still for a moment',
                            style: textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'You are near',
                            style: textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            nearName ?? 'your current area',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot({required this.color});

  final Color color;

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 20,
      height: 20,
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) =>
            CustomPaint(painter: _PulsePainter(_anim.value, widget.color)),
      ),
    );
  }
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    canvas.drawCircle(
      c,
      size.width / 2 * (0.4 + 0.6 * t),
      Paint()..color = color.withValues(alpha: 0.35 * (1 - t)),
    );
    canvas.drawCircle(c, 5, Paint()..color = Colors.white);
    canvas.drawCircle(c, 3.8, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.t != t || old.color != color;
}

enum DestinationPanelMode { selected, navigating, rerouting, arrived }

/// Bottom card for the selected store with the Navigate / Stop actions.
class DestinationPanel extends StatelessWidget {
  const DestinationPanel({
    super.key,
    required this.title,
    required this.mode,
    required this.onNavigate,
    required this.onStop,
    this.distanceMeters,
    this.progress,
    this.statusText,
  });

  final String title;
  final DestinationPanelMode mode;
  final VoidCallback onNavigate;
  final VoidCallback onStop;
  final double? distanceMeters;

  /// 0..1 share of the route already covered, when known.
  final double? progress;
  final String? statusText;

  static const _walkingSpeedMetersPerSecond = 1.2;

  String _eta(double meters) {
    final minutes = (meters / _walkingSpeedMetersPerSecond / 60).ceil();
    return minutes <= 1 ? '1 min' : '$minutes min';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final distance = distanceMeters;

    final String headline;
    final String detail;
    switch (mode) {
      case DestinationPanelMode.selected:
        headline = title;
        detail = statusText ?? 'Tap Navigate for walking directions';
      case DestinationPanelMode.navigating:
        headline = title;
        detail = distance == null
            ? (statusText ?? 'Detecting your location…')
            : '${distance.round()} m • ${_eta(distance)} walk';
      case DestinationPanelMode.rerouting:
        headline = title;
        detail = 'Updating route…';
      case DestinationPanelMode.arrived:
        headline = 'You have arrived';
        detail = title;
    }

    return Material(
      color: scheme.surface,
      elevation: 8,
      shadowColor: Colors.black45,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: mode == DestinationPanelMode.arrived
                        ? Colors.green.shade100
                        : scheme.primaryContainer,
                    child: Icon(
                      mode == DestinationPanelMode.arrived
                          ? Icons.check_circle
                          : Icons.storefront,
                      color: mode == DestinationPanelMode.arrived
                          ? Colors.green.shade700
                          : scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          detail,
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (mode == DestinationPanelMode.navigating &&
                  progress != null) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(value: progress, minHeight: 6),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: switch (mode) {
                  DestinationPanelMode.selected => FilledButton.icon(
                    onPressed: onNavigate,
                    icon: const Icon(Icons.navigation),
                    label: const Text('Navigate'),
                  ),
                  DestinationPanelMode.arrived => FilledButton(
                    onPressed: onStop,
                    child: const Text('Done'),
                  ),
                  _ => OutlinedButton.icon(
                    onPressed: onStop,
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('Stop navigation'),
                  ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
