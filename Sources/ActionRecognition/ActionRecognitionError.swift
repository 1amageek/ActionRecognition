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

public enum ActionRecognitionError: Error, Sendable, Hashable {
    case invalidBudget(RecognitionBudgetViolation)
    case invalidSemanticIdentifier
    case invalidConfidence(Float)
    case incompatibleObservationClockDomains
    case invalidObservationTimeRange
    case incompatibleClockDomain(expected: VisionClockDomain, actual: VisionClockDomain)
    case nonIncreasingTimestamp(previous: VisionTimestamp, current: VisionTimestamp)
    case duplicateFrame(VisionFrameID)
    case resourceExhausted(maximumActors: Int)
    case shutDown
}
