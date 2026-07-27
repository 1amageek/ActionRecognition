/// Tuning for how a horizontal swipe is measured and when it terminates.
///
/// The termination rule is deliberately not a frame count. A swipe is over when
/// the hand stops travelling, and how many frames that takes depends on how the
/// actor moves. Counting confirmation frames instead commits the gesture at a
/// fixed offset from the first threshold crossing, which lands mid-motion — on
/// a wind-up, for instance, it commits to the wind-up.
public struct HorizontalSwipeProfile: Sendable, Hashable {
    /// Unit in which displacement and speed are expressed.
    public let displacementMetric: SwipeDisplacementMetric
    /// Mean speed a stretch of travel must sustain to count as swipe evidence.
    ///
    /// A swipe is ballistic. Without this, displacement alone cannot tell a
    /// swipe from an arm being repositioned slowly across the same distance,
    /// and it cannot tell the fast throw of a gesture from the slow wind-up
    /// that precedes it — both are one-way travel of comparable size, and the
    /// wind-up, being first, wins.
    public let minimumSwipeSpeedPerSecond: Float
    /// Mean speed, over the trailing rest window, at or below which the hand
    /// counts as having stopped.
    public let maximumRestSpeedPerSecond: Float
    /// Number of trailing intervals averaged when testing for rest.
    ///
    /// Averaging rather than sampling instantaneous speed is what keeps a
    /// direction reversal from reading as a stop: the hand passes through zero
    /// velocity there, but its path length over the window stays large.
    public let restSampleCount: Int

    public init(
        displacementMetric: SwipeDisplacementMetric,
        minimumSwipeSpeedPerSecond: Float,
        maximumRestSpeedPerSecond: Float,
        restSampleCount: Int
    ) throws(ActionRecognitionError) {
        guard displacementMetric.isValid else {
            throw .invalidReferenceConfiguration(.swipeMetric)
        }
        guard minimumSwipeSpeedPerSecond.isFinite,
              minimumSwipeSpeedPerSecond > 0,
              maximumRestSpeedPerSecond.isFinite,
              maximumRestSpeedPerSecond > 0,
              // Travel slow enough to also read as rest is not evidence of a
              // swipe: the same window would simultaneously qualify the
              // gesture and declare it finished.
              maximumRestSpeedPerSecond < minimumSwipeSpeedPerSecond,
              restSampleCount > 0 else {
            throw .invalidReferenceConfiguration(.swipeTermination)
        }
        self.displacementMetric = displacementMetric
        self.minimumSwipeSpeedPerSecond = minimumSwipeSpeedPerSecond
        self.maximumRestSpeedPerSecond = maximumRestSpeedPerSecond
        self.restSampleCount = restSampleCount
    }

    private init(validatedLumeProofV1: Void) {
        // `imageRelative` is kept as the shipped default because
        // `minimumHorizontalDisplacement` was tuned against IPN Hand, which is
        // filmed at a single standoff, so no reference shoulder span has been
        // measured yet. `bodyRelative` is the distance-invariant metric and is
        // opt-in until that measurement exists.
        displacementMetric = .imageRelative
        // Measured against the recorded IPN Hand runs, the separating band is
        // 0.32 to 0.51 units/s: below it a wind-up or a slow arm
        // repositioning qualifies, above it the throws themselves stop
        // qualifying. 0.40 is the middle of that band. It is fitted to four
        // recorded segments and should be re-measured on a larger capture.
        minimumSwipeSpeedPerSecond = 0.40
        // 0.12 units/s is 0.004 per frame at 30 fps: above stabilized pose
        // jitter, far below the ~0.35 units/s of an actual swipe.
        maximumRestSpeedPerSecond = 0.12
        // Four intervals is ~0.13 s at 30 fps, long enough that the momentary
        // zero crossing of a reversal cannot be mistaken for a stop.
        restSampleCount = 4
    }

    public static let lumeProofV1 = Self(validatedLumeProofV1: ())

    /// Feeds this instance's own values back through the validating
    /// initializer, so the shipped constants are provably consistent without
    /// being restated where they could drift.
    public func revalidated() throws(ActionRecognitionError) -> Self {
        try Self(
            displacementMetric: displacementMetric,
            minimumSwipeSpeedPerSecond: minimumSwipeSpeedPerSecond,
            maximumRestSpeedPerSecond: maximumRestSpeedPerSecond,
            restSampleCount: restSampleCount
        )
    }
}
