/// The unit in which horizontal swipe displacement is measured.
///
/// `minimumHorizontalDisplacement` is a single number, so it only means the
/// same thing frame to frame if the measurement it is compared against means
/// the same thing. Raw normalized image coordinates do not: an actor twice as
/// far from the camera covers half the normalized distance for the same real
/// arm motion, so a threshold tuned at one standoff silently becomes a
/// different gesture at another.
public enum SwipeDisplacementMetric: Sendable, Hashable {
    /// Displacement is a fraction of the normalized image width.
    ///
    /// Thresholds are camera-distance dependent. Correct only when the actor's
    /// standoff is fixed, or when that dependence is intended.
    case imageRelative

    /// Displacement is rescaled so that it means the same thing at any
    /// standoff, by expressing it relative to the actor's observed shoulder
    /// span and then restating it at `referenceShoulderSpan`.
    ///
    /// At the reference span this is identical to `imageRelative`, so an
    /// existing tuned threshold carries over unchanged. Frames with no
    /// measurable shoulder span yield no displacement evidence at all — the
    /// recognizer does not fall back to raw image units, because that would
    /// silently change the meaning of the threshold on exactly the frames
    /// where the correction was needed.
    case bodyRelative(referenceShoulderSpan: Float)

    /// Factor converting raw normalized-image measurements into metric units.
    ///
    /// Being a single positive scale, it preserves ordering: candidates can be
    /// ranked in raw units and converted once, and thresholds expressed in
    /// metric units can be divided through to be tested in raw units.
    /// Returns `nil` when this metric cannot be applied to the frame.
    func scale(observedShoulderSpan: Float?) -> Float? {
        switch self {
        case .imageRelative:
            return 1
        case .bodyRelative(let referenceShoulderSpan):
            guard let observedShoulderSpan,
                  observedShoulderSpan.isFinite,
                  observedShoulderSpan > 0 else {
                return nil
            }
            return referenceShoulderSpan / observedShoulderSpan
        }
    }

    /// Converts a raw normalized-image measurement into metric units.
    /// Returns `nil` when this metric cannot be applied to the frame.
    func normalize(
        rawMeasurement: Float,
        observedShoulderSpan: Float?
    ) -> Float? {
        guard let scale = scale(observedShoulderSpan: observedShoulderSpan) else {
            return nil
        }
        return rawMeasurement * scale
    }

    var isValid: Bool {
        switch self {
        case .imageRelative:
            true
        case .bodyRelative(let referenceShoulderSpan):
            referenceShoulderSpan.isFinite &&
                referenceShoulderSpan > 0 &&
                referenceShoulderSpan <= 1
        }
    }
}
