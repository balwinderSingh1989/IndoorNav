import '../config/indoor_nav_config.dart';

/// Configuration view used by the off-route recovery detector.
///
/// The values live on [IndoorNavConfig] so remote configuration can enable
/// the feature without changing the controller API.
class OffRouteConfig {
  OffRouteConfig.fromNavigationConfig(IndoorNavConfig config)
      : enabled = config.offRouteDetectionEnabled,
        minimumTriangulationContributors =
            config.offRouteMinimumTriangulationContributors,
        sparseBeaconFallbackEnabled =
            config.offRouteSparseBeaconFallbackEnabled,
        sparseMinimumDeviationMeters =
            config.offRouteSparseMinimumDeviationMeters,
        sparseCandidateConfirmReadings =
            config.offRouteSparseCandidateConfirmReadings,
        sparseCandidatePersistence = config.offRouteSparseCandidatePersistence,
        sparseCandidateMarginDb = config.offRouteSparseCandidateMarginDb,
        singleBeaconFallbackEnabled =
            config.offRouteSingleBeaconFallbackEnabled,
        singleMinimumDeviationMeters =
            config.offRouteSingleMinimumDeviationMeters,
        singleCandidateMinimumRssiDb =
            config.offRouteSingleCandidateMinimumRssiDb,
        singleCandidateConfirmReadings =
            config.offRouteSingleCandidateConfirmReadings,
        singleCandidatePersistence = config.offRouteSingleCandidatePersistence,
        maximumResidualMeters = config.offRouteMaximumResidualMeters,
        minimumDeviationMeters = config.offRouteMinimumDeviationMeters,
        candidateConfirmReadings = config.offRouteCandidateConfirmReadings,
        candidatePersistence = config.offRouteCandidatePersistence,
        maximumAnchorDistanceMeters =
            config.offRouteMaximumAnchorDistanceMeters,
        candidateMinimumRssiDb = config.offRouteCandidateMinimumRssiDb,
        candidateMarginDb = config.offRouteCandidateMarginDb,
        maximumPositionJumpMeters = config.offRouteMaximumPositionJumpMeters,
        cooldown = config.offRouteCooldown;

  final bool enabled;
  final int minimumTriangulationContributors;
  final bool sparseBeaconFallbackEnabled;
  final double sparseMinimumDeviationMeters;
  final int sparseCandidateConfirmReadings;
  final Duration sparseCandidatePersistence;
  final double sparseCandidateMarginDb;
  final bool singleBeaconFallbackEnabled;
  final double singleMinimumDeviationMeters;
  final double singleCandidateMinimumRssiDb;
  final int singleCandidateConfirmReadings;
  final Duration singleCandidatePersistence;
  final double maximumResidualMeters;
  final double minimumDeviationMeters;
  final int candidateConfirmReadings;
  final Duration candidatePersistence;
  final double maximumAnchorDistanceMeters;
  final double candidateMinimumRssiDb;
  final double candidateMarginDb;
  final double maximumPositionJumpMeters;
  final Duration cooldown;
}