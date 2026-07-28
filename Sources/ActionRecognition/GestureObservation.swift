import OpenVision

public struct GestureObservation: Sendable, Hashable {
    public let actorID: ActorID
    public let identifier: GestureIdentifier
    public let phase: GesturePhase
    public let confidence: Float
    public let parameters: GestureParameters
    public let startTimestamp: VisionTimestamp
    public let latestTimestamp: VisionTimestamp
    public let correlationID: GestureCorrelationID
    public let recognizerRevision: UInt64

    public init(
        actorID: ActorID,
        identifier: GestureIdentifier,
        phase: GesturePhase,
        confidence: Float,
        parameters: GestureParameters,
        startTimestamp: VisionTimestamp,
        latestTimestamp: VisionTimestamp,
        correlationID: GestureCorrelationID,
        recognizerRevision: UInt64
    ) throws(ActionRecognitionError) {
        guard confidence.isFinite, (0 ... 1).contains(confidence) else {
            throw .invalidConfidence(confidence)
        }
        guard startTimestamp.clockDomain == latestTimestamp.clockDomain else {
            throw .incompatibleObservationClockDomains
        }
        guard latestTimestamp.time >= startTimestamp.time else {
            throw .invalidObservationTimeRange
        }
        guard parameters.isValid else {
            throw .invalidGestureParameters
        }
        guard parameters.satisfiesIdentifierContract(for: identifier) else {
            throw .gestureIdentifierParametersMismatch(
                identifier: identifier,
                expected: parameters.builtInIdentifier
            )
        }
        guard parameters.satisfiesDirectionContract(for: phase) else {
            throw .gestureDirectionPhaseMismatch(phase)
        }
        self.actorID = actorID
        self.identifier = identifier
        self.phase = phase
        self.confidence = confidence
        self.parameters = parameters
        self.startTimestamp = startTimestamp
        self.latestTimestamp = latestTimestamp
        self.correlationID = correlationID
        self.recognizerRevision = recognizerRevision
    }
}
