public struct ReferenceRecognizerConfiguration: Sendable, Hashable {
    public let minimumPointingArmAlignment: Float
    public let minimumPointingFingerAlignment: Float
    public let minimumPointingFingerForearmAlignment: Float
    public let maximumPointingDirectionDriftRadians: Float
    public let minimumPointingStableSamples: Int
    public let pointingAmbiguityConfidenceDelta: Float
    public let minimumRotaryHandAxisLength: Float
    public let maximumRotaryCenterDrift: Float
    public let maximumRotaryRadiusVariation: Float
    public let minimumRotaryAngularDeltaRadians: Float
    public let minimumRotaryContinuationStepRadians: Float
    public let maximumRotaryAngularStepRadians: Float
    public let rotaryEndHoldSamples: Int
    public let maximumCancelWristToOppositeShoulderDistance: Float
    public let minimumCancelHoldSamples: Int
    public let actorReassociationGraceSeconds: Double
    public let swipe: HorizontalSwipeProfile

    public init(
        minimumPointingArmAlignment: Float,
        minimumPointingFingerAlignment: Float,
        minimumPointingFingerForearmAlignment: Float,
        maximumPointingDirectionDriftRadians: Float,
        minimumPointingStableSamples: Int,
        pointingAmbiguityConfidenceDelta: Float,
        minimumRotaryHandAxisLength: Float,
        maximumRotaryCenterDrift: Float,
        maximumRotaryRadiusVariation: Float,
        minimumRotaryAngularDeltaRadians: Float,
        minimumRotaryContinuationStepRadians: Float,
        maximumRotaryAngularStepRadians: Float,
        rotaryEndHoldSamples: Int,
        maximumCancelWristToOppositeShoulderDistance: Float,
        minimumCancelHoldSamples: Int,
        actorReassociationGraceSeconds: Double,
        swipe: HorizontalSwipeProfile = .lumeProofV1
    ) throws(ActionRecognitionError) {
        guard minimumPointingArmAlignment.isFinite,
              (0 ... 1).contains(minimumPointingArmAlignment),
              minimumPointingFingerAlignment.isFinite,
              (0 ... 1).contains(minimumPointingFingerAlignment),
              minimumPointingFingerForearmAlignment.isFinite,
              (-1 ... 1).contains(minimumPointingFingerForearmAlignment),
              maximumPointingDirectionDriftRadians.isFinite,
              maximumPointingDirectionDriftRadians > 0,
              maximumPointingDirectionDriftRadians < .pi else {
            throw .invalidReferenceConfiguration(.pointingGeometry)
        }
        guard minimumPointingStableSamples > 0,
              pointingAmbiguityConfidenceDelta.isFinite,
              (0 ... 1).contains(pointingAmbiguityConfidenceDelta) else {
            throw .invalidReferenceConfiguration(.pointingTiming)
        }
        guard minimumRotaryHandAxisLength.isFinite,
              minimumRotaryHandAxisLength > 0,
              maximumRotaryCenterDrift.isFinite,
              maximumRotaryCenterDrift >= 0,
              maximumRotaryRadiusVariation.isFinite,
              maximumRotaryRadiusVariation >= 0,
              maximumRotaryRadiusVariation < 1 else {
            throw .invalidReferenceConfiguration(.rotaryGeometry)
        }
        guard minimumRotaryAngularDeltaRadians.isFinite,
              minimumRotaryAngularDeltaRadians > 0,
              minimumRotaryContinuationStepRadians.isFinite,
              minimumRotaryContinuationStepRadians >= 0,
              minimumRotaryContinuationStepRadians <
                minimumRotaryAngularDeltaRadians,
              maximumRotaryAngularStepRadians.isFinite,
              maximumRotaryAngularStepRadians > 0,
              maximumRotaryAngularStepRadians < .pi,
              // A single frame must never carry enough rotation to commit the
              // gesture on its own. Without this, one outlier step that passes
              // the plausibility gate also crosses the commitment threshold,
              // and `minimumRotaryAngularDeltaRadians` stops being evidence
              // accumulated over time.
              maximumRotaryAngularStepRadians < minimumRotaryAngularDeltaRadians,
              minimumRotaryContinuationStepRadians <
                maximumRotaryAngularStepRadians,
              rotaryEndHoldSamples > 0 else {
            throw .invalidReferenceConfiguration(.rotaryTiming)
        }
        guard maximumCancelWristToOppositeShoulderDistance.isFinite,
              maximumCancelWristToOppositeShoulderDistance > 0,
              minimumCancelHoldSamples > 0 else {
            throw .invalidReferenceConfiguration(.cancelPose)
        }
        guard actorReassociationGraceSeconds.isFinite,
              actorReassociationGraceSeconds >= 0 else {
            throw .invalidReferenceConfiguration(.reassociation)
        }
        self.minimumPointingArmAlignment = minimumPointingArmAlignment
        self.minimumPointingFingerAlignment = minimumPointingFingerAlignment
        self.minimumPointingFingerForearmAlignment =
            minimumPointingFingerForearmAlignment
        self.maximumPointingDirectionDriftRadians =
            maximumPointingDirectionDriftRadians
        self.minimumPointingStableSamples = minimumPointingStableSamples
        self.pointingAmbiguityConfidenceDelta =
            pointingAmbiguityConfidenceDelta
        self.minimumRotaryHandAxisLength = minimumRotaryHandAxisLength
        self.maximumRotaryCenterDrift = maximumRotaryCenterDrift
        self.maximumRotaryRadiusVariation = maximumRotaryRadiusVariation
        self.minimumRotaryAngularDeltaRadians =
            minimumRotaryAngularDeltaRadians
        self.minimumRotaryContinuationStepRadians =
            minimumRotaryContinuationStepRadians
        self.maximumRotaryAngularStepRadians = maximumRotaryAngularStepRadians
        self.rotaryEndHoldSamples = rotaryEndHoldSamples
        self.maximumCancelWristToOppositeShoulderDistance =
            maximumCancelWristToOppositeShoulderDistance
        self.minimumCancelHoldSamples = minimumCancelHoldSamples
        self.actorReassociationGraceSeconds = actorReassociationGraceSeconds
        self.swipe = try swipe.revalidated()
    }

