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
        actorReassociationGraceSeconds: Double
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
        maximumRotaryAngularStepRadians = 0.90
        rotaryEndHoldSamples = 2
        maximumCancelWristToOppositeShoulderDistance = 0.16
        minimumCancelHoldSamples = 3
        actorReassociationGraceSeconds = 0.50
    }

    public static let lumeProofV1 = Self(validatedLumeProofV1: ())
}
