import OpenVision

public enum RecognitionBudgetViolation: Sendable, Hashable {
    case qualityRate
    case latency
    case actorCount
    case history
    case memory
    case gestureGeometry
    case gestureTiming
}

public enum ReferenceRecognizerConfigurationViolation: Sendable, Hashable {
    case pointingGeometry
    case pointingTiming
    case rotaryGeometry
    case rotaryTiming
    case swipeMetric
    case swipeTermination
    case cancelPose
    case reassociation
}

public enum ActionRecognitionError: Error, Sendable, Hashable {
    case invalidBudget(RecognitionBudgetViolation)
    case invalidReferenceConfiguration(ReferenceRecognizerConfigurationViolation)
    case invalidSemanticIdentifier
    case invalidConfidence(Float)
    case invalidDirection
    case invalidGestureParameters
    /// A built-in gesture identifier named a different built-in parameter
    /// vocabulary. Custom identifiers may reuse an existing typed parameter
    /// vocabulary, but built-in identifiers cannot contradict it.
    case gestureIdentifierParametersMismatch(
        identifier: GestureIdentifier,
        expected: GestureIdentifier
    )
    /// A gesture carried a committed direction on a non-terminal phase, or
    /// terminated without committing one. Direction is a result, not a running
    /// estimate: it exists on `.ended` and nowhere else.
    case gestureDirectionPhaseMismatch(GesturePhase)
    case incompatibleObservationProvenance
    case incompatibleObservationClockDomains
    case invalidObservationTimeRange
    case duplicateTrack(VisionTrackID)
    case observationTrackEnded(VisionTrackID)
    case incompatibleClockDomain(expected: VisionClockDomain, actual: VisionClockDomain)
    case nonIncreasingTimestamp(previous: VisionTimestamp, current: VisionTimestamp)
    case duplicateFrame(VisionFrameID)
    case resourceExhausted(maximumActors: Int)
    case unsupportedCapability(RecognitionCapability)
    case providerUnavailable
    case providerExecutionFailed(code: UInt32)
    case shutDown
}