    private init(validatedLumeProofV1: Void) {
        minimumPointingArmAlignment = 0.82
        minimumPointingFingerAlignment = 0.88
        minimumPointingFingerForearmAlignment = 0.50
        maximumPointingDirectionDriftRadians = 0.18
        minimumPointingStableSamples = 3
        pointingAmbiguityConfidenceDelta = 0.08
        minimumRotaryHandAxisLength = 0.025
        maximumRotaryCenterDrift = 0.05
        maximumRotaryRadiusVariation = 0.35
        minimumRotaryAngularDeltaRadians = 0.55
        minimumRotaryContinuationStepRadians = 0.04
        // 0.35 rad per frame is ~600 deg/s at 30 fps: fast enough to pass any
        // real wrist rotation, slow enough that committing at 0.55 rad always
        // takes at least two frames of agreeing evidence.
        maximumRotaryAngularStepRadians = 0.35
        rotaryEndHoldSamples = 2
        maximumCancelWristToOppositeShoulderDistance = 0.16
        minimumCancelHoldSamples = 3
        actorReassociationGraceSeconds = 0.50
        swipe = .lumeProofV1
    }

    public static let lumeProofV1 = Self(validatedLumeProofV1: ())

    /// Feeds this instance's own values back through the validating
    /// initializer.
    ///
    /// `lumeProofV1` is built by a non-throwing private initializer so that it
    /// can be a `static let`, which means the tuned constants would otherwise
    /// never be checked against the invariants the public initializer enforces.
    /// Round-tripping through this method is how they are proven, without
    /// restating them anywhere they could drift.
    public func revalidated() throws(ActionRecognitionError) -> Self {
        try Self(
            minimumPointingArmAlignment: minimumPointingArmAlignment,
            minimumPointingFingerAlignment: minimumPointingFingerAlignment,
            minimumPointingFingerForearmAlignment:
                minimumPointingFingerForearmAlignment,
            maximumPointingDirectionDriftRadians:
                maximumPointingDirectionDriftRadians,
            minimumPointingStableSamples: minimumPointingStableSamples,
            pointingAmbiguityConfidenceDelta: pointingAmbiguityConfidenceDelta,
            minimumRotaryHandAxisLength: minimumRotaryHandAxisLength,
            maximumRotaryCenterDrift: maximumRotaryCenterDrift,
            maximumRotaryRadiusVariation: maximumRotaryRadiusVariation,
            minimumRotaryAngularDeltaRadians: minimumRotaryAngularDeltaRadians,
            minimumRotaryContinuationStepRadians:
                minimumRotaryContinuationStepRadians,
            maximumRotaryAngularStepRadians: maximumRotaryAngularStepRadians,
            rotaryEndHoldSamples: rotaryEndHoldSamples,
            maximumCancelWristToOppositeShoulderDistance:
                maximumCancelWristToOppositeShoulderDistance,
            minimumCancelHoldSamples: minimumCancelHoldSamples,
            actorReassociationGraceSeconds: actorReassociationGraceSeconds,
            swipe: swipe
        )
    }
}
